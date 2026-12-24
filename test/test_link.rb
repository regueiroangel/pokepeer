# Enlace directo (link.rb + crypto.rb) sobre una red UDP FALSA con NAT.
# FakeNet reproduce lo medido en la red real del dueno: mapeo independiente
# del destino y filtrado restringido por direccion:puerto. Tambien NAT
# simetrico, perdida de paquetes, misma LAN y STUN caido, y para la
# reconexion: cortes (offline), cortes de un solo sentido (deaf), filtrado
# solo por direccion y NAT que pierde el mapeo y cambia de puerto (rebind!).

module FakeNet
  STUN_IP = "1.1.1.1"
  STUN2_IP = "1.0.0.1"

  class Machine
    attr_reader :name, :private_ip, :public_ip, :nat
    # offline: no entra ni sale nada (Wi-Fi caida). deaf: no entra nada.
    # filter: :port (direccion:puerto, por defecto) o :address (solo IP).
    # ttl: segundos sin salir nada tras los que el NAT olvida un mapeo (nil:
    # nunca). Hace falta clock.
    attr_accessor :symmetric, :offline, :deaf, :filter, :ttl, :clock

    def initialize(name, private_ip, public_ip, nat = true)
      @name = name
      @private_ip = private_ip
      @public_ip = public_ip
      @nat = nat
      @symmetric = false
      @maps = {}
      @next_public = 50000 + rand(1000)
      @allowed = {}
      @offline = false
      @deaf = false
      @filter = :port
      @used = {}
    end

    # El router olvida los mapeos (reinicio, caducidad): lo siguiente que
    # salga recibe un puerto publico nuevo y lo de antes ya no entra.
    def rebind!
      @maps = {}
      @allowed = {}
    end

    # Puerto publico para (puerto privado, destino).
    def map(port, dest)
      return port unless @nat
      key = @symmetric ? [port, dest] : port
      expire(key, port)
      @maps[key] ||= (@next_public += 1)
    end

    def expire(key, port)
      return unless @ttl
      now = @clock.call
      if @used[key] && now - @used[key] > @ttl
        @maps.delete(key)
        @allowed.delete(port)
      end
      @used[key] = now
    end

    def allow(port, dest)
      (@allowed[port] ||= {})[dest] = true
    end

    def allowed?(port, src)
      return true unless @nat
      return false unless @allowed[port]
      return !!@allowed[port][src] if @filter == :port
      @allowed[port].keys.any? { |dest| dest[0] == src[0] }
    end

    def private_port_for(public_port)
      return public_port unless @nat
      @maps.each { |key, value| return(key.is_a?(Array) ? key[0] : key) if value == public_port }
      nil
    end
  end

  class << self
    attr_accessor :current, :loss, :sockets, :machines, :stun_down, :log

    def reset!
      @sockets = {}
      @machines = []
      @current = nil
      @loss = 0.0
      @stun_down = false
      @next_fd = 700
      @log = []
      install
    end

    def machine(name, private_ip, public_ip, nat = true)
      m = Machine.new(name, private_ip, public_ip, nat)
      @machines << m
      m
    end

    def decode(addr)
      port = addr[2, 2].unpack("n")[0]
      ip = addr[4, 4].unpack("C4").join(".")
      [ip, port]
    end

    def sockaddr(ip, port)
      [2, port].pack("Sn") + ip.split(".").map { |x| x.to_i }.pack("C4") + ("\0" * 8)
    end

    def deliver(fd, data, ip, port)
      return if @loss > 0 && rand < @loss
      s = @sockets[fd]
      return if s.nil? || s[:machine].offline || s[:machine].deaf
      s[:inbox] << [data, ip, port]
    end

    def find(ip, port)
      @sockets.each do |fd, s|
        return fd if s[:machine].private_ip == ip && s[:port] == port && !s[:closed]
      end
      nil
    end

    def stun_reply(request, ip, port)
      tid = request[8, 12]
      mask = [0x2112A442].pack("N").unpack("C4")
      bytes = ip.split(".").map { |x| x.to_i }
      xip = [bytes[0] ^ mask[0], bytes[1] ^ mask[1], bytes[2] ^ mask[2], bytes[3] ^ mask[3]]
      attr = [0, 1, port ^ 0x2112].pack("CCn") + xip.pack("C4")
      [0x0101, 12, 0x2112A442].pack("nnN") + tid + [0x0020, 8].pack("nn") + attr
    end

    def sendto(fd, data, len, flags, addr)
      s = @sockets[fd]
      return -1 if s.nil? || s[:closed]
      m = s[:machine]
      return len if m.offline
      data = FakeWinsock.binary(data[0, len])
      dest = decode(addr)
      if dest[0] == STUN_IP || dest[0] == STUN2_IP
        return len if @stun_down
        public_port = m.map(s[:port], dest)
        m.allow(s[:port], dest)
        deliver(fd, stun_reply(data, m.public_ip, public_port), dest[0], dest[1])
        return len
      end
      # Misma LAN (misma IP publica): entrega directa por IP privada. Desde
      # otra red una IP privada ajena no es alcanzable.
      target = @machines.find { |x| x.private_ip == dest[0] && x.public_ip == m.public_ip }
      if target
        tfd = find(dest[0], dest[1])
        deliver(tfd, data, m.private_ip, s[:port]) if tfd
        return len
      end
      # A traves de los dos NAT.
      target = @machines.find { |x| x.public_ip == dest[0] }
      return len unless target
      src_public = m.map(s[:port], dest)
      m.allow(s[:port], dest)
      private_port = target.private_port_for(dest[1])
      return len if private_port.nil?
      src = [m.public_ip, src_public]
      return len unless target.allowed?(private_port, src)
      tfd = find(target.private_ip, private_port)
      deliver(tfd, data, src[0], src[1]) if tfd
      len
    end

    def install
      Win32API.define("socket") do |af, type, proto|
        fd = (@next_fd += 1)
        @sockets[fd] = { :machine => @current, :port => 0, :inbox => [], :closed => false }
        fd
      end
      Win32API.define("ioctlsocket") { |fd, cmd, mode| 0 }
      Win32API.define("bind") do |fd, addr, len|
        port = decode(addr)[1]
        port = 40000 + rand(20000) if port == 0
        @sockets[fd][:port] = port
        0
      end
      Win32API.define("getsockname") do |fd, buf, len|
        buf[2, 2] = [@sockets[fd][:port]].pack("n")
        0
      end
      Win32API.define("connect") { |fd, addr, len| 0 }
      Win32API.define("sendto") { |fd, data, len, flags, addr, alen| sendto(fd, data, len, flags, addr) }
      Win32API.define("recvfrom") do |fd, buf, len, flags, from, fromlen|
        s = @sockets[fd]
        if s.nil? || s[:inbox].empty?
          FakeWinsock.last_error = 10035
          -1
        else
          data, ip, port = s[:inbox].shift
          buf[0, data.size] = data
          from[0, 8] = sockaddr(ip, port)[0, 8]
          data.size
        end
      end
      Win32API.define("closesocket") { |fd| @sockets[fd][:closed] = true if @sockets[fd]; 0 }
      Win32API.define("WSAGetLastError") { FakeWinsock.last_error }
    end
  end
