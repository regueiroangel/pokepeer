# Prueba del enlace con RED REAL en Linux/macOS (Ruby >= 1.9 con socket).
# Con el adaptador de win32_udp.rb se ejecuta src/p2p/link.rb tal cual:
#   * STUN real contra Google/Cloudflare (empaquetado sockaddr y parseo).
#   * Dos enlaces (anfitrion e invitado) en esta maquina con UDP real,
#     cifrado, sesion HELLO/WELCOME y latido.
# Uso: ruby tools/link_real_check.rb
require File.expand_path(File.join(File.dirname(__FILE__), "win32_udp"))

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
