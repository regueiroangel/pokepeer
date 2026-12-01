# Blobs por trozos (Session#send_bulk) sobre el enlace directo REAL de
# link.rb, con la red falsa de test_link.rb: perdida de paquetes, desorden y
# un corte con reconexion a mitad del envio. Hereda los ayudantes de
# TestLink (pair, step, until_true); TinyTest solo ejecuta los tests
# definidos en esta clase (instance_methods(false)).
class TestLinkBulk < TestLink
  # Sesiones de los dos lados sobre un par de enlaces ya conectados.
  def sessions(host, guest)
    @sclock = FakeClock.new
    hs = P2P::Session.new(host, { "name" => "Ana" }, :role => :host, :clock => @sclock).start
    gs = P2P::Session.new(guest, { "name" => "Luis" }, :role => :guest, :clock => @sclock).start
    pump(host, guest, hs, gs, 40)
    assert_equal(:connected, hs.state)
    assert_equal(:connected, gs.state)
    [hs, gs]
  end

  # Desordena lo que espera en cada socket antes de cada paso.
  def pump(host, guest, hs, gs, times, shuffle = false)
    times.times do
      if shuffle
        FakeNet.sockets.each_value { |s| s[:inbox].shuffle! if s[:inbox].size > 1 }
      end
      step([host, guest])
      @sclock.advance(0.05)
      hs.update
      gs.update
    end
  end

  def blob(size, seed)
    srand(seed)
    out = []
    size.times { out << rand(256) }
    out.pack("C*")
  end

  def receive(host, guest, hs, gs, kind, max_steps, shuffle = false)
    got = []
    max_steps.times do
      got.concat(hs.take([kind]))
      break unless got.empty?
      pump(host, guest, hs, gs, 1, shuffle)
    end
    got
  end

  def test_blob_con_30_por_ciento_de_perdida_y_desorden
    host, guest = pair
    assert(until_true([host, guest], 10) { host.connected? && guest.connected? })
    hs, gs = sessions(host, guest)
    data = blob(6000, 11)
    FakeNet.loss = 0.3
    assert(gs.send_bulk(TEST_BLOB, data))
    got = receive(host, guest, hs, gs, TEST_BLOB, 400, true)
    assert_equal(1, got.size, "no llego el blob (estado #{hs.state}/#{gs.state})")
    assert_equal(data, got[0][1])
    assert(guest.stats[:retx] > 0, "con perdida deberia haber retransmisiones")
    assert_equal(:connected, hs.state)
  end

  def test_corte_breve_a_mitad_del_blob_no_pierde_ni_duplica
    host, guest = pair
    assert(until_true([host, guest], 10) { host.connected? && guest.connected? })
    hs, gs = sessions(host, guest)
    data = blob(4000, 5)
    b = FakeNet.machines[1]
    b.offline = true
    assert(gs.send_bulk(TEST_BLOB, data))
    pump(host, guest, hs, gs, 100) # 5 s sin red: los dos reconectan
    assert(host.reconnecting? || guest.reconnecting?, "deberia estar reconectando")
    b.offline = false
    got = receive(host, guest, hs, gs, TEST_BLOB, 400)
    assert_equal(1, got.size)
    assert_equal(data, got[0][1])
    pump(host, guest, hs, gs, 20)
    assert_equal([], hs.take([TEST_BLOB]), "el blob llego dos veces")
  end

  def test_caida_definitiva_descarta_el_blob_a_medias
    host, guest = pair
    assert(until_true([host, guest], 10) { host.connected? && guest.connected? })
    hs, gs = sessions(host, guest)
    # El invitado manda el blob pero al anfitrion solo le llega el primer
    # paquete; despues el invitado desaparece para siempre.
    FakeNet.machines[1].offline = false
    gs.send_bulk(TEST_BLOB, blob(3000, 9))
    inbox = FakeNet.sockets.values.find { |s| s[:machine] == FakeNet.machines[0] && !s[:closed] }[:inbox]
    assert(inbox.size >= 3, "deberian esperar varios trozos (#{inbox.size})")
    inbox.slice!(1..-1)
    FakeNet.machines[1].offline = true
    pump(host, guest, hs, gs, 1)
    assert_equal(1, hs.partial_bulks)
    pump(host, guest, hs, gs, 700) # mas que la ventana de reconexion (25 s)
    assert(hs.state == :disconnected || host.closed?, "el anfitrion sigue: #{hs.state}")
    hs.update
    assert_equal(:disconnected, hs.state)
    assert_equal(0, hs.partial_bulks)
    assert_equal(0, hs.take([TEST_BLOB]).size, "llego un blob incompleto")
    assert(hs.stats[:bulk_dropped] >= 1)
  end
end