end

# ChaCha20-Poly1305 de referencia: la version directa (palabras de 32 bits y
# Bignum) que habia antes de optimizar crypto.rb. La optimizada debe dar
# exactamente lo mismo.
module RefCrypto
  M = 0xffffffff
  def self.rotl(v, c); ((v << c) & M) | (v >> (32 - c)); end
  def self.qr(x, a, b, c, d)
    x[a] = (x[a] + x[b]) & M; x[d] = rotl(x[d] ^ x[a], 16)
    x[c] = (x[c] + x[d]) & M; x[b] = rotl(x[b] ^ x[c], 12)
    x[a] = (x[a] + x[b]) & M; x[d] = rotl(x[d] ^ x[a], 8)
    x[c] = (x[c] + x[d]) & M; x[b] = rotl(x[b] ^ x[c], 7)
  end
  def self.block(key, counter, nonce)
    s = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574] + key.unpack("V8") +
        [counter & M] + nonce.unpack("V3")
    x = s.dup
    10.times do
      qr(x, 0, 4, 8, 12); qr(x, 1, 5, 9, 13); qr(x, 2, 6, 10, 14); qr(x, 3, 7, 11, 15)
      qr(x, 0, 5, 10, 15); qr(x, 1, 6, 11, 12); qr(x, 2, 7, 8, 13); qr(x, 3, 4, 9, 14)
    end
    out = []
    16.times { |i| out << ((x[i] + s[i]) & M) }
    out.pack("V16")
  end
  def self.le(str); v = 0; str.unpack("C*").reverse.each { |b| v = (v << 8) | b }; v; end
  def self.poly1305(key, msg)
    r = le(key[0, 16]) & 0x0ffffffc0ffffffc0ffffffc0fffffff
    s = le(key[16, 16]); p = (1 << 130) - 5; acc = 0; i = 0
    while i < msg.size
      acc = ((acc + le(msg[i, 16] + "\001")) * r) % p
      i += 16
    end
    acc = (acc + s) & ((1 << 128) - 1)
    out = []
    16.times { |k| out << ((acc >> (8 * k)) & 0xff) }
    out.pack("C*")
  end
  def self.seal(key, nonce, plain, aad)
    otk = block(key, 0, nonce)[0, 32]
    stream = ""
    counter = 1
    while stream.size < plain.size
      stream << block(key, counter, nonce)
      counter += 1
    end
    c = []
    plain.unpack("C*").each_with_index { |b, i| c << (b ^ stream[i, 1].unpack("C")[0]) }
    c = c.pack("C*")
    pad = proc { |x| x.size % 16 == 0 ? "" : "\0" * (16 - x.size % 16) }
    c + poly1305(otk, aad + pad.call(aad) + c + pad.call(c) + [aad.size, 0, c.size, 0].pack("V4"))
  end
end

class LinkClock
  def initialize; @now = 5000.0; end
  def call; @now; end
  def advance(s); @now += s; end
end

