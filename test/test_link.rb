# Enlace directo (link.rb + crypto.rb) sobre una red UDP FALSA con NAT.
# FakeNet reproduce lo medido en la red real del dueno: mapeo independiente
# del destino y filtrado restringido por direccion:puerto. Tambien NAT
# simetrico, perdida de paquetes, misma LAN y STUN caido.

module FakeNet
  STUN_IP = "1.1.1.1"
  STUN2_IP = "1.0.0.1"

  class Machine
    attr_reader :name, :private_ip, :public_ip, :nat
    attr_accessor :symmetric

    def initialize(name, private_ip, public_ip, nat = true)
      @name = name
      @private_ip = private_ip
      @public_ip = public_ip
      @nat = nat
      @symmetric = false
      @maps = {}
      @next_public = 50000 + rand(1000)
      @allowed = {}
    end

    # Puerto publico para (puerto privado, destino).
    def map(port, dest)
      return port unless @nat
      key = @symmetric ? [port, dest] : port
      @maps[key] ||= (@next_public += 1)
    end

    def allow(port, dest)
      (@allowed[port] ||= {})[dest] = true
    end

    def allowed?(port, src)
      return true unless @nat
      !!(@allowed[port] && @allowed[port][src])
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
      @sockets[fd][:inbox] << [data, ip, port] if @sockets[fd]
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
    40.times do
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
    assert_include(ra.status, "estado: connected")
    rb.leave
    limite = Time.now.to_f + 2
    ra.update while Time.now.to_f < limite && ra.session.connected?
    assert(!ra.session.connected?, "el anfitrion no detecto que el invitado se fue")
  end
end
