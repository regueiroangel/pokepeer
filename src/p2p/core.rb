# PokePeer Online - nucleo de red P2P para mkxp-z / Ruby 1.8.7
# Probado dentro de Pokemon Z v2.19 (mkxp-z 1.3.0).
#
# No usa la libreria socket de Ruby (no existe en este runtime).
# Usa Win32API + ws2_32 directamente y sockets no bloqueantes.

module P2P
  module Win32
    DLL = "ws2_32"

    SOCKET       = Win32API.new(DLL, "socket", "lll", "l")
    BIND         = Win32API.new(DLL, "bind", "ppl", "l")
    LISTEN       = Win32API.new(DLL, "listen", "ll", "l")
    ACCEPT       = Win32API.new(DLL, "accept", "ppp", "l")
    CONNECT      = Win32API.new(DLL, "connect", "ppl", "l")
    SEND         = Win32API.new(DLL, "send", "ppll", "l")
    RECV         = Win32API.new(DLL, "recv", "ppll", "l")
    SELECT       = Win32API.new(DLL, "select", "lpppp", "l")
    CLOSESOCKET  = Win32API.new(DLL, "closesocket", "l", "l")
    IOCTLSOCKET  = Win32API.new(DLL, "ioctlsocket", "llp", "l")
    GETSOCKNAME  = Win32API.new(DLL, "getsockname", "ppp", "l")
    GETSOCKOPT   = Win32API.new(DLL, "getsockopt", "lllpp", "l")
    LASTERROR    = Win32API.new(DLL, "WSAGetLastError", "", "l")

    AF_INET      = 2
    SOCK_STREAM  = 1
    IPPROTO_TCP  = 6
    SOL_SOCKET   = 0xFFFF
    SO_ERROR     = 0x1007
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

    # [4 bytes: longitud del payload + 1][1 byte: tipo][payload]
    def self.encode(type, payload = "")
      payload = payload.to_s
      [payload.size + 1].pack("N") + [type & 0xFF].pack("C") + payload
    end

    # Devuelve [mensajes, buffer_restante]. Cada mensaje es [tipo, payload].
    def self.parse(buffer)
      messages = []
      loop do
        break if buffer.size < 4
        length = buffer[0, 4].unpack("N")[0]
        raise Error, "frame invalido" if length < 1 || length > MAX_FRAME
        break if buffer.size < 4 + length
        type = buffer[4]
        payload = buffer[5, length - 1] || ""
        messages << [type, payload]
        buffer = buffer[(4 + length)..-1] || ""
      end
      return [messages, buffer]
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

    def connect(host, port, timeout = 5.0)
      addr = Socket.sockaddr(host, port)
      r = Win32::CONNECT.call(@fd, addr, addr.size)
      if r != 0
        err = Win32.last_error
        raise ConnectionError, "connect fallo: #{err}" unless Win32.would_block?(err)
        deadline = Time.now + timeout
        loop do
          return check_connect_error if writable?
          raise ConnectionError, "timeout conectando a #{host}:#{port}" if Time.now > deadline
          sleep 0.01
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

    def self.connect(host, port, timeout = 5.0, peer = nil)
      sock = Socket.tcp
      begin
        sock.connect(host, port, timeout)
      rescue Exception
        sock.close
        raise
      end
      conn = new(sock)
      conn.peer = peer
      return conn
    end

    def initialize(socket, peer = nil)
      @socket = socket
      @peer = peer
      @inbuf = ""
      @outbuf = ""
      @messages = []
      @closed = false
    end

    def closed?
      return @closed
    end

    def send_message(type, payload = "")
      raise ClosedError, "conexion cerrada" if @closed
      @outbuf << Protocol.encode(type, payload)
      flush
      return true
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

    # Devuelve la lista de mensajes nuevos: [[tipo, payload], ...]
    def poll
      return [] if @closed
      if @socket.readable?
        data = @socket.recv_nonblock(65536)
        if data == :closed
          @closed = true
        elsif data == :error
          @closed = true
        elsif data != :wouldblock
          @inbuf << data
          parsed, @inbuf = Protocol.parse(@inbuf)
          @messages.concat(parsed)
        end
      end
      msgs = @messages
      @messages = []
      return msgs
    end

    def close
      return if @closed
      @socket.close
      @closed = true
      return true
    end
  end

  class Server
    attr_reader :socket

    def initialize(port, host = "0.0.0.0")
      @socket = Socket.tcp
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
