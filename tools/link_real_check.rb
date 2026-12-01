# Prueba del enlace con RED REAL en Linux/macOS (Ruby >= 1.9 con socket).
# Sustituye Win32API por un adaptador que traduce las llamadas de ws2_32 a
# sockets reales de Ruby, asi se ejecuta src/p2p/link.rb tal cual:
#   * STUN real contra Google/Cloudflare (empaquetado sockaddr y parseo).
#   * Dos enlaces (anfitrion e invitado) en esta maquina con UDP real,
#     cifrado, sesion HELLO/WELCOME y latido.
# Uso: ruby tools/link_real_check.rb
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
      @@socks[a[0]].send(a[1][0, a[2]], 0, ip, port)
    when "recvfrom"
      begin
        data, from = @@socks[a[0]].recvfrom_nonblock(a[2])
        a[1][0, data.bytesize] = data
        a[4][0, 8] = [2, from[1]].pack("Sn") + from[3].split(".").map { |x| x.to_i }.pack("C4")
        data.bytesize
      rescue IO::WaitReadable
        @@last_error = 10035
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

root = File.expand_path(File.join(File.dirname(__FILE__), ".."))
%w(core crypto link protocol transport session runtime).each do |f|
  load File.join(root, "src", "p2p", f + ".rb")
end

def run(links, seconds)
  limit = Time.now.to_f + seconds
  while Time.now.to_f < limit
    links.each { |l| l.update }
    return true if yield
    sleep 0.01
  end
  yield
end

logs = []
log = proc { |line| logs << line; puts "  " + line }
ok = true

puts "1) STUN real + codigo del anfitrion"
host = P2P::Link.new(:host, :log => log).start
run([host], 6) { host.code }
puts "   codigo: #{host.code}"
puts "   IP local detectada: #{host.local_addr.join(':')}"
ok &&= !host.code.nil? && host.public_addr[1] > 0

puts "2) invitado con el codigo, codigo de vuelta y hole punching"
guest = P2P::Link.new(:guest, :log => log,
                      :peer_code => P2P::LinkCode.decode(host.code)).start
run([host, guest], 6) { guest.code }
ok &&= host.accept_peer_code(guest.code)
t0 = Time.now.to_f
connected = run([host, guest], 10) { host.connected? && guest.connected? }
puts "   conectados: #{connected} en #{((Time.now.to_f - t0) * 1000).to_i} ms"
ok &&= connected

puts "3) sesion PokePeer cifrada encima del enlace"
hs = P2P::Session.new(host, { "name" => "Anfitrion" }, :role => :host, :logger => log).start
gs = P2P::Session.new(guest, { "name" => "Invitado" }, :role => :guest, :logger => log).start
limit = Time.now.to_f + 3.5
while Time.now.to_f < limit
  host.update; guest.update; hs.update; gs.update
  sleep 0.01
end
puts "   anfitrion: #{hs.state} con #{hs.peer && hs.peer['name']}, latencia #{hs.latency.inspect} ms"
puts "   invitado:  #{gs.state} con #{gs.peer && gs.peer['name']}"
puts "   paquetes host: #{host.stats.inspect}"
ok &&= hs.connected? && gs.connected? && hs.stats[:pongs] > 0

hs.close
gs.close
puts(ok ? "RESULTADO: OK" : "RESULTADO: FALLO")
exit(ok ? 0 : 1)
