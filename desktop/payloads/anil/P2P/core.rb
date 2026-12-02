# PokePeer Online - nucleo de red P2P para mkxp-z / Ruby 1.8.7
# Probado dentro de Pokemon Z v2.18 (mkxp-z 1.3.0).
#
# No usa la libreria socket de Ruby (no existe en este runtime).
# Usa Win32API + ws2_32 directamente y sockets no bloqueantes.

module P2P
  module Win32
    DLL = "ws2_32"

    # MiniFFI (el Win32API de mkxp-z 1.3.0) devuelve los enteros SIN signo:
    # binding/miniffi-binding.cpp hace ULONG2NUM(ret). El -1 de Winsock
    # (SOCKET_ERROR / INVALID_SOCKET) llega como 4294967295 y todas las
    # comprobaciones "< 0" fallaban en el juego real. En el Ruby de 32 bits
    # ademas es un Bignum: buf[0, n] lanzaba RangeError en cada frame.
    def self.signed(value)
      return value unless value.is_a?(Integer)
      if value >= 0x8000000000000000
        value - 0x10000000000000000
      elsif value >= 0x80000000 && value <= 0xFFFFFFFF
        value - 0x100000000
      else
        value
      end
    end

    # Win32API con el resultado convertido a entero con signo.
    class Api
      def initialize(dll, name, proto, ret)
        @api = Win32API.new(dll, name, proto, ret)
      end

      def call(*args)
        Win32.signed(@api.call(*args))
      end
    end

    SOCKET       = Api.new(DLL, "socket", "lll", "l")
    BIND         = Api.new(DLL, "bind", "ppl", "l")
    LISTEN       = Api.new(DLL, "listen", "ll", "l")
    ACCEPT       = Api.new(DLL, "accept", "ppp", "l")
    CONNECT      = Api.new(DLL, "connect", "ppl", "l")
    SEND         = Api.new(DLL, "send", "ppll", "l")
    RECV         = Api.new(DLL, "recv", "ppll", "l")
    SELECT       = Api.new(DLL, "select", "lpppp", "l")
    CLOSESOCKET  = Api.new(DLL, "closesocket", "l", "l")
    IOCTLSOCKET  = Api.new(DLL, "ioctlsocket", "llp", "l")
    GETSOCKNAME  = Api.new(DLL, "getsockname", "ppp", "l")
    GETSOCKOPT   = Api.new(DLL, "getsockopt", "lllpp", "l")
    SETSOCKOPT   = Api.new(DLL, "setsockopt", "pllpl", "l")
    LASTERROR    = Api.new(DLL, "WSAGetLastError", "", "l")

    AF_INET      = 2
    SOCK_STREAM  = 1
    IPPROTO_TCP  = 6
    SOL_SOCKET   = 0xFFFF
    SO_ERROR     = 0x1007
    SO_REUSEADDR = 4
    FIONBIO      = 0x8004667E

    WSAEWOULDBLOCK  = 10035
    WSAEINPROGRESS  = 10036
    WSAEALREADY     = 10037
    WSAECONNRESET   = 10054
    WSAECONNABORTED = 10053

    def self.last_error
      LASTERROR.call
    end

    def self.would_block?(err)
      err == WSAEWOULDBLOCK || err == WSAEINPROGRESS || err == WSAEALREADY
    end
  end

  class Error < StandardError; end
  class ClosedError < Error; end
  class ConnectionError < Error; end

  module Protocol
    MAX_FRAME = 1024 * 1024

    # Fuerza bytes en Ruby >= 1.9; en Ruby 1.8.7 es un simple dup.
    def self.binary(str)
      s = str.to_s.dup
      s.force_encoding("ASCII-8BIT") if s.respond_to?(:force_encoding)
      s
    end

    # En Ruby 1.8.7 size ya cuenta bytes; en 1.9+ hay que pedir bytesize.
    def self.bytesize(str)
      return str.bytesize if str.respond_to?(:bytesize)
      str.size
    end

    # [4 bytes: longitud del payload + 1][1 byte: tipo][payload]
    def self.encode(type, payload = "")
      payload = binary(payload)
      [bytesize(payload) + 1].pack("N") + [type & 0xFF].pack("C") + payload
    end

    # Divide el buffer en frames completos sin descodificar el payload.
    def self.split_frames(buffer)
      buffer = binary(buffer)
      frames = []
      loop do
        break if buffer.size < 4
        length = buffer[0, 4].unpack("N")[0]
        raise Error, "frame invalido" if length < 1 || length > MAX_FRAME
        break if buffer.size < 4 + length
        frames << buffer[0, 4 + length]
        buffer = buffer[(4 + length)..-1] || ""
      end
      return [frames, buffer]
    end

    # Devuelve [mensajes, buffer_restante]. Cada mensaje es [tipo, payload].
    def self.parse(buffer)
      frames, rest = split_frames(buffer)
      messages = []
      frames.each do |frame|
        length = frame[0, 4].unpack("N")[0]
        # buffer[4] devuelve un caracter, no un numero: usar unpack("C").
        type = frame[4, 1].unpack("C")[0]
        payload = frame[5, length - 1] || ""
        messages << [type, payload]
      end
      return [messages, rest]
    end
  end

  class Socket
    attr_reader :fd

    def self.tcp
      fd = Win32::SOCKET.call(Win32::AF_INET, Win32::SOCK_STREAM, Win32::IPPROTO_TCP)
      raise ConnectionError, "socket() fallo: #{Win32.last_error}" if fd < 0
      return new(fd)
    end

    def self.sockaddr(host, port)
      if host == "0.0.0.0" || host == "" || host.nil?
        ip = [0, 0, 0, 0]
      elsif host =~ /^\d+\.\d+\.\d+\.\d+$/
        ip = host.split(".").map { |x| x.to_i }
      elsif defined?(::Socket) && ::Socket.respond_to?(:gethostbyname)
        ip = ::Socket.gethostbyname(host)[3].unpack("C4")
      else
        raise ConnectionError, "no se puede resolver: #{host}"
      end
      return [2, port].pack("Sn") + ip.pack("C4") + ("\0" * 8)
    end

    def initialize(fd)
      @fd = fd
      @closed = false
      set_nonblock
    end

    def set_nonblock
      mode = [1].pack("l")
      r = Win32::IOCTLSOCKET.call(@fd, Win32::FIONBIO, mode)
      raise ConnectionError, "ioctlsocket fallo: #{Win32.last_error}" if r != 0
      return true
    end

    def set_reuseaddr
      value = [1].pack("l")
      r = Win32::SETSOCKOPT.call(@fd, Win32::SOL_SOCKET, Win32::SO_REUSEADDR, value, value.size)
      raise ConnectionError, "setsockopt(SO_REUSEADDR) fallo: #{Win32.last_error}" if r != 0
      return true
    end

    def bind(host, port)
      addr = Socket.sockaddr(host, port)
      r = Win32::BIND.call(@fd, addr, addr.size)
      raise ConnectionError, "bind fallo: #{Win32.last_error}" if r != 0
      return true
    end

    def listen(backlog = 8)
      r = Win32::LISTEN.call(@fd, backlog)
      raise ConnectionError, "listen fallo: #{Win32.last_error}" if r != 0
      return true
    end

    def accept
      newfd = Win32::ACCEPT.call(@fd, 0, 0)
      if newfd < 0
        err = Win32.last_error
        return nil if Win32.would_block?(err)
        raise ConnectionError, "accept fallo: #{err}"
      end
      return Socket.new(newfd)
    end

    # Espera el resultado de un connect no bloqueante con timeout acotado.
    # Winsock avisa del exito en writefds y del FALLO en exceptfds (doc. de
    # select); sin exceptfds un "connection refused" agotaba el timeout.
    # Tras select, check_connect_error lee SO_ERROR y distingue los casos.
    # No usa sleep: el juego puede seguir bombeando mientras tanto.
    def wait_writable(timeout)
      return -1 if @closed
      secs = timeout.to_i
      usecs = ((timeout - secs) * 1000000).to_i
      return Win32::SELECT.call(0, 0, [1, @fd].pack("ll"), [1, @fd].pack("ll"),
        [secs, usecs].pack("ll"))
    end

    # pump es un callback opcional (proc) que se llama en cada espera.
    def connect(host, port, timeout = 5.0, pump = nil)
      addr = Socket.sockaddr(host, port)
      r = Win32::CONNECT.call(@fd, addr, addr.size)
      if r != 0
        err = Win32.last_error
        raise ConnectionError, "connect fallo: #{err}" unless Win32.would_block?(err)
        deadline = Time.now.to_f + timeout.to_f
        loop do
          ready = wait_writable(0.05)
          return check_connect_error if ready > 0
          raise ConnectionError, "select fallo: #{Win32.last_error}" if ready < 0
          raise ConnectionError, "timeout conectando a #{host}:#{port}" if Time.now.to_f >= deadline
          pump.call if pump && pump.respond_to?(:call)
        end
      end
      return true
    end

    def check_connect_error
      buf = [0].pack("l")
      len = [4].pack("l")
      r = Win32::GETSOCKOPT.call(@fd, Win32::SOL_SOCKET, Win32::SO_ERROR, buf, len)
      raise ConnectionError, "getsockopt fallo: #{Win32.last_error}" if r != 0
      err = buf.unpack("l")[0]
      raise ConnectionError, "connect fallo: #{err}" if err != 0
      return true
    end

    def send_nonblock(data)
      n = Win32::SEND.call(@fd, data, data.size, 0)
      if n < 0
        err = Win32.last_error
        return :wouldblock if Win32.would_block?(err)
        return :error
      end
      return n
    end

    def recv_nonblock(max = 65536)
      buf = "\0" * max
      n = Win32::RECV.call(@fd, buf, max, 0)
      if n == 0
        return :closed
      elsif n < 0
        err = Win32.last_error
        return :wouldblock if Win32.would_block?(err)
        return :error
      end
      return buf[0, n]
    end

    def readable?
      return false if @closed
      return Win32::SELECT.call(0, [1, @fd].pack("ll"), 0, 0, [0, 0].pack("ll")) > 0
    end

    def writable?
      return false if @closed
      return Win32::SELECT.call(0, 0, [1, @fd].pack("ll"), 0, [0, 0].pack("ll")) > 0
    end

    def local_port
      buf = "\0" * 16
      len = [16].pack("l")
      r = Win32::GETSOCKNAME.call(@fd, buf, len)
      return 0 if r != 0
      return buf[2, 2].unpack("n")[0]
    end

    def close
      return if @closed
      Win32::CLOSESOCKET.call(@fd)
      @closed = true
      return true
    end

    def closed?
      return @closed
    end
  end

  class Connection
    attr_reader :socket
    attr_accessor :peer

    def self.connect(host, port, timeout = 5.0, peer = nil, pump = nil)
      sock = Socket.tcp
      begin
        sock.connect(host, port, timeout, pump)
      rescue Exception
        sock.close
        raise
      end
      conn = new(sock)
      conn.peer = peer
      return conn
    end

    # Un frame valido ocupa como mucho 4 + MAX_FRAME bytes y split_frames ya
    # rechaza longitudes mayores; lo que queda tras partir nunca puede ser mas.
    MAX_INPUT_BUFFER = Protocol::MAX_FRAME + 4

    def initialize(socket, peer = nil)
      @socket = socket
      @peer = peer
      @inbuf = ""
      @outbuf = ""
      @frames = []
      @closed = false
    end

    def closed?
      return @closed
    end

    # Envia un frame ya codificado (lo usa el adaptador de transporte).
    def send_frame(frame)
      raise ClosedError, "conexion cerrada" if @closed
      @outbuf << Protocol.binary(frame)
      flush
      return true
    end

    def send_message(type, payload = "")
      return send_frame(Protocol.encode(type, payload))
    end

    def flush
      while @outbuf.size > 0
        r = @socket.send_nonblock(@outbuf)
        if r == :wouldblock
          return false
        elsif r == :error || r == :closed
          @closed = true
          raise ClosedError, "error enviando"
        end
        @outbuf = @outbuf[r..-1] || ""
      end
      return true
    end

    # Lee del socket y acumula frames completos. Un frame mas grande que
    # MAX_FRAME o un buffer desbordado cierra la conexion.
    def pump_incoming
      return if @closed
      if @socket.readable?
        data = @socket.recv_nonblock(65536)
        if data == :closed || data == :error
          @closed = true
          return
        elsif data != :wouldblock
          @inbuf << Protocol.binary(data)
          begin
            frames, @inbuf = Protocol.split_frames(@inbuf)
          rescue Error
            @inbuf = ""
            @closed = true
            return
          end
          @frames.concat(frames)
          if @inbuf.size > MAX_INPUT_BUFFER
            @inbuf = ""
            @closed = true
            return
          end
        end
      end
    end

    # Devuelve los frames completos recibidos (raw).
    def poll_frames
      return [] if @closed
      begin
        flush if @outbuf.size > 0
      rescue ClosedError
      end
      return [] if @closed
      pump_incoming
      frames = @frames
      @frames = []
      return frames
    end

    # Devuelve la lista de mensajes nuevos: [[tipo, payload], ...]
    def poll
      return [] if @closed
      begin
        flush if @outbuf.size > 0
      rescue ClosedError
      end
      return [] if @closed
      pump_incoming
      messages = []
      frames = @frames
      @frames = []
      frames.each do |frame|
        begin
          parsed, = Protocol.parse(frame)
          messages.concat(parsed)
        rescue Error
          @closed = true
        end
      end
      return messages
    end

    # Cierra siempre el socket: @closed puede estar ya a true porque el peer
    # cerro o hubo error, y aun asi hay que llamar a closesocket.
    def close
      @socket.close
      @closed = true
      return true
    end
  end

  class Server
    attr_reader :socket

    def initialize(port, host = "0.0.0.0")
      @socket = Socket.tcp
      @socket.set_reuseaddr
      @socket.bind(host, port)
      @socket.listen(8)
    end

    def port
      return @socket.local_port
    end

    def poll
      return nil unless @socket.readable?
      sock = @socket.accept
      return nil if sock.nil?
      return Connection.new(sock)
    end

    def close
      @socket.close
    end
  end
end
