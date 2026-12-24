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
      :gender => opts[:gender] || 0,
      :mod => opts[:mod] || P2P::MOD_VERSION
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
    assert_include(host.last_error, "versiones distintas de PokePeer")
    assert_include(host.last_error, "anfitrion #{P2P::MOD_VERSION} (protocolo #{P2P::Protocol::VERSION})")
    assert_include(host.last_error, "(protocolo 99)")
    # El invitado ve el mismo texto (con papeles, no "tu"/"el otro").
    assert_equal(host.last_error, guest.last_error)
    assert_equal(1, count_frames(a.sent, P2P::Protocol::REJECT))
    assert(logs.any? { |line| line.include?("versiones distintas de PokePeer") })
  end

  def test_quien_tiene_que_actualizar
    cmp = proc { |a, b| P2P::Session.compare_versions(a, b) }
    assert_equal(-1, cmp.call("0.5.0-beta.9", "0.5.0-beta.10"))
    assert_equal(1, cmp.call("0.5.0", "0.5.0-beta.10"))
    assert_equal(1, cmp.call("0.10.0", "0.9.9"))
    assert_equal(0, cmp.call("0.5.0-beta.10", "0.5.0-beta.10"))
    assert_equal(-1, cmp.call("", "0.5.0-beta.10"))
    assert_equal(1, cmp.call("0.5.0-beta.10", ""))
    assert_include(P2P::Session.update_advice("0.5.0-beta.9", "0.5.0-beta.10"), "en el anfitrion")
    assert_include(P2P::Session.update_advice("0.5.0-beta.10", "0.5.0-beta.9"), "en el invitado")
    assert_include(P2P::Session.update_advice("0.5.0", "0.5.0"), "los dos")
  end

  # Mismo protocolo pero otra version del mod: el combate y los blobs pueden
  # ser distintos, asi que se rechaza con las dos versiones.
  def test_version_del_mod_distinta_se_rechaza
    a, b, host, guest, clock, logs = make_pair(:mod => "0.5.0-beta.1")
    host.start
    guest.start
    pump(host, guest)
    assert_equal(:rejected, host.state)
    assert_equal(:rejected, guest.state)
    assert_include(guest.last_error, "invitado 0.5.0-beta.1")
    # Lo que hay que hacer va delante, y es lo mismo en los dos lados.
    assert_equal(0, guest.last_error.index("Falta actualizar PokePeer en el invitado: abre PokePeer"))
    assert_equal(host.last_error, guest.last_error)
    assert(!guest.last_error.include?("protocolo"), "el protocolo es el mismo")
    assert_include(guest.last_error, "anfitrion #{P2P::MOD_VERSION}")
  end

  # Un anfitrion que todavia no compara el mod manda WELCOME: corta el invitado.
  def test_invitado_corta_si_el_anfitrion_es_de_otra_version
    a, b, host, guest, clock, logs = make_pair
    guest.start
    otra = P2P::Protocol.normalize_identity(identity("Viejo", 7, :mod => "0.5.0-beta.1"))
    a.send_frame(P2P::Protocol.encode_message(P2P::Protocol::WELCOME, otra))
    guest.update
    assert_equal(:disconnected, guest.state)
    assert_include(guest.last_error, "anfitrion 0.5.0-beta.1")
  end

  # Lo que llego antes del cierre se procesa.
  def test_mensajes_recibidos_justo_antes_del_cierre_no_se_pierden
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    a.send_frame(P2P::Protocol.encode_message(P2P::Protocol::PING, "seq" => 1, "time" => 5))
    antes = guest.stats[:pings]
    b.close
    guest.update
    assert_equal(antes + 1, guest.stats[:pings])
    assert_equal(:disconnected, guest.state)
    assert_equal("transporte cerrado", guest.last_error)
  end

  # Un invitado de 0.2.0-beta.2 (protocolo 1) manda un HELLO sin "mod": se
  # decodifica igual y se rechaza mostrando las dos versiones.
  def test_invitado_del_protocolo_1_se_rechaza_con_las_dos_versiones
    a, b, host, guest, clock, logs = make_pair
    host.start
    viejo = P2P::Protocol::SCHEMAS[P2P::Protocol::HELLO][0, 7]
    valores = { "protocol" => 1, "game" => "2.18", "hash" => "dev", "name" => "Viejo",
                "trainer_id" => 5, "trainertype" => 0, "gender" => 0 }
    payload = ""
    viejo.each do |nombre, tipo|
      texto = valores[nombre].to_s
      payload << [texto.size].pack("n") << texto
    end
    b.send_frame(P2P::Protocol.encode(P2P::Protocol::HELLO, payload))
    host.update
    assert_equal(:rejected, host.state)
    assert_include(host.last_error, "anfitrion #{P2P::MOD_VERSION} (protocolo #{P2P::Protocol::VERSION})")
    assert_include(host.last_error, "invitado anterior a 0.2.0-beta.3 (protocolo 1)")
    # Lo que recibe el viejo es un REJECT de siempre (mismo esquema).
    tipo, rechazo = P2P::Protocol.decode_frame(a.sent.last)
    assert_equal(P2P::Protocol::REJECT, tipo)
    assert_include(rechazo["reason"], "protocolo 1")
  end

  # Un anfitrion de 0.2.0-beta.2 no entiende el campo "mod" y corta: el
  # invitado lo explica en vez de un "transporte cerrado" a secas.
  def test_cierre_durante_el_saludo_sugiere_otra_version
    a, b, host, guest, clock, logs = make_pair
    guest.start
    b.close            # el adaptador TCP ve el cierre del otro lado
    guest.update
    assert_equal(:disconnected, guest.state)
    assert_include(guest.last_error, "otra version de PokePeer")
    assert_include(guest.last_error, P2P::MOD_VERSION)
  end

  def test_peer_ve_la_version_del_mod
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    pump(host, guest)
    assert_equal(P2P::MOD_VERSION, host.peer["mod"])
    assert_equal(P2P::MOD_VERSION, guest.peer["mod"])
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

  # Tipos sin registrar (77) fuera; un blob registrado (TRADE_OFFER) que
  # llega como mensaje suelto, tambien: solo vale por send_bulk.
  def test_lista_blanca_en_session
    a, b, host, guest, clock, logs = make_pair
    host.start
    a.test_receive(P2P::Protocol.encode(77, "x"))
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "lista blanca")
    a, b, host, guest, clock, logs = make_pair
    host.start
    guest.start
    4.times { guest.update; host.update }
    a.test_receive(P2P::Protocol.encode(P2P::Protocol::TRADE_OFFER, "x"))
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "sin esquema")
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
