# Win32API de mentira que traduce las llamadas de ws2_32 a sockets reales de
# Ruby, para ejecutar src/p2p/link.rb tal cual en Linux/macOS. Lo usan
# link_real_check.rb y nat_lab.rb.
require "socket"

class Win32API
  @@socks = {}
  @@next = 1000
  @@last_error = 0

  def initialize(dll, name, proto, ret)
    @name = name
  end

  def self.unpack_addr(addr)
    [addr[4, 4].unpack("C4").join("."), addr[2, 2].unpack("n")[0]]
  end

  def call(*a)
    case @name
    when "socket"
      s = (a[1] == 2) ? UDPSocket.new : ::Socket.new(:INET, :STREAM)
      @@socks[@@next += 1] = s
      @@next
    when "ioctlsocket" then 0
    when "bind"
      ip, port = Win32API.unpack_addr(a[1])
      @@socks[a[0]].bind(ip, port)
      0
    when "connect"
      ip, port = Win32API.unpack_addr(a[1])
      @@socks[a[0]].connect(ip, port)
      0
    when "getsockname"
      s = @@socks[a[0]]
      _, port, _, ip = s.addr
      a[1][2, 2] = [port].pack("n")
      a[1][4, 4] = ip.split(".").map { |x| x.to_i }.pack("C4")
      0
    when "sendto"
      ip, port = Win32API.unpack_addr(a[4])
      begin
        @@socks[a[0]].send(a[1][0, a[2]], 0, ip, port)
      rescue SystemCallError
        @@last_error = 10051
        -1
      end
    when "recvfrom"
      begin
        data, from = @@socks[a[0]].recvfrom_nonblock(a[2])
        a[1][0, data.bytesize] = data
        a[4][0, 8] = [2, from[1]].pack("Sn") + from[3].split(".").map { |x| x.to_i }.pack("C4")
        data.bytesize
      rescue IO::WaitReadable
        @@last_error = 10035
        -1
      rescue SystemCallError
        @@last_error = 10054
        -1
      end
    when "closesocket"
      s = @@socks.delete(a[0])
      s.close if s && !s.closed?
      0
    when "WSAGetLastError" then @@last_error
    when "SystemFunction036"
      a[0][0, a[1]] = File.open("/dev/urandom", "rb") { |f| f.read(a[1]) }
      1
    else 0
    end
  end
end

P2P_ROOT = File.expand_path(File.join(File.dirname(__FILE__), ".."))
%w(core crypto link protocol transport session runtime).each do |f|
  load File.join(P2P_ROOT, "src", "p2p", f + ".rb")
end
