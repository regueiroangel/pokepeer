# Prueba de integracion con sockets UDP REALES de Windows (ws2_32 por Win32API),
# sin FakeWinsock: hole punching en loopback, cifrado, dos Session encima,
# caida sin BYE con la ventana de reconexion, tope de frame y coste de cripto.
#
# Uso (Windows, Ruby 1.8.7 i386-mingw32, el mismo Ruby que lleva el juego):
#   ruby tools/live_udp_test.rb           # prueba completa (~50 s)
#   ruby tools/live_udp_test.rb --stun    # ademas, STUN real contra Internet
#
# Deja el log de los enlaces en tools/live_udp_test.log (ignorado por git).
ROOT = File.expand_path(File.join(File.dirname(__FILE__), ".."))
CON_STUN = ARGV.include?("--stun")
begin; require "Win32API"; rescue LoadError; end
# El juego trae ::Socket.gethostbyname (lo usa core.rb para los STUN por nombre).
begin; require "socket"; rescue LoadError; end if CON_STUN
%w(core crypto link protocol transport session runtime).each do |f|
  require File.join(ROOT, "src/p2p", f + ".rb")
end

$fallos = 0
def check(nombre, cond, detalle = "")
  if cond
    puts "PASS #{nombre} #{detalle}"
  else
    $fallos += 1
    puts "FAIL #{nombre} #{detalle}"
  end
end

def ahora
  Time.now.to_f
end

class Log
  def initialize(path)
    @f = File.open(path, "w")
  end

  def call(m)
    @f.puts(Time.now.strftime("%H:%M:%S") + " " + m.to_s)
    @f.flush
  end
end

def identidad(nombre, tid)
  P2P::Protocol.normalize_identity(
    "protocol" => P2P::Protocol::VERSION,
    "game" => P2P::Protocol::GAME_VERSION,
    "hash" => "testhash",
    "name" => nombre,
    "trainer_id" => tid,
    "trainertype" => 0,
    "gender" => 0,
    "mod" => P2P::MOD_VERSION)
end

# Dos Link ya conectados por loopback, sin STUN.
def par_conectado(log)
  host = P2P::Link.new(:host, :log => log, :local_ip => "127.0.0.1",
                       :stun_servers => []).start
  5.times { host.update }
  guest_sock = P2P::UdpSocket.open(0)
  secreto = P2P::Crypto.random_bytes(6)
  codigo_guest = P2P::LinkCode.encode(P2P::LinkCode::GUEST, "127.0.0.1",
    guest_sock.local_port, "127.0.0.1", guest_sock.local_port, secreto)
  guest = P2P::Link.new(:guest, :log => log, :local_ip => "127.0.0.1",
    :stun_servers => [], :socket => guest_sock,
    :peer_code => P2P::LinkCode.decode(host.code), :secret => secreto)
  aceptado = host.accept_peer_code(codigo_guest)
  guest.start
  limite = ahora + 10.0
  while ahora < limite
    host.update
    guest.update
    break if host.connected? && guest.connected?
  end
  [host, guest, aceptado, host.code]
end

t0 = ahora
log = Log.new(File.join(File.dirname(__FILE__), "live_udp_test.log"))

# --- Enlace y sesion -------------------------------------------------------
host_link, guest_link, aceptado, codigo_host = par_conectado(log)
check("host genera codigo sin STUN", !codigo_host.nil?, codigo_host.to_s[0, 9].to_s + "...")
check("host acepta el codigo de vuelta", aceptado, host_link.last_error.to_s)
check("hole punching en loopback (UDP real)",
      host_link.connected? && guest_link.connected?,
      "host=#{host_link.state} guest=#{guest_link.state} " + host_link.last_error.to_s)

hses = P2P::Session.new(host_link, identidad("Anfitrion", 111),
                        :role => :host, :logger => log)
gses = P2P::Session.new(guest_link, identidad("Invitado", 222),
                        :role => :guest, :logger => log)
hses.start
gses.start

fin = ahora + 8.0
while ahora < fin
  host_link.update
  guest_link.update
  hses.update
  gses.update
  break if hses.connected? && gses.connected? && hses.latency
end
check("handshake sobre UDP real", hses.connected? && gses.connected?,
      "host=#{hses.state} guest=#{gses.state} err=#{hses.last_error}")
check("el peer ve el nombre", hses.peer && hses.peer["name"] == "Invitado",
      hses.peer ? hses.peer["name"].to_s : "sin peer")
