# Base comun de las funciones de juego en Session: registro de tipos,
# mensajes de funciones (send_message/take) y blobs por trozos (send_bulk)
# sobre dos transportes falsos enlazados. El mismo envio sobre el enlace
# directo con perdida y desorden esta en test_link_bulk.rb.
#
# Los tests usan los tipos 18 y 19 (libres; las funciones reales usan 20-39)
# para no pisar los registros del intercambio ni del combate.
TEST_BLOB = 18
TEST_MSG = 19
P2P::Protocol.register(TEST_BLOB, "TEST_BLOB")
P2P::Protocol.register(TEST_MSG, "TEST_MSG", [["texto", :s], ["n", :i]])

class TestBulk < TinyTest::Case
  def make_pair
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b
    b.peer = a
    @logs = []
    logger = proc { |line| @logs << line }
    clock = FakeClock.new
    host = P2P::Session.new(a, { "name" => "Ana", "trainer_id" => 1 },
      :role => :host, :logger => logger, :clock => clock)
    guest = P2P::Session.new(b, { "name" => "Luis", "trainer_id" => 2 },
      :role => :guest, :logger => logger, :clock => clock)
    [a, b, host, guest]
  end

  def connected_pair
    a, b, host, guest = make_pair
    host.start
    guest.start
    4.times { guest.update; host.update }
    assert_equal(:connected, host.state)
    assert_equal(:connected, guest.state)
    [a, b, host, guest]
  end

  def random_bytes(size, seed)
    srand(seed)
    out = []
    size.times { out << rand(256) }
    out.pack("C*")
  end

  def raises_error(fragment)
    yield
  rescue P2P::Error => error
    assert_include(error.message, fragment)
    return
  else
    raise "se esperaba P2P::Error con #{fragment.inspect}"
  end

  def test_registro_de_tipos
    assert(P2P::Protocol.app_type?(TEST_BLOB))
    assert(P2P::Protocol.bulk_type?(TEST_BLOB))
    assert(!P2P::Protocol.bulk_type?(TEST_MSG))
    assert(P2P::Protocol.allowed?(TEST_MSG))
    assert_equal("TEST_BLOB", P2P::Protocol.name_for(TEST_BLOB))
    raises_error("no registrable") { P2P::Protocol.register(P2P::Protocol::PING, "X") }
    raises_error("no registrable") { P2P::Protocol.register(P2P::Protocol::BULK_DATA, "X") }
    raises_error("no registrable") { P2P::Protocol.register(45, "X") }
    raises_error("no registrable") { P2P::Protocol.register(200, "X") }
    assert_equal(40, P2P::Protocol::BULK_DATA)
    assert_equal(41, P2P::Protocol::BULK_ABORT)
  end

  def test_blob_grande_llega_entero_en_trozos_de_menos_de_1100_bytes
    a, b, host, guest = connected_pair
    data = random_bytes(5000, 7)
    antes = b.sent.size
    id = guest.send_bulk(TEST_BLOB, data)
    assert(id.is_a?(Integer) && id > 0)
    trozos = b.sent[antes..-1]
    assert_equal(6, trozos.size)
    trozos.each { |frame| assert(frame.size <= P2P::Link::MAX_FRAME, "frame de #{frame.size} B") }
    host.update
    got = host.take([TEST_BLOB])
    assert_equal(1, got.size)
    assert_equal(TEST_BLOB, got[0][0])
    assert_equal(data, got[0][1])
    assert_equal(0, host.partial_bulks)
    assert_equal(1, host.stats[:bulk_received])
    assert_equal(1, guest.stats[:bulk_sent])
  end

  def test_blob_vacio_y_blob_de_un_trozo_exacto
    a, b, host, guest = connected_pair
    guest.send_bulk(TEST_BLOB, "")
    guest.send_bulk(TEST_BLOB, "x" * P2P::Session::BULK_CHUNK)
    host.update
    got = host.take(TEST_BLOB..TEST_BLOB)
    assert_equal(["", "x" * P2P::Session::BULK_CHUNK], got.map { |t, d| d })
  end

  def test_tope_de_tamano_y_tipos_no_registrados_al_enviar
    a, b, host, guest = connected_pair
    raises_error("maximo") { guest.send_bulk(TEST_BLOB, "x" * (P2P::Session::BULK_MAX + 1)) }
    raises_error("no es un tipo de blob") { guest.send_bulk(TEST_MSG, "x") }
    raises_error("no es un tipo de blob") { guest.send_bulk(P2P::Protocol::PING, "x") }
    raises_error("no es un mensaje registrado") { guest.send_message(TEST_BLOB, {}) }
    raises_error("no es un mensaje registrado") { guest.send_message(P2P::Protocol::HELLO, {}) }
  end

  def test_sin_conexion_no_se_manda_nada
    a, b, host, guest = make_pair
    assert_equal(false, guest.send_bulk(TEST_BLOB, "hola"))
    assert_equal(false, guest.send_message(TEST_MSG, "texto" => "x", "n" => 1))
    assert_equal(0, b.sent.size)
  end

  def test_mensajes_de_funciones_y_take_por_tipo_en_orden
    a, b, host, guest = connected_pair
    guest.send_message(TEST_MSG, "texto" => "uno", "n" => 1)
    guest.send_bulk(TEST_BLOB, "blob")
    guest.send_message(TEST_MSG, "texto" => "dos", "n" => 2)
    host.update
    assert_equal(3, host.inbox_size)
    msgs = host.take([TEST_MSG])
    assert_equal([["uno", 1], ["dos", 2]], msgs.map { |t, v| [v["texto"], v["n"]] })
    assert_equal(1, host.inbox_size)
    assert_equal([[TEST_BLOB, "blob"]], host.take([TEST_BLOB]))
    assert_equal([], host.take([TEST_BLOB, TEST_MSG]))
    assert_equal(:connected, host.state)
  end

  def test_caida_a_mitad_descarta_lo_incompleto
    a, b, host, guest = connected_pair
    data = random_bytes(3000, 3)
    # Solo llegan los dos primeros trozos; despues se cae el enlace.
    b.peer = nil
    guest.send_bulk(TEST_BLOB, data)
    trozos = b.sent.select { |f| P2P::Protocol.decode_frame(f)[0] == P2P::Protocol::BULK_DATA }
    trozos[0, 2].each { |f| a.test_receive(f) }
    host.update
    assert_equal(1, host.partial_bulks)
    assert_equal(0, host.inbox_size)
    a.close
    host.update
    assert_equal(:disconnected, host.state)
    assert_equal(0, host.partial_bulks)
    assert_equal(0, host.inbox_size)
    assert_equal(1, host.stats[:bulk_dropped])
    assert(@logs.any? { |l| l.include?("a medias descartados") })
  end

  def test_cierre_propio_tambien_descarta
    a, b, host, guest = connected_pair
    b.peer = nil
    guest.send_bulk(TEST_BLOB, "y" * 2000)
    a.test_receive(b.sent.last(3)[0])
    host.update
    assert_equal(1, host.partial_bulks)
    host.close
    assert_equal(0, host.partial_bulks)
  end

  def frame(values)
    P2P::Protocol.encode_message(P2P::Protocol::BULK_DATA,
      { "id" => 1, "kind" => TEST_BLOB, "total" => 10, "offset" => 0, "data" => "abcde" }.merge(values))
  end

  def assert_cut(frames, fragment)
    a, b, host, guest = connected_pair
    frames.each { |f| a.test_receive(f) }
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, fragment)
    assert_equal(0, host.partial_bulks)
    assert_equal(0, host.inbox_size)
  end

  def test_trozos_que_no_cuadran_cortan_la_sesion
    assert_cut([frame("offset" => 5)], "empieza a mitad")
    assert_cut([frame({}), frame("offset" => 0)], "trozo en 0, se esperaba 5")
    assert_cut([frame({}), frame("offset" => 5, "total" => 11)], "cambia de tipo o tamano")
    assert_cut([frame("kind" => TEST_MSG)], "tipo no registrado")
    assert_cut([frame("kind" => 77)], "tipo no registrado")
    assert_cut([frame("total" => P2P::Session::BULK_MAX + 1)], "maximo")
    assert_cut([frame("total" => 3)], "mas datos que los anunciados")
    assert_cut([frame("data" => "")], "no valido")
    assert_cut([frame("data" => "z" * (P2P::Session::BULK_CHUNK + 1), "total" => 5000)], "no valido")
    abiertos = (1..P2P::Session::BULK_OPEN_MAX + 1).map { |i| frame("id" => i) }
    assert_cut(abiertos, "demasiados blobs a medias")
  end

  def test_abort_del_otro_descarta_su_blob
    a, b, host, guest = connected_pair
    a.test_receive(frame({}))
    a.test_receive(P2P::Protocol.encode_message(P2P::Protocol::BULK_ABORT,
      "id" => 1, "reason" => "cancelado"))
    host.update
    assert_equal(:connected, host.state)
    assert_equal(0, host.partial_bulks)
    assert_equal(1, host.stats[:bulk_dropped])
  end

  def test_mensajes_de_funciones_antes_del_saludo_cortan
    a, b, host, guest = make_pair
    host.start
    a.test_receive(P2P::Protocol.encode_message(TEST_MSG, "texto" => "x", "n" => 1))
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "antes del saludo")
  end

  def test_buzon_lleno_corta_la_sesion
    a, b, host, guest = connected_pair
    (P2P::Session::INBOX_MAX + 1).times do |i|
      a.test_receive(P2P::Protocol.encode_message(TEST_MSG, "texto" => "x", "n" => i))
    end
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "demasiados mensajes")
  end

  def test_blob_crudo_de_un_tipo_sin_esquema_corta
    a, b, host, guest = connected_pair
    a.test_receive(P2P::Protocol.encode(TEST_BLOB, "suelto"))
    host.update
    assert_equal(:disconnected, host.state)
    assert_include(host.last_error, "sin esquema")
  end

  def test_pokemon_codificado_viaja_como_blob
    require File.join(File.dirname(__FILE__), "fake_game")
    a, b, host, guest = connected_pair
    party = [fake_full_pokemon, PokeBattle_Pokemon.new(PBSpecies::BULBASAUR, 12)]
    blob = party.map { |p| P2P::PokemonCodec.check(p) }
    data = P2P::Protocol.pack_fields([["a", :s], ["b", :s]], "a" => blob[0], "b" => blob[1])
    guest.send_bulk(TEST_BLOB, data)
    host.update
    kind, got = host.take([TEST_BLOB])[0]
    fields = P2P::Protocol.unpack_fields([["a", :s], ["b", :s]], got)
    copy = P2P::PokemonCodec.decode(fields["a"])
    assert_equal(P2P::PokemonCodec.snapshot(party[0]), P2P::PokemonCodec.snapshot(copy))
    assert_equal(12, P2P::PokemonCodec.decode(fields["b"]).level)
  end
end
