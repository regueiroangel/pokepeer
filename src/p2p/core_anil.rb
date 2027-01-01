# PokePeer Online - sockets de Ruby para Pokemon Anil (Ruby 3.x, 64 bits).
# Ruby 1.8.7 compatible (si no hay ::Socket, no se activa).
#
# En Pokemon Z (32 bits) los sockets de core.rb/link.rb van por Win32API +
# ws2_32. En Anil (mkxp-z 2.4.2 x64) los handles de socket son de 64 bits y
# la llamada connect de MiniFFI falla con error 0. Ruby 3.3 trae socket.so:
# estas clases mantienen la misma interfaz que usa Connection/UdpSocket/Link.
begin
  require "socket"
rescue Exception
end

if defined?(::Socket) && ::Socket.respond_to?(:sockaddr_in) &&
   RUBY_VERSION.to_s >= "1.9" && ENV["P2P_DISABLE_RUBY_SOCKETS"].to_s != "1"
  P2P.const_set(:RUBY_SOCKETS, true) unless P2P.const_defined?(:RUBY_SOCKETS)
  module P2P
    class Socket
      def self.tcp
        return new(::Socket.new(::Socket::AF_INET, ::Socket::SOCK_STREAM, 0))
      end

      def self.sockaddr(host, port)
        host = "0.0.0.0" if host.nil? || host.to_s.empty?
        return ::Socket.sockaddr_in(port.to_i, host.to_s)
      end

      def initialize(io)
        @io = io
        @closed = false
      end

      def fd
        @io.fileno
      rescue Exception
        -1
      end

      def set_nonblock
        true
      end

      def set_reuseaddr
        @io.setsockopt(::Socket::SOL_SOCKET, ::Socket::SO_REUSEADDR, true)
        true
      rescue Exception
        true
      end

      def bind(host, port)
        @io.bind(Socket.sockaddr(host, port))
        true
      end

      def listen(backlog = 8)
        @io.listen(backlog)
        true
      end

      def accept
        if @io.respond_to?(:accept_nonblock)
          pair = @io.accept_nonblock
        elsif @io.respond_to?(:__accept_nonblock, true)
          pair = @io.__send__(:__accept_nonblock, false)
        else
          return nil unless IO.select([@io], nil, nil, 0)
          pair = @io.accept
        end
        return nil if pair.nil? || pair == :wait_readable || pair == :wait_writable
        return nil unless pair.is_a?(Array)
        sock = pair[0]
        return Socket.new(sock)
      rescue IO::WaitReadable, Errno::EINTR, Errno::EWOULDBLOCK, Errno::EAGAIN
        nil
      end

      def wait_writable(timeout)
        return IO.select(nil, [@io], nil, timeout) ? 1 : 0
      rescue Exception
        -1
      end

      def connect(host, port, timeout = 5.0, pump = nil)
        begin
          addr = Socket.sockaddr(host, port)
          if @io.respond_to?(:connect_nonblock)
            @io.connect_nonblock(addr)
            return true
          elsif @io.respond_to?(:__connect_nonblock, true)
            state = @io.__send__(:__connect_nonblock, addr, false)
            return true unless state == :wait_writable
          else
            @io.connect(addr)
            return true
          end
        rescue IO::WaitWritable, Errno::EINPROGRESS, Errno::EWOULDBLOCK, Errno::EAGAIN
        rescue Errno::ECONNREFUSED, Errno::ETIMEDOUT, Errno::EHOSTUNREACH, Errno::ENETUNREACH => error
          raise ConnectionError, "connect fallo: #{error.message}"
        end
        deadline = Time.now.to_f + timeout.to_f
        loop do
          ready = IO.select(nil, [@io], nil, 0.05)
          return check_connect_error if ready
          raise ConnectionError, "timeout conectando a #{host}:#{port}" if
            Time.now.to_f >= deadline
          pump.call if pump && pump.respond_to?(:call)
        end
      end

      def check_connect_error
        err = @io.getsockopt(::Socket::SOL_SOCKET, ::Socket::SO_ERROR).int
        raise ConnectionError, "connect fallo: #{err}" if err != 0
        true
      end

      def send_nonblock(data)
        result = @io.write_nonblock(data, :exception => false)
        return :wouldblock if result == :wait_writable
        result
      rescue IO::WaitWritable, Errno::EWOULDBLOCK, Errno::EINTR
        :wouldblock
      rescue Errno::EPIPE, Errno::ECONNRESET, Errno::ENOTCONN
        :error
      end

      def recv_nonblock(max = 65536)
        data = @io.read_nonblock(max, :exception => false)
        return :wouldblock if data == :wait_readable
        return :closed if data.nil? || data == ""
        data
      rescue IO::WaitReadable, Errno::EWOULDBLOCK, Errno::EINTR
        :wouldblock
      rescue Errno::ECONNRESET, Errno::ENOTCONN
        :closed
      end

      def readable?
        !!IO.select([@io], nil, nil, 0)
      rescue Exception
        false
      end

      def local_port
        @io.local_address.ip_port
      rescue Exception
        0
      end

      def close
        return if @closed
        @closed = true
        @io.close rescue nil
      end

      def closed?
        @closed || (@io.closed? rescue true)
      end
    end

    # UDP del enlace por codigos (STUN + hole punching).
    class UdpSocket
      def self.open(port = 0)
        sock = new(::Socket.new(::Socket::AF_INET, ::Socket::SOCK_DGRAM, 0))
        sock.bind(port)
        sock
      end

      def self.local_ip
        sock = ::Socket.new(::Socket::AF_INET, ::Socket::SOCK_DGRAM, 0)
        begin
          sock.connect(::Socket.sockaddr_in(53, "8.8.8.8"))
          return sock.local_address.ip_address
        rescue Exception
          return "0.0.0.0"
        ensure
          sock.close rescue nil
        end
      end

      def initialize(io)
        @io = io
        @closed = false
      end

      def fd
        @io.fileno
      rescue Exception
        -1
      end

      def bind(port)
        @io.bind(::Socket.sockaddr_in(port.to_i, "0.0.0.0"))
        true
      end

      def local_port
        @io.local_address.ip_port
      rescue Exception
        0
      end

      def send_to(ip, port, data)
        return false if @closed
        @io.send(data, 0, ::Socket.sockaddr_in(port.to_i, ip.to_s))
        true
      rescue Exception
        false
      end

      def recv_from
        return nil if @closed
        if @io.respond_to?(:recvfrom_nonblock)
          pair = @io.recvfrom_nonblock(2048, :exception => false)
          return nil if pair == :wait_readable || pair.nil?
        else
          # El socket.so de mkxp-z no trae recvfrom_nonblock; tras select
          # el recvfrom no bloquea.
          return nil unless IO.select([@io], nil, nil, 0)
          pair = @io.recvfrom(2048)
          return nil if pair.nil?
        end
        data, addr = pair
        ip = addr.respond_to?(:ip_address) ? addr.ip_address : addr[3]
        port = addr.respond_to?(:ip_port) ? addr.ip_port : addr[1]
        return [data, ip, port]
      rescue IO::WaitReadable, Errno::EWOULDBLOCK, Errno::EINTR, Errno::EAGAIN
        nil
      rescue Errno::ECONNRESET, Errno::ENOTCONN
        nil
      end

      def close
        return if @closed
        @closed = true
        @io.close rescue nil
      end

      def closed?
        @closed || (@io.closed? rescue true)
      end
    end
  end
end

if defined?(P2P::Loader)
  P2P::Loader.boot_log(P2P.const_defined?(:RUBY_SOCKETS) ? "sockets Ruby activos" : "sockets Ruby no disponibles")
end