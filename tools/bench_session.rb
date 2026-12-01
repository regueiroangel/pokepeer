# Coste del enlace directo en una sesion parada (Ruby 1.8.7 compatible).
# Dos jugadores sobre la red UDP falsa de test/test_link.rb, con reloj
# simulado a 60 frames por segundo: cuenta paquetes por segundo de cada lado
# y mide el tiempo REAL de CPU que se va en Link#update + Session#update.
#   ruby tools/bench_session.rb          # 60 s simulados
#   BENCH_SECONDS=120 ruby tools/bench_session.rb
root = File.expand_path(File.join(File.dirname(__FILE__), ".."))
$LOAD_PATH.unshift(File.join(root, "test"))
require File.join(root, "test", "test_helper")
load File.join(root, "test", "test_link.rb")

module BenchSession
  class Clock
    def initialize; @now = 5000.0; end
    def call; @now; end
    def advance(s); @now += s; end
  end

  def self.cpu
    t = Process.times
    t.utime + t.stime
  end

  def self.run(seconds)
    FakeWinsock.reset!
    srand(7)
    FakeNet.reset!
    clock = Clock.new
    stuns = [[FakeNet::STUN_IP, 3478], [FakeNet::STUN2_IP, 3478]]
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    b = FakeNet.machine("B", "10.0.0.20", "95.2.2.2")
    opts = { :clock => clock, :stun_servers => stuns }
    FakeNet.current = a
    host = P2P::Link.new(:host, opts.merge(:local_ip => a.private_ip)).start
    200.times { clock.advance(0.05); host.update; break if host.code }
    FakeNet.current = b
    guest = P2P::Link.new(:guest, opts.merge(:local_ip => b.private_ip,
                          :peer_code => P2P::LinkCode.decode(host.code))).start
    200.times { clock.advance(0.05); host.update; guest.update; break if guest.code }
    raise "codigo de vuelta: #{host.last_error}" unless host.accept_peer_code(guest.code)
    200.times do
      clock.advance(0.05); host.update; guest.update
      break if host.connected? && guest.connected?
    end
    raise "no conectaron" unless host.connected? && guest.connected?
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => clock).start
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => clock).start
    frame = 1.0 / 60
    # Handshake y unos segundos para estabilizar.
    (5 * 60).times { clock.advance(frame); host.update; guest.update; hs.update; gs.update }
    raise "sin sesion" unless hs.connected? && gs.connected?
    sent0 = host.stats[:sent]
    recv0 = host.stats[:received]
    gsent0 = guest.stats[:sent]
    t0 = cpu
    worst = 0.0
    (seconds * 60).times do
      clock.advance(frame)
      w = Time.now
      host.update
      hs.update
      d = Time.now - w
      worst = d if d > worst
      guest.update
      gs.update
    end
    spent = (cpu - t0) * 1000.0
    raise "la sesion se corto" unless hs.connected? && gs.connected?
    {
      :sent => (host.stats[:sent] - sent0) / seconds.to_f,
      :received => (host.stats[:received] - recv0) / seconds.to_f,
      :guest_sent => (guest.stats[:sent] - gsent0) / seconds.to_f,
      # CPU de los DOS jugadores en este proceso: se divide entre dos.
      :cpu => spent / seconds.to_f / 2.0,
      :worst => worst * 1000.0
    }
  end
end

seconds = (ENV["BENCH_SECONDS"] || 60).to_i
r = BenchSession.run(seconds)
heartbeat = P2P::Session::HEARTBEAT
puts "ruby #{RUBY_VERSION} #{RUBY_PLATFORM} | latido #{heartbeat} s, timeout #{P2P::Session::TIMEOUT} s, #{seconds} s simulados"
puts sprintf("paquetes por segundo (un jugador): %.2f enviados + %.2f recibidos = %.2f",
             r[:sent], r[:received], r[:sent] + r[:received])
puts sprintf("CPU por segundo de sesion (un jugador, Link + Session): %.1f ms", r[:cpu])
puts sprintf("frame mas caro del anfitrion: %.1f ms", r[:worst])