class TestLink < TinyTest::Case
  STUNS = [[FakeNet::STUN_IP, 3478], [FakeNet::STUN2_IP, 3478]]

  def setup
    FakeWinsock.reset!
    srand(1234)
    FakeNet.reset!
    @clock = LinkClock.new
    @logs = []
  end

  def teardown
    FakeWinsock.reset!
  end

  def h(hex)
    [hex.delete(" :\n")].pack("H*")
  end

  def new_link(role, machine, extra = {})
    FakeNet.current = machine
    opts = { :clock => @clock, :stun_servers => STUNS, :local_ip => machine.private_ip,
             :log => proc { |line| @logs << line } }
    P2P::Link.new(role, opts.merge(extra)).start
  end

  def step(links, seconds = 0.05)
    @clock.advance(seconds)
    links.each { |l| l.update }
  end

  def until_true(links, max_seconds)
    (max_seconds / 0.05).to_i.times do
      return true if yield
      step(links)
    end
    yield
  end

  # Anfitrion y invitado detras de NAT distintos; devuelve [host, guest].
  def pair(opts = {})
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    a.symmetric = !!opts[:sym_a]
    b.symmetric = !!opts[:sym_b]
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code }, "el anfitrion no obtuvo codigo")
    guest = new_link(:guest, b, :peer_code => P2P::LinkCode.decode(host.code))
    assert(until_true([host, guest], 3) { guest.code }, "el invitado no obtuvo codigo")
    assert(host.accept_peer_code(guest.code), host.last_error.to_s)
    [host, guest]
  end

  # --- crypto: vectores del RFC 8439 ----------------------------------------

  def test_chacha20_vector_rfc8439_2_3_2
    key = h("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
    out = P2P::Crypto.block(key, 1, h("000000090000004a00000000"))
    assert_equal("10f1e7e4d13b5915500fdd1fa32071c4", out[0, 16].unpack("H*")[0])
  end

  def test_poly1305_vector_rfc8439_2_5_2
    key = h("85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b")
    tag = P2P::Crypto.poly1305(key, "Cryptographic Forum Research Group")
    assert_equal("a8061dc1305136c6c22b8baf0c0127a9", tag.unpack("H*")[0])
  end

  def test_aead_vector_rfc8439_2_8_2_y_manipulacion
    key = h("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
    nonce = h("070000004041424344454647")
    aad = h("50515253c0c1c2c3c4c5c6c7")
    plain = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
    sealed = P2P::Crypto.seal(key, nonce, plain, aad)
    assert_equal("1ae10b594f09e26a7e902ecbd0600691", sealed[-16, 16].unpack("H*")[0])
    assert_equal("d31a8d34648e60db7b86afbc53ef7ec2", sealed[0, 16].unpack("H*")[0])
    assert_equal(plain, P2P::Crypto.open(key, nonce, sealed, aad))
    roto = sealed.dup
    roto[5, 1] = [roto[5, 1].unpack("C")[0] ^ 1].pack("C")
    assert_nil(P2P::Crypto.open(key, nonce, roto, aad), "un byte cambiado no debe pasar")
    assert_nil(P2P::Crypto.open(key, nonce, sealed, aad + "x"), "otra cabecera no debe pasar")
  end

  def random_bytes(n)
    out = ""
    n.times { out << rand(256).chr }
    FakeWinsock.binary(out)
  end

  # crypto.rb optimizado (mitades de 16 bits, Poly1305 por plegado) debe dar
  # lo mismo que la version directa en entradas aleatorias y casos limite.
  def test_crypto_optimizado_identico_a_la_referencia
    srand(99)
    120.times do |i|
      key = random_bytes(32)
      nonce = random_bytes(12)
      plain = random_bytes((i * 7) % 260)
      aad = random_bytes(i % 20)
      counter = i.even? ? rand(1 << 16) : (1 << 32) - 1 - rand(1000)
      assert_equal(RefCrypto.block(key, counter, nonce), P2P::Crypto.block(key, counter, nonce),
        "bloque distinto (contador #{counter})")
      sealed = P2P::Crypto.seal(key, nonce, plain, aad)
      assert_equal(RefCrypto.seal(key, nonce, plain, aad), sealed, "seal distinto (#{plain.size} B)")
      assert_equal(plain, P2P::Crypto.open(key, nonce, sealed, aad))
    end
    # Poly1305 con todo a 0xff: el acumulador pasa cerca de 2**130-5.
    k = FakeWinsock.binary("\377" * 32)
    [0, 1, 15, 16, 17, 33, 64, 100].each do |n|
      m = FakeWinsock.binary("\377" * n)
      assert_equal(RefCrypto.poly1305(k, m), P2P::Crypto.poly1305(k, m), "Poly1305 limite #{n} B")
    end
  end

  # En el Ruby de 32 bits del juego (Fixnum hasta 2**30-1) ChaCha20 no debe
  # crear ni un Bignum. En 64 bits o Ruby >= 2.4 no aplica.
  def test_chacha20_sin_bignum_en_32_bits
    return unless (2 ** 30).class != (2 ** 29).class
    key = random_bytes(32)
    nonce = random_bytes(12)
    data = random_bytes(200)
    P2P::Crypto.chacha20(key, 1, nonce, data)
    contar = proc { n = 0; ObjectSpace.each_object(Object.const_get(:Bignum)) { n += 1 }; n }
    GC.disable
    begin
      antes = contar.call
      5.times { P2P::Crypto.chacha20(key, 1, nonce, data) }
      despues = contar.call
    ensure
      GC.enable
    end
    assert_equal(antes, despues, "ChaCha20 creo #{despues - antes} Bignum")
  end

  # --- codigos ---------------------------------------------------------------

  def test_codigo_ida_y_vuelta_y_tolerancias
    code = P2P::LinkCode.encode(P2P::LinkCode::HOST, "88.1.1.1", 50001, "192.168.18.10", 40001, "abcdef")
    assert_equal(39, code.size)
    info = P2P::LinkCode.decode(code)
    assert_equal(P2P::LinkCode::HOST, info[:kind])
    assert_equal(["88.1.1.1", 50001], info[:public])
    assert_equal(["192.168.18.10", 40001], info[:local])
    assert_equal("abcdef", info[:secret])
    # minusculas, espacios y O/I/L confundidas se aceptan
    variante = code.downcase.gsub("-", " ").tr("01", "ol")
    assert(P2P::LinkCode.decode(variante), "deberia tolerar minusculas y O/I/L")
    # un caracter cambiado lo detecta el CRC
    roto = code.dup
    roto[0, 1] = (roto[0, 1] == "A" ? "B" : "A")
    assert_nil(P2P::LinkCode.decode(roto), "el CRC deberia detectar un caracter cambiado")
    assert_nil(P2P::LinkCode.decode(code[0, 30]))
  end

  def test_stun_parse_xor_mapped
    req = P2P::Stun.request("123456789012")
    resp = FakeNet.stun_reply(req, "88.1.1.1", 54626)
    assert_equal(["123456789012", "88.1.1.1", 54626], P2P::Stun.parse(resp))
  end

  # --- enlace ------------------------------------------------------------

  def test_hole_punching_con_nat_restringido_y_sesion_completa
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? },
      "no conectaron: host=#{host.state} guest=#{guest.state}")
    assert_include(@logs.join("\n"), "mapeo independiente")
    sclock = FakeClock.new
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => sclock).start
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => sclock).start
    60.times do
      step([host, guest])
      sclock.advance(0.05)
      hs.update
      gs.update
    end
    assert_equal(:connected, hs.state)
    assert_equal(:connected, gs.state)
    assert_equal("Luis", hs.peer["name"])
    assert_equal("Ana", gs.peer["name"])
    assert(hs.stats[:pings] + hs.stats[:pongs] > 0, "no hubo latido")
  end

  def test_entrega_ordenada_con_30_por_ciento_de_perdida
    host, guest = pair
    assert(until_true([host, guest], 10) { host.connected? && guest.connected? })
    FakeNet.loss = 0.3
    enviados = []
    30.times do |i|
      frame = P2P::Protocol.encode(P2P::Protocol::PING, "msg-#{i}")
      enviados << frame
      guest.send_frame(frame)
    end
    recibidos = []
    until_true([host, guest], 20) do
      recibidos.concat(host.poll)
      recibidos.size >= 30
    end
    assert_equal(enviados, recibidos, "faltan o estan desordenados")
    assert(guest.stats[:retx] > 0, "con perdida deberia haber retransmisiones")
  end

  def test_paquetes_manipulados_y_repetidos_se_descartan
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? })
    capturado = nil
    original = Win32API.handlers["sendto"]
    Win32API.define("sendto") do |fd, data, len, flags, addr, alen|
      capturado = FakeWinsock.binary(data[0, len]) if fd == guest_fd(guest)
      original.call(fd, data, len, flags, addr, alen)
    end
    guest.send_frame("hola")
    step([host, guest])
    assert_equal(["hola"], host.poll)
    hfd = guest_fd(host)
    # Repeticion exacta del paquete capturado.
    FakeNet.sockets[hfd][:inbox] << [capturado, "95.2.2.2", 1]
    # Paquete con un byte cambiado.
    roto = capturado.dup
    roto[-1, 1] = [roto[-1, 1].unpack("C")[0] ^ 0xff].pack("C")
    FakeNet.sockets[hfd][:inbox] << [roto, "95.2.2.2", 1]
    step([host])
    assert_equal([], host.poll, "se entrego un paquete repetido o manipulado")
    assert(host.stats[:replay] >= 1, "no conto la repeticion")
    assert(host.stats[:bad] >= 1, "no conto el paquete manipulado")
  end

  def guest_fd(link)
    link.instance_variable_get(:@socket).fd
  end

  # El amigo tarda en pegar los codigos y el NAT olvida los puertos por los
  # que no sale nada: el puerto del codigo tiene que seguir vivo.
  def test_espera_larga_del_codigo_de_vuelta_mantiene_el_puerto
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    [a, b].each { |m| m.ttl = 30.0; m.clock = @clock }
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code }, "el anfitrion no obtuvo codigo")
    code = host.code
    (90 / 0.25).to_i.times { step([host], 0.25) }
    guest = new_link(:guest, b, :peer_code => P2P::LinkCode.decode(code))
    assert(until_true([host, guest], 3) { guest.code }, "el invitado no obtuvo codigo")
    (90 / 0.25).to_i.times { step([host, guest], 0.25) }
    assert_equal(code, host.code)
    assert(host.accept_peer_code(guest.code), host.last_error.to_s)
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? },
           "no conecta tras una espera larga: #{@logs.last(4).inspect}")
  end

  # El invitado espera a que su amigo pegue el codigo: aguanta 10 minutos sin
  # llenar la red de paquetes, y si se rinde no le echa la culpa al NAT.
  def test_invitado_espera_diez_minutos_y_explica_por_que_se_rinde
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    [a, b].each { |m| m.ttl = 30.0; m.clock = @clock }
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code })
    guest = new_link(:guest, b, :peer_code => P2P::LinkCode.decode(host.code))
    assert(until_true([host, guest], 3) { guest.code })
    assert_include(guest.status_text, "pegue tu codigo")
    (100 / 0.25).to_i.times { step([host, guest], 0.25) }
    before = guest.stats[:sent]
    (380 / 0.25).to_i.times { step([host, guest], 0.25) }
    assert(guest.stats[:sent] - before <= 2 * 381, "demasiados paquetes esperando")
    assert(host.accept_peer_code(guest.code), host.last_error.to_s)
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? },
           "no conecta tras 8 minutos: #{@logs.last(4).inspect}")

    solo = new_link(:guest, b, :peer_code => P2P::LinkCode.decode(host.code))
    assert(until_true([solo], 3) { solo.code })
    (610 / 0.25).to_i.times { step([solo], 0.25) }
    assert_equal(:failed, solo.state)
    assert_include(solo.last_error, "tu amigo no conecto en 10 min")
  end

  # Si aun asi el router cambia el puerto, el codigo que ensena el menu se
  # actualiza y el que ya se envio sigue teniendo el mismo secreto.
  def test_puerto_cambiado_mientras_se_espera_actualiza_el_codigo
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code }, "el anfitrion no obtuvo codigo")
    before = P2P::LinkCode.decode(host.code)
    a.rebind!
    assert(until_true([host], 40) { P2P::LinkCode.decode(host.code)[:public] != before[:public] },
           "el codigo sigue con el puerto viejo")
    after = P2P::LinkCode.decode(host.code)
    assert_equal(before[:secret], after[:secret])
    assert_equal(before[:local], after[:local])
    assert(host.waiting_code?)
  end

  def test_tercero_con_solo_el_codigo_del_anfitrion_no_entra
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? })
    intruso_m = FakeNet.machine("X", "172.16.0.9", "77.7.7.7")
    intruso = new_link(:guest, intruso_m, :peer_code => P2P::LinkCode.decode(host.code))
    until_true([host, guest, intruso], 2) { false }
    assert(!intruso.connected?, "el intruso no deberia conectar")
    assert_equal([], host.poll)
  end

  def test_nat_simetrico_en_los_dos_lados_falla_con_mensaje
    host, guest = pair(:sym_a => true, :sym_b => true)
    until_true([host, guest], 40) { host.closed? }
    assert(host.closed?, "deberia rendirse")
    assert_include(host.last_error, "no se pudo conectar")
    assert_include(@logs.join("\n"), "mapeo dependiente")
  end

  def test_misma_lan_sin_stun_conecta_por_ip_local
    FakeNet.stun_down = true
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "192.168.18.11", "88.1.1.1")
    host = new_link(:host, a)
    assert(until_true([host], 6) { host.code })
    assert_include(@logs.join("\n"), "STUN sin respuesta")
    guest = new_link(:guest, b, :peer_code => P2P::LinkCode.decode(host.code))
    assert(until_true([host, guest], 6) { guest.code })
    assert(host.accept_peer_code(guest.code))
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? },
      "en la misma LAN deberia conectar por IP local")
  end

  def test_codigo_de_vuelta_invalido_o_propio
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code })
    assert_equal(false, host.accept_peer_code("XXXX"))
    assert_include(host.last_error, "no valido")
    assert_equal(false, host.accept_peer_code(host.code))
  end

  def test_cierre_avisa_al_otro_lado
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? })
    guest.close
    step([host])
    assert(host.closed?, "el anfitrion deberia ver el cierre")
  end

  def test_codigo_de_otra_version_se_rechaza_con_mensaje
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    host = new_link(:host, a)
    assert(until_true([host], 3) { host.code })
    actual = P2P::LinkCode.decode(host.code)
    assert_equal(P2P::LinkCode::VERSION, actual[:version])
    # Codigo de vuelta con el formato de 0.2.0-beta.1/2 (version 0).
    viejo = P2P::LinkCode.encode(P2P::LinkCode::GUEST, "95.2.2.2", 50001, "10.0.0.20", 40001, "zyxwvu")
    viejo = recodificar_version(viejo, 0)
    assert_equal(0, P2P::LinkCode.decode(viejo)[:version])
    assert_equal(false, host.accept_peer_code(viejo))
    assert_include(host.last_error, "otra version de PokePeer")
    assert_include(host.last_error, "v0")
  end

  def recodificar_version(code, version)
    clean = code.delete("-")
    value = 0
    clean.each_byte { |c| value = (value << 5) | P2P::LinkCode::ALPHABET.index(c.chr) }
    bytes = []
    20.times { |i| bytes.unshift((value >> (8 * i)) & 0xff) }
    bytes[0] = (version << 4) | (bytes[0] & 0x0f)
    bytes[19] = P2P::LinkCode.crc8(bytes[0, 19])
    value = 0
    bytes.each { |b| value = (value << 8) | b }
    chars = ""
    32.times { |i| chars = P2P::LinkCode::ALPHABET[(value >> (5 * i)) & 31, 1] + chars }
    (0...8).map { |i| chars[i * 4, 4] }.join("-")
  end

  # Tipos de los paquetes que manda un enlace ("PZ" + tipo + seq).
  def espiar_tipos(link)
    tipos = []
    fd = guest_fd(link)
    original = Win32API.handlers["sendto"]
    Win32API.define("sendto") do |sfd, data, len, flags, addr, alen|
      tipos << data[2, 1].unpack("C")[0] if sfd == fd && data[0, 2] == "PZ"
      original.call(sfd, data, len, flags, addr, alen)
    end
    tipos
  end

  # El acuse viaja dentro del DATA de respuesta; ACK suelto solo si no sale
  # ningun DATA en ACK_DELAY.
  def test_acuse_dentro_de_los_datos_y_ack_suelto_retrasado
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? })
    tipos = espiar_tipos(host)
    guest.send_frame("ping")
    step([host, guest], 0.01)
    assert_equal(["ping"], host.poll)
    host.send_frame("pong")          # contesta enseguida: el acuse va dentro
    step([host, guest], 0.01)
    assert_equal(["pong"], guest.poll)
    assert_equal(0, guest.instance_variable_get(:@unacked).size, "el DATA del anfitrion no llevaba el acuse")
    assert_equal([P2P::Link::DATA], tipos, "no deberia haber ACK suelto")
    # Sin nada que contestar: un ACK suelto, pero no antes de ACK_DELAY.
    tipos.clear
    guest.send_frame("otro")
    step([host, guest], 0.01)
    assert_equal([], tipos)
    step([host, guest], P2P::Link::ACK_DELAY)
    assert_equal([P2P::Link::ACK], tipos)
    step([host, guest], 0.01)
    assert_equal(0, guest.instance_variable_get(:@unacked).size)
  end

  # Antes: 1 latido/s y un ACK por cada DATA, unos 7,9 paquetes/s por jugador.
  def test_sesion_parada_manda_pocos_paquetes
    host, guest = pair
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? })
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => @clock).start
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => @clock).start
    100.times { step([host, guest]); hs.update; gs.update }
    assert(hs.connected? && gs.connected?)
    enviados = host.stats[:sent]
    recibidos = host.stats[:received]
    segundos = 30
    (segundos * 20).times { step([host, guest]); hs.update; gs.update }
    assert(hs.connected? && gs.connected?, "la sesion se corto")
    por_segundo = (host.stats[:sent] - enviados + host.stats[:received] - recibidos) / segundos.to_f
    assert(por_segundo <= 3.0, "demasiados paquetes: #{por_segundo}/s")
    assert(hs.latency, "sin latencia medida")
  end

  # --- reconexion ------------------------------------------------------------

  def conectados(opts = {})
    host, guest = pair(opts)
    assert(until_true([host, guest], 5) { host.connected? && guest.connected? },
      "no conectaron: host=#{host.state} guest=#{guest.state}")
    [host, guest]
  end

  def sesiones(host, guest)
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => @clock,
                          :logger => proc { |l| @logs << l }).start
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => @clock,
                          :logger => proc { |l| @logs << l }).start
    correr([host, guest], [hs, gs], 3)
    assert(hs.connected? && gs.connected?, "sin sesion")
    [hs, gs]
  end

  # El anfitrion rechaza y cierra: REJECT y aviso de cierre llegan juntos y el
  # invitado debe ver el motivo, no "el otro jugador cerro el enlace".
  def test_motivo_del_rechazo_llega_por_el_enlace_directo
    host, guest = conectados
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => @clock).start
    gs = P2P::Session.new(guest, { "name" => "Luis", "mod" => "0.5.0-beta.1" },
                          :role => :guest, :clock => @clock).start
    correr([host, guest], [hs, gs], 3)
    assert_equal(:rejected, hs.state)
    assert_equal(:rejected, gs.state, gs.last_error.to_s)
    assert_include(gs.last_error, "versiones distintas de PokePeer")
  end

  # Hasta 0.5.0-beta.8 se miraba si el enlace estaba cerrado ANTES de leer. El
  # anfitrion espera al acuse para cerrar, y asi ese jugador tambien ve el
  # motivo; con paquetes perdidos, se reenvia.
  def test_motivo_del_rechazo_llega_a_versiones_antiguas
    host, guest = conectados
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => @clock).start
    hola = P2P::Protocol.normalize_identity("name" => "Luis", "mod" => "0.5.0-beta.7")
    guest.send_frame(P2P::Protocol.encode_message(P2P::Protocol::HELLO, hola))
    motivo = nil
    60.times do |i|
      FakeNet.machines[1].offline = (i > 0 && i < 8)
      step([host, guest])
      hs.update
      break if guest.closed?
      guest.poll.each do |frame|
        type, values = P2P::Protocol.decode_frame(frame)
        motivo = values["reason"] if type == P2P::Protocol::REJECT
      end
    end
    assert_include(motivo.to_s, "Falta actualizar PokePeer en el invitado")
    assert(host.closed?, "el anfitrion no cierra tras el acuse")
  end

  # Un anfitrion antiguo no compara la version del mod: lo rechaza el invitado,
  # que tambien le dice el motivo.
  def test_invitado_que_rechaza_avisa_al_anfitrion
    host, guest = conectados
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => @clock).start
    hola = P2P::Protocol.normalize_identity("name" => "Ana", "mod" => "0.5.0-beta.7")
    host.send_frame(P2P::Protocol.encode_message(P2P::Protocol::WELCOME, hola))
    motivo = nil
    60.times do
      step([host, guest])
      gs.update
      break if host.closed?
      host.poll.each do |frame|
        type, values = P2P::Protocol.decode_frame(frame)
        motivo = values["reason"] if type == P2P::Protocol::REJECT
      end
    end
    assert_equal(:rejected, gs.state)
    assert_include(motivo.to_s, "Falta actualizar PokePeer en el anfitrion")
    assert(guest.closed?, "el invitado no cierra tras el acuse")
  end

  # Si el otro no contesta, el enlace rechazado se cierra igual.
  def test_rechazo_sin_acuse_no_deja_el_enlace_abierto
    host, guest = conectados
    guest.close
    host.send_frame("x")
    host.finish
    assert(until_true([host], 5) { host.closed? }, "sigue abierto")
  end

  # Avanza el reloj de 50 en 50 ms; con bloque, para en cuanto sea cierto.
  def correr(links, sessions, seconds)
    (seconds / 0.05).to_i.times do
      step(links)
      sessions.each { |x| x.update }
      return true if block_given? && yield
    end
    block_given? ? yield : true
  end

  # Wi-Fi que parpadea 8 s: la sesion no se corta (pausa), el menu dice
  # reconectando y despues todo sigue.
  def test_corte_breve_se_recupera_y_la_sesion_sigue
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    b = FakeNet.machines[1]
    b.offline = true
    assert(correr([host, guest], [hs, gs], 5) { host.reconnecting? && guest.reconnecting? },
      "no paso a reconectar: host=#{host.state} guest=#{guest.state}")
    assert_include(host.status_text, "reconectando")
    correr([host, guest], [hs, gs], 3)       # 8 s de corte en total
    assert(hs.connected? && gs.connected?, "la sesion se corto durante la reconexion: #{hs.last_error}")
    assert(hs.paused? && gs.paused?, "la sesion deberia estar en pausa")
    b.offline = false
    assert(correr([host, guest], [hs, gs], 3) { host.connected? && guest.connected? && !hs.paused? && !gs.paused? },
      "no se recupero: host=#{host.state} guest=#{guest.state}")
    pongs = hs.stats[:pongs]
    correr([host, guest], [hs, gs], 5)
    assert(hs.connected? && gs.connected?)
    assert(hs.stats[:pongs] > pongs, "el latido no volvio")
    assert(hs.latency && hs.latency < 1000, "latencia absurda tras el corte: #{hs.latency.inspect}")
    assert_include(@logs.join("\n"), "conexion recuperada")
    assert_equal(1, host.stats[:reconnects])
  end

  # Frames enviados antes y durante el corte: llegan todos, en orden y una
  # sola vez, en los dos sentidos.
  def test_reconexion_no_pierde_ni_duplica_frames
    host, guest = conectados
    b = FakeNet.machines[1]
    de_guest = []
    de_host = []
    3.times { |i| de_guest << "g#{i}"; guest.send_frame("g#{i}") }
    b.offline = true
    step([host, guest])
    3.times { |i| de_host << "h#{i}"; host.send_frame("h#{i}") }
    until_true([host, guest], 5) { guest.reconnecting? }
    3.upto(5) { |i| de_guest << "g#{i}"; guest.send_frame("g#{i}") }
    until_true([host, guest], 4) { false }
    b.offline = false
    recibido_host = []
    recibido_guest = []
    until_true([host, guest], 6) do
      recibido_host.concat(host.poll)
      recibido_guest.concat(guest.poll)
      recibido_host.size >= 6 && recibido_guest.size >= 3
    end
    until_true([host, guest], 2) { recibido_host.concat(host.poll); recibido_guest.concat(guest.poll); false }
    assert_equal(de_guest, recibido_host, "el anfitrion perdio o duplico frames")
    assert_equal(de_host, recibido_guest, "el invitado perdio o duplico frames")
  end

  # Corte largo: los dos cierran con un mensaje claro, no antes de la
  # ventana de reconexion y sin quedarse colgados.
  def test_corte_largo_cierra_limpio_con_mensaje
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    FakeNet.machines[1].offline = true
    inicio = @clock.call
    correr([host, guest], [hs, gs], 20)
    assert(!host.closed? && hs.connected?, "cerro antes de agotar la reconexion")
    assert(correr([host, guest], [hs, gs], 15) { host.closed? && guest.closed? },
      "no cerro tras el corte largo")
    duracion = @clock.call - inicio
    # El silencio se cuenta desde el ultimo paquete, que pudo llegar hasta un
    # latido antes del corte.
    assert(duracion >= P2P::Link::RECONNECT_WINDOW, "cerro demasiado pronto: #{duracion}")
    assert(duracion <= P2P::Link::SILENCE + P2P::Link::RECONNECT_WINDOW + 1.0, "tardo demasiado: #{duracion}")
    assert_include(host.last_error, "no volvio")
    correr([host, guest], [hs, gs], 0.2)
    assert_equal(:disconnected, hs.state)
    assert_include(hs.last_error, "no volvio")
    assert(gs.disconnected?)
  end

  # Contrato observado en la maquina real (p2p.log, 2026-12-01 20:24):
  # 3,5 s sin paquetes -> reconectando; 25 s de ventaja -> "codigos nuevos";
  # la sesion se desconecta con "transporte cerrado". No es un bug: el par
  # desaparecio o cambio de direccion y no hay forma de rehandshake sin
  # codigos nuevos. Se fija aqui para no alargar el timeout ni anadir
  # reintentos que romperian la compatibilidad con beta.6.
  def test_corte_largo_25s_cierra_con_codigos_nuevos_y_sesion_desconectada
    assert_equal(25.0, P2P::Link::RECONNECT_WINDOW)
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    FakeNet.machines[1].offline = true
    assert(correr([host, guest], [hs, gs], 5) { host.reconnecting? }, "no paso a reconectar")
    inicio = @clock.call
    correr([host, guest], [hs, gs], P2P::Link::RECONNECT_WINDOW - 0.1)
    assert(!host.closed?, "el enlace cerro antes de agotar los 25 s")
    assert(hs.connected?, "la sesion se corto antes de tiempo: #{hs.last_error}")
    assert_include(@logs.join("\n"), "sin paquetes del otro jugador en 3.5s: reconectando")
    assert(correr([host, guest], [hs, gs], 0.5) { host.closed? }, "no cerro al agotar los 25 s")
    assert(@clock.call - inicio >= P2P::Link::RECONNECT_WINDOW, "cerro antes de 25 s")
    assert_include(host.last_error, "no volvio en 25s")
    assert_include(host.last_error, "haced codigos nuevos")
    correr([host, guest], [hs, gs], 0.2)
    assert_equal(:disconnected, hs.state)
    assert_include(hs.last_error, "transporte cerrado")
    assert_include(hs.last_error, "codigos nuevos")
    assert_include(@logs.join("\n"), "P2P Session [guest] desconectado: transporte cerrado")
  end

  # El NAT del invitado pierde el mapeo y sale por otro puerto. Si el NAT
  # del anfitrion filtra solo por IP (o no hay NAT), el anfitrion acepta la
  # direccion nueva y todo sigue.
  def test_cambio_de_puerto_del_otro_lado_se_recupera
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    FakeNet.machines[0].filter = :address
    antes = host.peer_addr
    FakeNet.machines[1].rebind!
    correr([host, guest], [hs, gs], 8)
    assert(host.connected? && guest.connected?, "no se recupero: host=#{host.state} guest=#{guest.state}")
    assert(hs.connected? && gs.connected?, "la sesion se corto: #{hs.last_error} / #{gs.last_error}")
    assert(host.peer_addr != antes, "el anfitrion no cambio de direccion (#{antes.inspect})")
    assert_include(@logs.join("\n"), "el otro jugador cambio a")
  end

  # Limite documentado: si el NAT del anfitrion filtra por direccion:puerto,
  # el puerto nuevo del invitado no entra y no hay forma de saberlo sin
  # codigos nuevos. Se cierra limpio con un mensaje que lo dice.
  def test_cambio_de_puerto_con_filtro_estricto_cierra_y_pide_codigos_nuevos
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    FakeNet.machines[1].rebind!
    assert(correr([host, guest], [hs, gs], 35) { host.closed? && guest.closed? }, "no cerro")
    assert_include(host.last_error, "codigos nuevos")
    assert(hs.disconnected? || correr([host, guest], [hs, gs], 0.2) { hs.disconnected? })
  end

  # Corte de un solo sentido: el invitado no recibe nada pero lo suyo llega.
  # El anfitrion no lo da por caido aunque no lleguen frames de sesion.
  def test_corte_en_un_solo_sentido_no_corta_la_sesion
    host, guest = conectados
    hs, gs = sesiones(host, guest)
    b = FakeNet.machines[1]
    b.deaf = true
    correr([host, guest], [hs, gs], 9)
    assert(guest.reconnecting?, "el invitado deberia estar reconectando")
    assert(host.reconnecting?, "el anfitrion deberia saber que el otro no le oye")
    assert(hs.connected? && gs.connected?, "la sesion se corto: #{hs.last_error} / #{gs.last_error}")
    b.deaf = false
    assert(correr([host, guest], [hs, gs], 3) { !host.reconnecting? && !guest.reconnecting? },
      "no se recupero")
    pongs = gs.stats[:pongs]
    correr([host, guest], [hs, gs], 5)
    assert(hs.connected? && gs.connected?)
    assert(gs.stats[:pongs] > pongs, "el latido no volvio")
  end

  def test_runtime_muestra_reconectando
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    opts = { :stun_servers => STUNS, :clock => @clock }
    FakeNet.current = a
    ra = P2P::Runtime.new(:log => proc { |l| @logs << l }, :scripts_path => "no",
                          :link_opts => opts.merge(:local_ip => a.private_ip),
                          :pump => proc { @clock.advance(0.05) })
    rb = P2P::Runtime.new(:log => proc { |l| @logs << l }, :scripts_path => "no",
                          :link_opts => opts.merge(:local_ip => b.private_ip),
                          :pump => proc { @clock.advance(0.05) })
    code = ra.link_host
    FakeNet.current = b
    back = rb.link_join(code)
    assert(ra.link_accept(back), ra.last_error.to_s)
    60.times { @clock.advance(0.05); ra.update; rb.update }
    assert(ra.session && ra.session.connected?, "sin sesion: #{ra.status}")
    # La sesion del runtime usa el reloj de verdad: se fuerza una latencia.
    ra.session.instance_variable_set(:@latency, 42)
    estado = ra.status
    lineas_cortas(estado)
    assert_include(estado, "Estado: conectado (enlace directo)")
    assert_include(estado, "Entrenador: Jugador (ID 0)")
    assert_include(estado, "Latencia: 42 ms")
    assert_include(estado, "Su PokePeer: #{P2P::MOD_VERSION}")
    b.offline = true
    100.times { @clock.advance(0.05); ra.update; rb.update }
    estado = ra.status
    lineas_cortas(estado)
    assert_include(estado, "Estado: reconectando...")
    assert_include(estado, "Latencia: --")
    b.offline = false
    40.times { @clock.advance(0.05); ra.update; rb.update }
    assert(ra.status.downcase.index("reconectando").nil?, "sigue reconectando: #{ra.status}")
    assert(ra.session.connected?)
    # Corte largo: el motivo cabe en la ventana (titulo + 4 lineas).
    b.offline = true
    (35 * 20).times { @clock.advance(0.05); ra.update; rb.update }
    estado = ra.status
    assert_include(estado, "Desconectado:")
    assert_include(estado, "codigos nuevos")
    assert(estado.size <= 3 * 43 + 14, "motivo demasiado largo para la ventana: #{estado.inspect}")
  end

  # La ventana de estado tiene 5 lineas de ~43 caracteres y la primera es
  # el titulo con la version.
  def lineas_cortas(texto)
    lineas = texto.split("\n")
    assert(lineas.size <= 4, "demasiadas lineas: #{texto.inspect}")
    lineas.each { |l| assert(l.size <= 43, "linea demasiado larga: #{l.inspect}") }
  end

  # --- runtime: flujo completo de dos jugadores --------------------------------

  def test_runtime_crear_unirse_y_sesion
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    opts = { :stun_servers => STUNS }
    FakeNet.current = a
    ra = P2P::Runtime.new(:log => proc { |l| @logs << l }, :scripts_path => "no",
                          :link_opts => opts.merge(:local_ip => a.private_ip))
    rb = P2P::Runtime.new(:log => proc { |l| @logs << l }, :scripts_path => "no",
                          :link_opts => opts.merge(:local_ip => b.private_ip))
    code = ra.link_host
    assert(code, "link_host fallo: #{ra.last_error}")
    assert(ra.link_waiting_code?)
    FakeNet.current = b
    assert_equal(false, rb.link_join(code.sub(/^./, code[0, 1] == "Z" ? "Y" : "Z")))
    back = rb.link_join(code)
    assert(back, "link_join fallo: #{rb.last_error}")
    assert(ra.link_accept(back), ra.last_error.to_s)
    limite = Time.now.to_f + 5
    while Time.now.to_f < limite
      ra.update
      rb.update
      break if ra.session && rb.session && ra.session.connected? && rb.session.connected?
    end
    assert(ra.session && ra.session.connected?, "sesion anfitrion: #{ra.status}")
    assert(rb.session && rb.session.connected?, "sesion invitado: #{rb.status}")
    assert_include(ra.status, "Estado: conectado (enlace directo)")
    rb.leave
    limite = Time.now.to_f + 2
    ra.update while Time.now.to_f < limite && ra.session.connected?
    assert(!ra.session.connected?, "el anfitrion no detecto que el invitado se fue")
  end
end
