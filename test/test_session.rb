# Tests de la sesion con dos transportes falsos enlazados (sin sockets).
class FakeClock
  attr_reader :now

  def initialize
    @now = 1000.0
  end

  def call
    @now
  end

  def advance(seconds)
    @now += seconds
  end
end

class TestSession < TinyTest::Case
  def identity(name, id, opts = {})
    {
      :protocol => opts[:protocol] || P2P::Protocol::VERSION,
      :game => opts[:game] || P2P::Protocol::GAME_VERSION,
      :hash => opts[:hash] || "dev",
      :name => name,
      :trainer_id => id,
      :trainertype => opts[:trainertype] || 1,
      :gender => opts[:gender] || 0
    }
  end

  def make_pair(guest_opts = {}, host_opts = {})
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b
    b.peer = a
    logs = []
    logger = proc { |line| logs << line }
    clock = FakeClock.new
    host = P2P::Session.new(a, identity("Host", 1, host_opts),
      :role => :host, :logger => logger, :clock => clock)
    guest = P2P::Session.new(b, identity("Guest", 2, guest_opts),
      :role => :guest, :logger => logger, :clock => clock)
    [a, b, host, guest, clock, logs]
  end

  def pump(host, guest, times = 4)
    times.times do
      guest.update
      host.update
    end
  end

  def count_frames(sent, type)
    sent.select { |frame| P2P::Protocol.decode_frame(frame)[0] == type }.length
  end

  def test_intervalos_de_heartbeat_y_timeout
    assert_equal(2.0, P2P::Session::HEARTBEAT)
    assert(P2P::Session::TIMEOUT < 5.0)
  end

  def test_handshake_host_invitado
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    assert_equal(:connected, host.state)
    assert_equal(:connected, guest.state)
    assert_equal("Guest", host.peer["name"])
    assert_equal("Host", guest.peer["name"])
    assert_equal(2, host.peer["trainer_id"])
    assert_equal(1, guest.peer["trainer_id"])
    assert_equal(P2P::Protocol::GAME_VERSION, host.peer["game"])
    assert_equal(P2P::Protocol::VERSION, guest.peer["protocol"])
    assert_equal(1, count_frames(b.sent, P2P::Protocol::HELLO))
    assert_equal(1, count_frames(a.sent, P2P::Protocol::WELCOME))
    assert(logs.any? { |line| line.include?("handshake OK") })
  end

  def test_heartbeat_ping_pong_en_cada_latido
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    clock.advance(P2P::Session::HEARTBEAT + 0.1)
    pump(host, guest, 3)
    assert(host.stats[:pings] >= 1)
    assert(guest.stats[:pongs] >= 1)
    assert(guest.stats[:pings] >= 1)
    assert(host.stats[:pongs] >= 1)
    assert(count_frames(b.sent, P2P::Protocol::PING) >= 1)
    assert(count_frames(a.sent, P2P::Protocol::PONG) >= 1)
  end

  def test_caida_se_detecta_en_menos_de_cinco_segundos
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    assert_equal(:connected, host.state)
    start = Time.now
    clock.advance(P2P::Session::TIMEOUT + 0.1)
    host.update
    elapsed = Time.now - start
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "sin respuesta")
    assert(P2P::Session::TIMEOUT + 0.1 < 5.0)
    assert(elapsed < 5.0)
  end

  def test_transporte_cerrado_desconecta_al_instante
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    a.close
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "transporte cerrado")
  end

  def test_version_de_protocolo_distinta_se_rechaza
    a, b, host, guest, clock, logs = make_pair(:protocol => 99)
    host.start
    guest.start
    host.update
    guest.update
    assert_equal(:rejected, host.state)
    assert_equal(:rejected, guest.state)
    assert_include(host.last_error, "version de protocolo distinta")
    assert_include(host.last_error, "local=1")
    assert_include(host.last_error, "remoto=99")
    assert_include(guest.last_error, "version de protocolo distinta")
    assert_equal(1, count_frames(a.sent, P2P::Protocol::REJECT))
    assert(logs.any? { |line| line.include?("version de protocolo distinta") })
  end

  def test_version_de_juego_distinta_se_rechaza
    a, b, host, guest, clock, logs = make_pair(:game => "2.19")
    host.start
    guest.start
    host.update
    guest.update
    assert_equal(:rejected, host.state)
    assert_include(host.last_error, "version del juego distinta")
    assert_include(host.last_error, "2.19")
  end

  def test_hash_de_datos_distinto_se_rechaza
    a, b, host, guest, clock, logs = make_pair(:hash => "otro-hash")
    host.start
    guest.start
    host.update
    guest.update
    assert_equal(:rejected, host.state)
    assert_include(host.last_error, "hash de datos distinto")
  end

  def test_lista_blanca_en_session
    a, b, host, guest, clock, logs = make_pair
    host.start
    a.test_receive(P2P::Protocol.encode(P2P::Protocol::TRADE_OFFER, "x"))
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "lista blanca")
  end

  # Equivalente a localhost: dos Connection reales de core.rb con un par de
  # sockets falsos, sin transportes falsos en medio.
  def test_extremo_a_extremo_sobre_core_con_sockets_falsos
    FakeWinsock.reset!
    sock_a = P2P::Socket.tcp
    sock_b = P2P::Socket.tcp
    FakeWinsock.pipe(sock_a.fd, sock_b.fd)
    clock = FakeClock.new
    logs = []
    logger = proc { |line| logs << line }
    host = P2P::Session.new(
      P2P::Transport::ConnectionAdapter.new(P2P::Connection.new(sock_a)),
      identity("Host", 1), :role => :host, :logger => logger, :clock => clock)
    guest = P2P::Session.new(
      P2P::Transport::ConnectionAdapter.new(P2P::Connection.new(sock_b)),
      identity("Guest", 2), :role => :guest, :logger => logger, :clock => clock)
    host.start
    guest.start
    pump(host, guest, 4)
    assert_equal(:connected, host.state)
    assert_equal(:connected, guest.state)
    assert_equal("Guest", host.peer["name"])

    clock.advance(P2P::Session::HEARTBEAT + 0.1)
    pump(host, guest, 3)
    assert(host.stats[:pongs] >= 1)
    assert(guest.stats[:pongs] >= 1)

    start = Time.now
    clock.advance(P2P::Session::TIMEOUT + 0.1)
    host.update
    assert_equal(:disconnected, host.state)
    assert(Time.now - start < 5.0)
  end

  def test_sin_hilos_ni_marshal
    source = File.read(File.join($P2P_ROOT, "src/p2p/session.rb"))
    assert_equal(nil, source[/Thread|Marshal\.(load|dump)|require_relative|JSON\./])
  end
end
