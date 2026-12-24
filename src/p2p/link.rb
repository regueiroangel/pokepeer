# PokePeer Online - enlace directo sin servidores (Ruby 1.8.7 compatible).
#
# Tipo Tailscale reducido a lo minimo, solo para intercambiar o luchar:
#   * STUN publico (Google/Cloudflare) para saber la IP:puerto publica.
#   * Dos codigos que los jugadores se pasan por chat (ida y vuelta).
#   * Hole punching UDP: los dos PCs se envian paquetes a la vez.
#   * Cada paquete va cifrado y autenticado (ChaCha20-Poly1305, crypto.rb)
#     con claves derivadas de los secretos de los dos codigos.
#   * Entrega fiable y ordenada encima de UDP para los frames de Session.
# Sin hilos: Runtime llama a update una vez por frame. Nada escucha fuera de
# una sala abierta y un enlace solo sirve para una partida.
module P2P
  module Win32
    SENDTO   = Api.new(DLL, "sendto", "lpllpl", "l")
    RECVFROM = Api.new(DLL, "recvfrom", "lpllpp", "l")
    SOCK_DGRAM   = 2
    IPPROTO_UDP  = 17
    WSAEMSGSIZE  = 10040
  end

  # Socket UDP no bloqueante sobre ws2_32.
  class UdpSocket
    attr_reader :fd

    def self.open(port = 0)
      fd = Win32::SOCKET.call(Win32::AF_INET, Win32::SOCK_DGRAM, Win32::IPPROTO_UDP)
      raise ConnectionError, "socket UDP fallo: #{Win32.last_error}" if fd < 0
      sock = new(fd)
      begin
        sock.bind(port)
      rescue Exception
        sock.close
        raise
      end
      sock
    end

    # IP de la red local: connect UDP (no envia nada) y getsockname.
    def self.local_ip
      fd = Win32::SOCKET.call(Win32::AF_INET, Win32::SOCK_DGRAM, Win32::IPPROTO_UDP)
      return "0.0.0.0" if fd < 0
      begin
        addr = P2P::Socket.sockaddr("8.8.8.8", 53)
        return "0.0.0.0" if Win32::CONNECT.call(fd, addr, addr.size) != 0
        buf = "\0" * 16
        len = [16].pack("l")
        return "0.0.0.0" if Win32::GETSOCKNAME.call(fd, buf, len) != 0
        ip = buf[4, 4].unpack("C4").join(".")
        return ip
      rescue Exception
        return "0.0.0.0"
      ensure
        Win32::CLOSESOCKET.call(fd)
      end
    end

    def initialize(fd)
      @fd = fd
      @closed = false
      # Buffers reutilizados: recv_from se llama en cada frame.
      @buf = "\0" * 2048
      @from = "\0" * 16
      r = Win32::IOCTLSOCKET.call(@fd, Win32::FIONBIO, [1].pack("l"))
      raise ConnectionError, "ioctlsocket UDP fallo: #{Win32.last_error}" if r != 0
    end

    def bind(port)
      addr = P2P::Socket.sockaddr("0.0.0.0", port)
      r = Win32::BIND.call(@fd, addr, addr.size)
      raise ConnectionError, "bind UDP fallo: #{Win32.last_error}" if r != 0
      true
    end

    def local_port
      buf = "\0" * 16
      len = [16].pack("l")
      return 0 if Win32::GETSOCKNAME.call(@fd, buf, len) != 0
      buf[2, 2].unpack("n")[0]
    end

    def send_to(ip, port, data)
      return false if @closed
      addr = P2P::Socket.sockaddr(ip, port)
      n = Win32::SENDTO.call(@fd, data, data.size, 0, addr, addr.size)
      n >= 0
    end

    # [datos, ip, puerto] o nil si no hay nada. En Windows un ICMP "port
    # unreachable" aparece como WSAECONNRESET en recvfrom: se ignora.
    def recv_from
      return nil if @closed
      buf = @buf
      from = @from
      8.times do
        fromlen = [16].pack("l")
        n = Win32::RECVFROM.call(@fd, buf, 2048, 0, from, fromlen)
        if n < 0
          err = Win32.last_error
          next if err == Win32::WSAECONNRESET || err == Win32::WSAEMSGSIZE
          return nil
        end
        # Nunca mandamos tanto (MAX_FRAME); asi buf[0, n] siempre copia.
        next if n >= 2048
        return [Crypto.binary(buf[0, n]), from[4, 4].unpack("C4").join("."),
                from[2, 2].unpack("n")[0]]
      end
      nil
    end

    def close
      return if @closed
      Win32::CLOSESOCKET.call(@fd)
      @closed = true
    end

    def closed?
      @closed
    end
  end

  # Cliente STUN minimo (RFC 5389): Binding Request -> XOR-MAPPED-ADDRESS.
  module Stun
    SERVERS = [["stun.l.google.com", 19302], ["stun.cloudflare.com", 3478],
               ["stun1.l.google.com", 19302]]
    MAGIC = 0x2112A442

    def self.request(tid)
      [0x0001, 0, MAGIC].pack("nnN") + tid
    end

    def self.stun?(data)
      data.size >= 20 && data[4, 4].unpack("N")[0] == MAGIC
    end

    # Devuelve [tid, ip, puerto] o nil.
    def self.parse(data)
      return nil unless stun?(data)
      type, length = data[0, 4].unpack("nn")
      return nil unless type == 0x0101
      tid = data[8, 12]
      pos = 20
      limit = [20 + length, data.size].min
      while pos + 4 <= limit
        attr, len = data[pos, 4].unpack("nn")
        value = data[pos + 4, len].to_s
        if (attr == 0x0020 || attr == 0x0001) && value.size >= 8 && value[1, 1].unpack("C")[0] == 1
          port = value[2, 2].unpack("n")[0]
          ip = value[4, 4].unpack("C4")
          if attr == 0x0020
            port ^= (MAGIC >> 16)
            mask = [MAGIC].pack("N").unpack("C4")
            ip = [ip[0] ^ mask[0], ip[1] ^ mask[1], ip[2] ^ mask[2], ip[3] ^ mask[3]]
          end
          return [tid, ip.join("."), port]
        end
        pos += 4 + len + ((4 - len % 4) % 4)
      end
      nil
    end
  end

  # Codigos para pasar por chat: 20 bytes -> 32 caracteres Crockford base32.
  #   [version 4 bits | tipo 4 bits][ip publica 4][puerto publico 2]
  #   [ip local 4][puerto local 2][secreto 6][crc8 1]
  # La version es la del formato de los paquetes del enlace: dos versiones
  # distintas no se entenderian, asi que se rechaza al pegar el codigo con
  # un mensaje claro. Los codigos de 0.2.0-beta.1/2 son la version 0.
  module LinkCode
    ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
    HOST = 1
    GUEST = 2
    VERSION = 1

    def self.crc8(bytes)
      crc = 0
      bytes.each do |b|
        crc ^= b
        8.times { crc = (crc & 0x80) != 0 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff }
      end
      crc
    end

    def self.encode(kind, public_ip, public_port, local_ip, local_port, secret)
      bytes = [(VERSION << 4) | kind] + ip_bytes(public_ip) + [public_port].pack("n").unpack("C2") +
              ip_bytes(local_ip) + [local_port].pack("n").unpack("C2") +
              Crypto.binary(secret).unpack("C*")[0, 6]
      bytes << crc8(bytes)
      value = 0
      bytes.each { |b| value = (value << 8) | b }
      chars = ""
      32.times do |i|
        chars = ALPHABET[(value >> (5 * i)) & 31, 1] + chars
      end
      groups = []
      8.times { |i| groups << chars[i * 4, 4] }
      groups.join("-")
    end

    # Hash con :kind, :version, :public, :local, :secret o nil si no es
    # valido. No mira la version: eso lo hace version_error. El texto debe
    # ser solo el codigo (se toleran guiones, espacios, minusculas y O/I/L);
    # para un mensaje con mas cosas alrededor usar scan.
    def self.decode(text)
      clean = Crypto.binary(text).upcase.tr("OIL", "011").gsub(/[^0-9A-Z]/, "")
      return nil unless clean.size == 32
      value = 0
      clean.each_byte do |c|
        idx = ALPHABET.index(c.chr)
        return nil if idx.nil?
        value = (value << 5) | idx
      end
      bytes = []
      20.times { |i| bytes.unshift((value >> (8 * i)) & 0xff) }
      return nil unless crc8(bytes[0, 19]) == bytes[19]
      kind = bytes[0] & 0x0f
      return nil unless kind == HOST || kind == GUEST
      {
        :kind => kind,
        :version => bytes[0] >> 4,
        :public => [bytes[1, 4].join("."), (bytes[5] << 8) | bytes[6]],
        :local => [bytes[7, 4].join("."), (bytes[11] << 8) | bytes[12]],
        :secret => Crypto.binary(bytes[13, 6].pack("C*"))
      }
    end

    # 32 caracteres limpios -> "XXXX-XXXX-...-XXXX".
    def self.format(clean)
      groups = []
      8.times { |i| groups << clean[i * 4, 4] }
      groups.join("-")
    end

    # Busca codigos PokePeer dentro de un texto cualquiera: lo que se copia
    # de WhatsApp/Discord/navegador puede traer el mensaje entero, comillas,
    # saltos de linea (\r\n), espacios duros, caracteres invisibles
    # (zero-width) o el codigo partido en varias lineas. Todo lo que no es
    # letra o cifra ASCII (incluidos los bytes >= 0x80 de UTF-8) separa
    # trozos; se prueban grupos de trozos seguidos que sumen 32 caracteres y
    # el CRC decide. Devuelve [[codigo_formateado, info], ...] sin repetidos,
    # en el orden en que aparecen.
    def self.scan(text)
      pieces = Crypto.binary(text).upcase.tr("OIL", "011").split(/[^0-9A-Z]+/)
      pieces = pieces.reject { |piece| piece.empty? }
      found = []
      seen = {}
      pieces.size.times do |first|
        joined = ""
        index = first
        while index < pieces.size && joined.size < 32
          joined += pieces[index]
          index += 1
        end
        candidates = []
        if joined.size == 32
          candidates << joined
        elsif joined.size > 32 && joined.size <= 40
          # Pegado a una palabra ("codigo:ABCD..." sin espacio) o con algo
          # detras: se prueba el principio y el final.
          candidates << joined[0, 32]
          candidates << joined[joined.size - 32, 32]
        end
        candidates.each do |clean|
          next if seen[clean]
          info = decode(clean)
          next unless info
          seen[clean] = true
          found << [format(clean), info]
        end
      end
      found
    end

    # Resumen seguro para el log: tamano y primeros caracteres visibles.
    def self.preview(text)
      shown = Crypto.binary(text).gsub(/[^ -~]/, "?")
      shown = shown[0, 40] + "..." if shown.size > 40
      shown.inspect
    end

    # Motivo legible si el codigo es de otra version del enlace, o nil.
    def self.version_error(info)
      return nil if info.nil? || info[:version] == VERSION
      mine = defined?(P2P::MOD_VERSION) ? " (tu PokePeer: #{P2P::MOD_VERSION})" : ""
      "ese codigo es de otra version de PokePeer (enlace v#{info[:version]}, " +
        "el tuyo v#{VERSION})#{mine}. Usad los dos la misma version"
    end

    def self.ip_bytes(ip)
      parts = ip.to_s.split(".").map { |x| x.to_i & 0xff }
      parts.size == 4 ? parts : [0, 0, 0, 0]
    end
  end

  # Portapapeles. Si algo falla devuelve nil/false, deja el motivo en
  # last_error y lo apunta en P2P\p2p.log (log), y el jugador puede copiar o
  # escribir el codigo a mano.
  #
  # Lectura, por orden:
  #   1. Input.clipboard de mkxp-z 1.3.0 (binding/input-binding.cpp:350,
  #      src/input.cpp:1233 SDL_GetClipboardText): UTF-8 desde
  #      CF_UNICODETEXT, sin tocar Win32API.
  #   2. Win32 CF_UNICODETEXT (13): lo que ponen WhatsApp, Discord y los
  #      navegadores. Se pasa a ASCII; lo demas queda como separador.
  #   3. Win32 CF_TEXT (1).
  # Win32API de mkxp-z 1.3.0 es MiniFFI (binding/miniffi-binding.cpp):
  # devuelve los enteros SIN signo (:331 ULONG2NUM) y un argumento "p" que no
  # sea Fixnum se toma como String (:250-258), asi que un puntero >= 2^30
  # (Bignum en el Ruby de 32 bits) pasado como "p" lanzaria TypeError. Por
  # eso handles y punteros van siempre como "l" (:271-273 NUM2ULONG) y solo
  # se comparan con 0.
  module Clipboard
    CF_TEXT = 1
    CF_UNICODETEXT = 13
    MAX_BYTES = 8192

    class << self
      # proc { |linea| } para P2P\p2p.log (lo pone el menu).
      attr_accessor :log
      # Motivo del ultimo fallo (o nil).
      attr_accessor :last_error
      # Objeto con clipboard/clipboard= (por defecto ::Input de mkxp-z).
      attr_writer :input
      # Clase tipo Win32API (por defecto ::Win32API).
      attr_writer :api_class
    end

    def self.input
      return @input if @input
      return ::Input if defined?(::Input)
      nil
    end

    def self.api_class
      return @api_class if @api_class
      return ::Win32API if defined?(::Win32API)
      nil
    end

    def self.note(message)
      @last_error = message
      begin
        @log.call("portapapeles: " + message.to_s) if @log
      rescue Exception
      end
      nil
    end

    def self.api(dll, name, proto, ret)
      @apis ||= {}
      klass = api_class
      raise "Win32API no disponible" unless klass
      key = klass.object_id.to_s + name + proto
      @apis[key] ||= klass.new(dll, name, proto, ret)
    end

    # Texto del portapapeles (String, puede ser "") o nil si no se pudo leer.
    def self.read
      @last_error = nil
      problems = []
      text = read_input(problems)
      return text if text && !text.strip.empty?
      [CF_UNICODETEXT, CF_TEXT].each do |format|
        begin
          other = read_win32(format, problems)
        rescue Exception => error
          problems << "Win32 formato #{format}: #{error.class}: #{error.message}"
          other = nil
        end
        return other if other && !other.strip.empty?
        text ||= other
      end
      note("no se pudo leer o esta vacio (" + problems.join("; ") + ")") if text.nil? || text.strip.empty?
      text
    end

    def self.read_input(problems)
      source = input
      return nil unless source && source.respond_to?(:clipboard)
      value = source.clipboard
      if value.nil?
        problems << "Input.clipboard devolvio nil"
        return nil
      end
      value = Crypto.binary(value)
      problems << "Input.clipboard vacio" if value.strip.empty?
      value
    rescue Exception => error
      problems << "Input.clipboard: #{error.class}: #{error.message}"
      nil
    end

    # Lee un formato con OpenClipboard/GetClipboardData/GlobalLock. El tamano
    # sale de GlobalSize (no de lstrlen, que podria leer fuera del bloque).
    def self.read_win32(format, problems)
      return nil unless api_class
      opened = false
      3.times do
        if api("user32", "OpenClipboard", "l", "l").call(0) != 0
          opened = true
          break
        end
      end
      unless opened
        problems << "OpenClipboard fallo (otra aplicacion lo tiene abierto)"
        return nil
      end
      begin
        if api("user32", "IsClipboardFormatAvailable", "l", "l").call(format) == 0
          problems << "sin formato #{format}"
          return nil
        end
        handle = api("user32", "GetClipboardData", "l", "l").call(format)
        if handle == 0
          problems << "GetClipboardData(#{format}) devolvio 0"
          return nil
        end
        ptr = api("kernel32", "GlobalLock", "l", "l").call(handle)
        if ptr == 0
          problems << "GlobalLock(#{format}) devolvio 0"
          return nil
        end
        begin
          size = api("kernel32", "GlobalSize", "l", "l").call(handle)
          size = MAX_BYTES if size <= 0 || size > MAX_BYTES
          buf = "\0" * size
          api("kernel32", "RtlMoveMemory", "pll", "l").call(buf, ptr, size)
          return format == CF_UNICODETEXT ? utf16_to_ascii(buf) : cut_at_nul(buf)
        ensure
          api("kernel32", "GlobalUnlock", "l", "l").call(handle)
        end
      ensure
        api("user32", "CloseClipboard", "", "l").call
      end
    end

    def self.cut_at_nul(buf)
      buf = Crypto.binary(buf)
      nul = buf.index("\0")
      nul ? buf[0, nul] : buf
    end

    # UTF-16LE hasta el primer 0 -> ASCII. Lo que no es ASCII (espacio
    # duro, zero-width, tildes, emojis) pasa a ser un espacio: para buscar
    # el codigo es un separador.
    def self.utf16_to_ascii(buf)
      units = Crypto.binary(buf).unpack("v*")
      out = ""
      units.each do |unit|
        break if unit == 0
        out << (unit < 0x80 ? unit.chr : " ")
      end
      out
    end

    def self.write(text)
      @last_error = nil
      data = text.to_s
      source = input
      if source && source.respond_to?(:clipboard=)
        begin
          source.clipboard = data
          return true
        rescue Exception => error
          note("Input.clipboard= fallo: #{error.class}: #{error.message}")
        end
      end
      return false unless api_class
      data += "\0"
      handle = api("kernel32", "GlobalAlloc", "ll", "l").call(0x0002, data.size)
      return note("GlobalAlloc fallo") || false if handle == 0
      ptr = api("kernel32", "GlobalLock", "l", "l").call(handle)
      return note("GlobalLock fallo al escribir") || false if ptr == 0
      api("kernel32", "RtlMoveMemory", "lpl", "l").call(ptr, data, data.size)
      api("kernel32", "GlobalUnlock", "l", "l").call(handle)
      return note("OpenClipboard fallo al escribir") || false if api("user32", "OpenClipboard", "l", "l").call(0) == 0
      begin
        api("user32", "EmptyClipboard", "", "l").call
        ok = api("user32", "SetClipboardData", "ll", "l").call(CF_TEXT, handle) != 0
        note("SetClipboardData fallo") unless ok
        ok
      ensure
        api("user32", "CloseClipboard", "", "l").call
      end
    rescue Exception => error
      note("no se pudo escribir: #{error.class}: #{error.message}")
      false
    end
  end

  class Link
    PUNCH = 1
    DATA  = 2
    ACK   = 3
    BYE   = 4
    HEADER = 7            # "PZ" + tipo + seq(4)
    # Contenido cifrado de cada tipo:
    #   PUNCH [flags 1]                 DATA [ack 4][id 4][frame]
    #   ACK   [ack 4]                   BYE  [motivo 1]
    # ack = primer id que todavia no ha llegado (acuse acumulativo). Va
    # dentro de cada DATA; el ACK suelto solo sale si en ACK_DELAY no hay
    # ningun DATA en el que meterlo.
    WANT_REPLY = 1        # flag de PUNCH: contesta (punching/reconexion)
    RECONNECTING = 2      # flag de PUNCH: no te oigo, estoy reconectando
    ACK_DELAY = 0.15      # < RTO: el otro no retransmite por esperar al acuse
    BYE_CLOSED = 0        # motivo de BYE: el jugador cerro
    BYE_LOST = 1          # motivo de BYE: la reconexion se agoto
    # Reconexion (ver docs/enlace-directo.md):
    #   * SILENCE: sin ningun paquete autenticado en 3,5 s -> :reconnecting.
    #     En sesion llega algo al menos cada 2 s (latido), asi que 3,5 s son
    #     ~5 reenvios perdidos seguidos; y es menor que el TIMEOUT de la
    #     sesion (4,5 s), que mientras tanto queda en pausa.
    #   * Durante RECONNECT_WINDOW se manda un PUNCH cada PROBE_EVERY, con
    #     las mismas claves, a la ultima direccion y a las del codigo. Lo
    #     primero autenticado que llegue (de donde sea) recupera el enlace y
    #     se reenvia lo pendiente: los ids evitan perder o duplicar frames.
    #   * KEEPALIVE: si en 2,5 s no ha salido nada se manda un PUNCH sin
    #     respuesta, para que el otro no crea que hay corte (la sesion ya
    #     manda un latido cada 2 s; esto es por si no hay sesion encima).
    SILENCE = 3.5
    RECONNECT_WINDOW = 25.0
    PROBE_EVERY = 0.5
    KEEPALIVE = 2.5
    PEER_RECONNECT_HOLD = 1.5
    MAX_FRAME = 1100      # cabe en un datagrama sin fragmentar
    STUN_RETRY = 0.5
    STUN_GIVE_UP = 4.0
    # Esperando el codigo de vuelta no sale nada mas por el socket, y el NAT
    # olvida el puerto (el del codigo ya enviado) tras 30 s o mas en silencio.
    STUN_KEEPALIVE = 15.0
    PUNCH_EVERY = 0.25
    HOST_PUNCH_TIMEOUT = 30.0
    # El invitado empieza a probar en cuanto tiene su codigo, y el amigo puede
    # tardar en pegarlo: 10 minutos, a un intento por segundo tras el primero.
    GUEST_PUNCH_TIMEOUT = 600.0
    GUEST_PUNCH_FAST = 60.0
    GUEST_PUNCH_SLOW = 1.0
    RTO = 0.3
    ROAM_AFTER = 2.0
    MAX_TRIES = 40
    # Cierre con mensaje pendiente (ver finish): lo que dura abierto el enlace.
    FINISH_MIN = 0.5
    FINISH_MAX = 3.0

    attr_reader :state, :role, :code, :last_error, :peer_addr, :public_addr,
                :local_addr, :nat_info, :stats

    def initialize(role, opts = {})
      @role = role.to_sym
      @log = opts[:log]
      @clock = opts[:clock] || proc { Time.now.to_f }
      @servers = opts[:stun_servers] || Stun::SERVERS
      @socket = opts[:socket] || UdpSocket.open(0)
      @secret = Crypto.binary(opts[:secret] || Crypto.random_bytes(6))
      @local_addr = [opts[:local_ip] || UdpSocket.local_ip, @socket.local_port]
      @peer = opts[:peer_code]
      @state = :new
      @stats = { :sent => 0, :received => 0, :bad => 0, :early => 0, :replay => 0,
                 :retx => 0, :reconnects => 0 }
      @send_seq = 0
      @next_id = 0
      @recv_next = 0
      @unacked = {}
      @recv_buffer = {}
      @delivered = []
      @seen = {}
      @max_seq = -1
      @last_error = nil
    end

    def start
      now = @clock.call
      @started = now
      @state = :stun
      @stun_tids = {}
      @stun_results = {}
      @stun_targets = []
      @servers.each do |host, port|
        begin
          addr = P2P::Socket.sockaddr(host, port)
          @stun_targets << [addr[4, 4].unpack("C4").join("."), port, host]
          log("STUN #{host} -> #{@stun_targets.last[0]}")
        rescue Exception => error
          log("STUN #{host}: no se resuelve (#{error.message})")
        end
      end
      @last_stun = nil
      log("enlace #{@role}: UDP local #{@local_addr.join(':')}")
      self
    end

    def update
      return if closed? || @state == :new
      now = @clock.call
      receive_all(now)
      return if closed?
      case @state
      when :stun then stun_step(now)
      when :wait_code then stun_keepalive(now)
      when :punching then punch_step(now)
      when :connected
        if now - @last_rx > SILENCE
          begin_reconnect(now)
        else
          retransmit(now)
          flush_ack(now) unless closed?
          keepalive(now) unless closed?
        end
      when :reconnecting then reconnect_step(now)
      end
      close if @finish_at && finished?(now)
    end

    # Anfitrion: codigo de vuelta del invitado.
    def accept_peer_code(text)
      info = LinkCode.decode(text)
      if info.nil? || info[:kind] != LinkCode::GUEST
        @last_error = "codigo de vuelta no valido (revisa que este completo)"
        return false
      end
      if LinkCode.version_error(info)
        @last_error = LinkCode.version_error(info)
        return false
      end
      if info[:secret] == @secret
        @last_error = "ese es tu propio codigo; pega el de tu amigo"
        return false
      end
      @peer = info
      begin_punching(@clock.call)
      true
    end

    def waiting_code?
      @state == :wait_code
    end

    def connected?
      @state == :connected
    end

    # Verdadero mientras no hay camino de vuelta: este lado esta reconectando
    # o el otro avisa (PUNCH con RECONNECTING) de que no nos oye. Session no
    # corta por timeout mientras tanto.
    def reconnecting?
      return true if @state == :reconnecting
      return false unless @state == :connected && @peer_reconnecting_until
      @clock.call < @peer_reconnecting_until
    end

    # Segundos que lleva la reconexion (nil si no hay ninguna).
    def reconnect_seconds
      return nil unless reconnecting?
      since = @state == :reconnecting ? @reconnect_started : @peer_reconnect_since
      since ? @clock.call - since : 0.0
    end

    # --- interfaz de transporte para Session ---------------------------------

    def send_frame(frame)
      raise ClosedError, "enlace cerrado" if closed?
      frame = Crypto.binary(frame)
      raise Error, "frame demasiado grande para UDP" if frame.size > MAX_FRAME
      id = @next_id
      @next_id += 1
      @unacked[id] = [[id].pack("V") + frame, -1.0, 0]
      # Reconectando se guarda: sale en cuanto vuelva el camino.
      retransmit(@clock.call) if connected?
      true
    end

    def poll
      out = @delivered
      @delivered = []
      out
    end

    def closed?
      @state == :closed || @state == :failed
    end

    def close
      return if closed?
      if @state == :connected || @state == :reconnecting
        3.times { send_packet(BYE, [BYE_CLOSED].pack("C")) }
      end
      @state = :closed
      @socket.close
    end

    # Cierra cuando el otro haya leido lo ultimo que se le mando (el motivo de
    # un rechazo). Cerrando en el acto, el aviso de cierre llega a la vez, y
    # las versiones hasta 0.5.0-beta.8 miran el cierre antes que los mensajes:
    # ese jugador se quedaba sin saber que tenia que actualizar.
    def finish
      return close unless connected?
      @finish_at ||= @clock.call
    end

    def status_text
      case @state
      when :stun then "online: buscando tu IP publica (STUN)..."
      when :wait_code then "online: esperando el codigo de vuelta\ntu codigo: #{@code}"
      when :punching
        return "online: esperando a que tu amigo\npegue tu codigo... (#{(@clock.call - @punch_started).to_i}s)" if @role == :guest
        "online: conectando con tu amigo... (#{(@clock.call - @punch_started).to_i}s)"
      when :connected
        reconnecting? ? "online: reconectando... (el otro no te oye)" : "online: enlace cifrado establecido"
      when :reconnecting
        "online: reconectando... (#{reconnect_seconds.to_i}s de #{RECONNECT_WINDOW.to_i})"
      when :failed then "online: fallo - #{@last_error}"
      else "online: cerrado"
      end
    end

    private

    def log(message)
      return unless @log
      line = "P2P Link [#{@role}] #{message}"
      @log.respond_to?(:call) ? @log.call(line) : @log.puts(line)
    end

    def finished?(now)
      waited = now - @finish_at
      waited > FINISH_MAX || (waited > FINISH_MIN && @unacked.empty?)
    end

    def fail!(reason)
      return if closed?
      @last_error = reason
      @state = :failed
      log("fallo: #{reason}")
      @socket.close
    end

    # --- STUN ------------------------------------------------------------

    def stun_step(now)
      if @last_stun.nil? || now - @last_stun >= STUN_RETRY
        @last_stun = now
        @stun_targets.each do |ip, port, host|
          next if @stun_results[host]
          tid = Crypto.random_bytes(12)
          @stun_tids[tid] = host
          @socket.send_to(ip, port, Stun.request(tid))
        end
      end
      if @first_stun && (@stun_results.size >= 2 || now - @first_stun >= 1.0)
        finish_stun(now)
      elsif now - @started >= STUN_GIVE_UP || @stun_targets.empty?
        finish_stun(now)
      end
    end

    def handle_stun(data, now)
      parsed = Stun.parse(data)
      return unless parsed
      tid, ip, port = parsed
      host = @stun_tids[tid]
      return if host.nil?
      if @stun_results[host]
        public_addr_changed(host, ip, port) if @state == :wait_code
        return
      end
      @stun_results[host] = [ip, port]
      @first_stun ||= now
      log("STUN #{host}: puerto publico #{port}")
    end

    # Mantiene abierto el puerto publico mientras el amigo devuelve su codigo.
    def stun_keepalive(now)
      return if @last_stun && now - @last_stun < STUN_KEEPALIVE
      @last_stun = now
      ip, port, host = @stun_targets.find { |target| @stun_results[target[2]] }
      return if ip.nil?
      tid = Crypto.random_bytes(12)
      @stun_tids = { tid => host }
      @socket.send_to(ip, port, Stun.request(tid))
    end

    # El router ha cambiado el puerto (o la IP) durante la espera: el codigo
    # nuevo lleva el mismo secreto, asi que el que ya se envio sigue valiendo
    # para las claves; solo la direccion esta anticuada.
    def public_addr_changed(host, ip, port)
      return if @stun_results[host] == [ip, port]
      @stun_results[host] = [ip, port]
      @public_addr = [ip, port]
      build_code
      log("el router cambio la direccion publica (puerto #{port}); codigo actualizado")
    end

    def build_code
      kind = @role == :host ? LinkCode::HOST : LinkCode::GUEST
      @code = LinkCode.encode(kind, @public_addr[0], @public_addr[1],
                              @local_addr[0], @local_addr[1], @secret)
    end

    def finish_stun(now)
      results = @stun_results.values
      if results.empty?
        @public_addr = ["0.0.0.0", 0]
        @nat_info = "STUN sin respuesta: solo funcionara en la misma red local"
      else
        @public_addr = results[0]
        ports = results.map { |r| r[1] }.uniq
        if results.size < 2
          @nat_info = "NAT: solo un STUN respondio (tipo desconocido)"
        elsif ports.size == 1
          @nat_info = "NAT: mapeo independiente del destino (bueno para conectar)"
        else
          @nat_info = "NAT: mapeo dependiente del destino (conectar sera dificil)"
        end
      end
      log(@nat_info)
      build_code
      if @role == :host
        @state = :wait_code
        log("codigo de sala listo; esperando el codigo de vuelta")
      else
        begin_punching(now)
      end
    end

    # --- hole punching -------------------------------------------------------

    def begin_punching(now)
      host_secret = @role == :host ? @secret : @peer[:secret]
      guest_secret = @role == :host ? @peer[:secret] : @secret
      h2g, g2h = Crypto.derive_keys(host_secret, guest_secret)
      @send_key = @role == :host ? h2g : g2h
      @recv_key = @role == :host ? g2h : h2g
      @candidates = []
      [@peer[:local], @peer[:public]].each do |ip, port|
        next if ip == "0.0.0.0" || port.to_i == 0
        @candidates << [ip, port] unless @candidates.include?([ip, port])
      end
      if @candidates.empty?
        fail!("el codigo de tu amigo no trae ninguna direccion")
        return
      end
      @state = :punching
      @punch_started = now
      @last_punch = nil
      log("probando #{@candidates.map { |c| c.join(':') }.join(' y ')}")
      punch_step(now)
    end

    def punch_step(now)
      limit = @role == :host ? HOST_PUNCH_TIMEOUT : GUEST_PUNCH_TIMEOUT
      if now - @punch_started > limit
        if @role == :host
          fail!("no se pudo conectar en #{limit.to_i}s (NAT o firewall). " +
                "Prueba otra red o Tailscale")
        else
          fail!("tu amigo no conecto en #{(limit / 60).to_i} min. Si no llego a " +
                "pegar tu codigo, empezad otra vez; si lo pego, prueba otra red o Tailscale")
        end
        return
      end
      slow = @role == :guest && now - @punch_started > GUEST_PUNCH_FAST
      return if @last_punch && now - @last_punch < (slow ? GUEST_PUNCH_SLOW : PUNCH_EVERY)
      @last_punch = now
      @candidates.each { |ip, port| send_packet(PUNCH, [WANT_REPLY].pack("C"), [ip, port]) }
    end

    # --- paquetes ------------------------------------------------------------

    def nonce(seq)
      [seq].pack("V") + ("\0" * 8)
    end

    def send_packet(type, payload, addr = nil)
      addr ||= @peer_addr
      return false if addr.nil? || @send_key.nil?
      seq = @send_seq
      @send_seq += 1
      header = "PZ" + [type, seq].pack("CV")
      packet = Crypto.binary(header) + Crypto.seal(@send_key, nonce(seq), payload, header)
      @stats[:sent] += 1
      @ack_due = nil if type == DATA || type == ACK
      @last_tx = @clock.call
      @socket.send_to(addr[0], addr[1], packet)
    end

    def receive_all(now)
      64.times do
        got = @socket.recv_from
        break if got.nil?
        data, ip, port = got
        if Stun.stun?(data)
          handle_stun(data, now)
          next
        end
        handle_packet(data, ip, port, now)
        break if closed?
      end
    end

    def handle_packet(data, ip, port, now)
      return if data.size < HEADER + Crypto::TAG_SIZE || data[0, 2] != "PZ"
      if @recv_key.nil?
        @stats[:early] += 1
        return
      end
      header = data[0, HEADER]
      type, seq = header[2, 5].unpack("CV")
      plain = Crypto.open(@recv_key, nonce(seq), data[HEADER, data.size - HEADER], header)
      if plain.nil?
        @stats[:bad] += 1
        return
      end
      if @seen[seq] || seq <= @max_seq - 512
        @stats[:replay] += 1
        return
      end
      @seen[seq] = true
      @max_seq = seq if seq > @max_seq
      @seen.delete_if { |k, v| k < @max_seq - 512 } if @seen.size > 1024
      @stats[:received] += 1
      # Ruta estable: durante el punching pueden llegar paquetes por la IP
      # local y por la publica. Solo se cambia de ruta si la actual lleva
      # ROAM_AFTER segundos sin traer nada (p. ej. el otro cambio de red).
      if @peer_addr.nil?
        log("paquete autenticado de #{ip}:#{port}")
        @peer_addr = [ip, port]
      elsif @peer_addr != [ip, port] && now - @peer_rx > ROAM_AFTER
        log("el otro jugador cambio a #{ip}:#{port}")
        @peer_addr = [ip, port]
      end
      @peer_rx = now if @peer_addr == [ip, port]
      @last_rx = now
      flags = (type == PUNCH && plain.size > 0) ? plain[0, 1].unpack("C")[0] : 0
      if @state == :reconnecting
        end_reconnect(now)
      elsif @peer_reconnecting_until && (flags & RECONNECTING) == 0
        # El otro ya nos oye otra vez: lo pendiente sale ya.
        @peer_reconnecting_until = nil
        log("el otro jugador vuelve a oirnos")
        reset_retransmit(now)
      end
      if @state == :punching
        @state = :connected
        log("conectado en #{((now - @punch_started) * 1000).to_i} ms; enlace cifrado")
        @last_rx = now
        # Aviso sin pedir respuesta: si se pierde, el otro sigue pidiendo.
        send_packet(PUNCH, "\0")
        retransmit(now)
      end
      case type
      when PUNCH
        # Solo se contesta si lo pide (antes dos PUNCH podian contestarse
        # entre si para siempre con mas de 125 ms de latencia).
        if (flags & RECONNECTING) != 0 && @state == :connected
          if @peer_reconnecting_until.nil? || now >= @peer_reconnecting_until
            log("el otro jugador no nos oye; esperando a que reconecte")
            @peer_reconnect_since = now
          end
          @peer_reconnecting_until = now + PEER_RECONNECT_HOLD
        end
        if (flags & WANT_REPLY) != 0 &&
           (@last_punch_reply.nil? || now - @last_punch_reply >= PUNCH_EVERY)
          @last_punch_reply = now
          send_packet(PUNCH, "\0", [ip, port])
        end
      when DATA then on_data(plain, now)
      when ACK then on_ack(plain)
      when BYE
        reason = plain.size > 0 ? plain[0, 1].unpack("C")[0] : BYE_CLOSED
        @last_error = reason == BYE_LOST ?
          "el otro jugador perdio la conexion y no pudo recuperarla" :
          "el otro jugador cerro el enlace"
        log(@last_error)
        @state = :closed
        @socket.close
      end
    end

    # --- entrega fiable y ordenada ---------------------------------------------

    def on_data(plain, now)
      return if plain.size < 8
      on_ack(plain)
      id = plain[4, 4].unpack("V")[0]
      expected = (id == @recv_next)
      if id >= @recv_next && id < @recv_next + 256
        @recv_buffer[id] ||= plain[8, plain.size - 8]
        while @recv_buffer.has_key?(@recv_next)
          @delivered << @recv_buffer.delete(@recv_next)
          @recv_next += 1
        end
      end
      if expected
        # Lo normal: el acuse viaja en el siguiente DATA (p. ej. el PONG que
        # contesta a este PING) o, si no sale ninguno, en ACK_DELAY.
        @ack_due ||= now + ACK_DELAY
      else
        # Repetido o desordenado: el otro esta retransmitiendo o hay un
        # hueco. Acuse inmediato para que deje de reenviar.
        send_ack
      end
    end

    def send_ack
      send_packet(ACK, [@recv_next].pack("V"))
    end

    def on_ack(plain)
      return if plain.size < 4
      upto = plain[0, 4].unpack("V")[0]
      @unacked.keys.each { |id| @unacked.delete(id) if id < upto }
    end

    def flush_ack(now)
      send_ack if @ack_due && now >= @ack_due
    end

    def keepalive(now)
      send_packet(PUNCH, "\0") if @last_tx.nil? || now - @last_tx >= KEEPALIVE
    end

    # Pendientes como nuevos: salen ya y con los intentos a cero.
    def reset_retransmit(now)
      @unacked.each_value do |entry|
        entry[1] = -1.0
        entry[2] = 0
      end
      retransmit(now)
    end

    # --- reconexion ------------------------------------------------------------

    def begin_reconnect(now)
      @state = :reconnecting
      @reconnect_started = now
      @last_probe = nil
      @peer_reconnecting_until = nil
      @stats[:reconnects] += 1
      log("sin paquetes del otro jugador en #{SILENCE}s: reconectando " +
          "(hasta #{RECONNECT_WINDOW.to_i}s; ultima direccion #{@peer_addr.join(':')})")
      reconnect_step(now)
    end

    def reconnect_step(now)
      if now - @reconnect_started > RECONNECT_WINDOW
        # Por si el corte es de un solo sentido y el otro aun nos oye.
        3.times { send_packet(BYE, [BYE_LOST].pack("C")) }
        fail!("se perdio la conexion y no volvio en #{RECONNECT_WINDOW.to_i}s. " +
              "Si alguno cambio de red, haced codigos nuevos")
        return
      end
      return if @last_probe && now - @last_probe < PROBE_EVERY
      @last_probe = now
      flags = [WANT_REPLY | RECONNECTING].pack("C")
      reconnect_targets.each { |addr| send_packet(PUNCH, flags, addr) }
    end

    # Ultima direccion buena y las del codigo del otro (IP local y publica).
    def reconnect_targets
      targets = []
      targets << @peer_addr if @peer_addr
      (@candidates || []).each { |addr| targets << addr unless targets.include?(addr) }
      targets
    end

    def end_reconnect(now)
      @state = :connected
      log("conexion recuperada tras #{sprintf('%.1f', now - @reconnect_started)}s " +
          "(#{@peer_addr.join(':')})")
      reset_retransmit(now)
    end

    def retransmit(now)
      return if @unacked.empty?
      # Si el otro no nos oye, reenviar solo gastaria intentos (MAX_TRIES).
      return if @peer_reconnecting_until && now < @peer_reconnecting_until
      @unacked.keys.sort.each do |id|
        entry = @unacked[id]
        next if entry[1] >= 0 && now - entry[1] < RTO
        if entry[2] >= MAX_TRIES
          fail!("el otro jugador no confirma los datos")
          return
        end
        @stats[:retx] += 1 if entry[2] > 0
        entry[1] = now
        entry[2] += 1
        send_packet(DATA, [@recv_next].pack("V") + entry[0])
      end
    end
  end
end