check("el peer ve la version del mod",
      gses.peer && gses.peer["mod"] == P2P::MOD_VERSION,
      gses.peer ? gses.peer["mod"].to_s : "sin peer")
puts format("INFO latencia medida: %s ms", hses.latency.to_s)

# --- Caida real del otro lado: cerrar sin BYE y medir el timeout ----------
guest_link.instance_variable_get(:@socket).close
inicio = ahora
detectado = nil
reconectando = nil
while ahora < inicio + 40.0
  host_link.update
  hses.update
  reconectando ||= (ahora - inicio) if host_link.reconnecting?
  if hses.state == :disconnected
    detectado = ahora - inicio
    break
  end
end
puts format("INFO sin BYE: enlace reconectando a los %s s; sesion caida a los %s s",
            reconectando ? sprintf("%.1f", reconectando) : "nunca",
            detectado ? sprintf("%.1f", detectado) : "nunca (>40)")
check("caida declarada tras la ventana de reconexion", !detectado.nil?,
      detectado ? sprintf("%.2f s: %s", detectado, hses.last_error.to_s) : hses.state.to_s)
host_link.close rescue nil

# --- Tope de frame del enlace (par aparte, sin sesion encima) -------------
host2, guest2, ok2, _ = par_conectado(log)
check("segundo par conectado", ok2 && host2.connected? && guest2.connected?,
      "host=#{host2.state} guest=#{guest2.state}")

antes = host2.stats[:received]
guest2.send_frame(P2P::Protocol.encode(P2P::Protocol::PING, "x" * 1000))
entro = nil
t = ahora
while ahora < t + 6.0
  host2.update
  guest2.update
  if host2.stats[:received] > antes
    entro = ahora - t
    break
  end
end
check("frame de 1.005 B por el enlace (UDP real)", !entro.nil?,
      entro ? format("%.0f ms", entro * 1000) : "no llego")

reboto = nil
begin
  guest2.send_frame("z" * 1200)
rescue P2P::Error => error
  reboto = error.message
rescue Exception => error
  reboto = error.class.to_s
end
check("frame de 1.200 B se rechaza (MAX_FRAME #{P2P::Link::MAX_FRAME})", !reboto.nil?, reboto.to_s)
host2.close rescue nil

# --- STUN real (opcional): lo mismo que hace "Crear sala online" ----------
# No imprime la IP publica entera (solo los dos primeros octetos y el puerto).
if CON_STUN
  real = P2P::Link.new(:host, :log => log).start
  limite = ahora + 6.0
  while ahora < limite
    real.update
    break if real.state != :stun
    sleep 0.01
  end
  pub = real.public_addr || ["0.0.0.0", 0]
  oculta = pub[0].to_s.sub(/\.\d+\.\d+\z/, ".x.x")
  check("STUN real responde", pub[1].to_i > 0,
        "publica #{oculta}:#{pub[1]} estado=#{real.state}")
  puts "INFO #{real.nat_info}"
  check("codigo de sala con direccion publica", !real.code.nil? && pub[1].to_i > 0,
        real.code.to_s[0, 9] + "...")
  real.close rescue nil
end

# --- Coste del bombeo por frame y cripto real -----------------------------
host_solo = P2P::Link.new(:host, :log => nil, :local_ip => "127.0.0.1",
                          :stun_servers => []).start
5.times { host_solo.update }
t = ahora
1000.times { host_solo.update }
puts format("INFO bombeo en reposo: %.1f us por frame", (ahora - t) / 1000.0 * 1_000_000)
host_solo.close rescue nil

clave = "k" * 32
nonce = "n" * 12
[120, 1100, 13000].each do |n|
  plano = "a" * n
  t = ahora
  100.times { P2P::Crypto.seal(clave, nonce, plano, "PZ\x02\x00\x00\x00\x00") }
  sello = (ahora - t) / 100.0
  sellado = P2P::Crypto.seal(clave, nonce, plano, "PZ\x02\x00\x00\x00\x00")
  t = ahora
  100.times { P2P::Crypto.open(clave, nonce, sellado, "PZ\x02\x00\x00\x00\x00") }
  abre = (ahora - t) / 100.0
  puts format("INFO cripto %5d B: seal %6.2f ms, open %6.2f ms", n, sello * 1000, abre * 1000)
end

puts format("INFO total %.1f s, ruby %s %s", ahora - t0, RUBY_VERSION, RUBY_PLATFORM)
puts($fallos == 0 ? "LIVE OK" : "LIVE FALLOS: #{$fallos}")
exit($fallos == 0 ? 0 : 1)
