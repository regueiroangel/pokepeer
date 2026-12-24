# -*- coding: utf-8 -*-
# Intercambio (src/p2p/trade.rb): protocolo, reglas, confirmacion en dos
# fases, cancelaciones y caidas en cada fase, y reconciliacion del diario
# tras cerrar el juego. Sin red ni juego: TradePair (test/fake_trade.rb).
require File.join(File.dirname(__FILE__), "fake_trade")

class TestTrade < TinyTest::Case
  Codec = P2P::PokemonCodec
  T = P2P::Trade

  def setup
    Codec::GameData.reset
    @dirs = [trade_tmpdir("a"), trade_tmpdir("b")]
    @logs = []
  end

  def teardown
    @dirs.each { |dir| FileUtils.rm_rf(dir) }
  end

  def ana_game
    party = [PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 30, "Ana", 1111),
             PokeBattle_Pokemon.new(PBSpecies::BULBASAUR, 12, "Ana", 1111)]
    party[0].name = "Chispa"
    party[0].item = PBItems::LEFTOVERS
    FakeTradeGame.new("Ana", 1111, party)
  end

  def luis_game
    party = [PokeBattle_Pokemon.new(PBSpecies::MACHOKE, 35, "Luis", 2222),
             PokeBattle_Pokemon.new(PBSpecies::KADABRA, 33, "Luis", 2222)]
    FakeTradeGame.new("Luis", 2222, party)
  end

  def pair
    @pair = TradePair.new(ana_game, luis_game, @dirs, @logs)
    @ana_id = Codec.identity(@pair.host_game.party[0])
    @luis_id = Codec.identity(@pair.guest_game.party[0])
    @pair
  end

  # Ofertas de los dos (hueco 0) y aceptaciones.
  def negotiate(p)
    assert_nil(p.ht.offer(0))
    assert_nil(p.gt.offer(0))
    p.pump
    assert(p.hm.remote_offer? && p.gm.remote_offer?, "no llegaron las ofertas")
    p.hm.accept
    p.gm.accept
    p.pump
    assert(p.hm.committing? && p.gm.committing?, "no pasan a confirmar")
  end

  # Cada Pokemon esta exactamente en una partida GUARDADA: o en la suya
  # (no se hizo) o en la del otro (se hizo). Nunca en las dos ni en ninguna.
  def assert_conserved(p, traded)
    a = p.host_game.saved_identities
    b = p.guest_game.saved_identities
    if traded
      assert(a.include?(@luis_id) && !a.include?(@ana_id), "Ana deberia tener el de Luis y no el suyo")
      assert(b.include?(@ana_id) && !b.include?(@luis_id), "Luis deberia tener el de Ana y no el suyo")
    else
      assert(a.include?(@ana_id) && !a.include?(@luis_id), "Ana deberia conservar el suyo")
      assert(b.include?(@luis_id) && !b.include?(@ana_id), "Luis deberia conservar el suyo")
    end
    assert_equal(1, (a + b).select { |x| x == @ana_id }.size, "Pikachu duplicado o perdido")
    assert_equal(1, (a + b).select { |x| x == @luis_id }.size, "Machoke duplicado o perdido")
  end

  def assert_journals_empty(p)
    assert_equal([], p.hj.pending.map { |e| e["trade"] }, "Ana tiene diarios pendientes")
    assert_equal([], p.gj.pending.map { |e| e["trade"] }, "Luis tiene diarios pendientes")
  end

  # --- camino feliz -----------------------------------------------------------

  def test_intercambio_completo_conserva_ot_y_registra
    p = pair
    negotiate(p)
    trade = p.hm.trade_id
    assert_equal(trade, p.gm.trade_id)
    assert(trade =~ T::TRADE_ID)
    p.gt.guest_prepare!
    assert_equal(T::S_PREPARED, p.gj.find(trade)["state"])
    p.pump
    assert(p.hm.peer_prepared?)
    received = p.ht.host_decide!
    assert(received)
    assert_equal(T::S_SAVED, p.hj.find(trade)["state"])
    p.pump
    assert(p.gm.go?)
    got, saved = p.gt.guest_finish!
    assert(saved)
    p.pump
    assert(p.hm.peer_done?)
    p.ht.host_finish!
    # Ana recibe a Machoke de Luis con su OT, su ID y "intercambiado".
    ana = p.host_game.party[0]
    assert_equal(PBSpecies::MACHOKE, ana.species)
    assert_equal("Luis", ana.ot)
    assert_equal(2222, ana.trainerID)
    assert_equal(2, ana.obtainMode)
    assert_equal(35, ana.level)
    luis = p.guest_game.party[0]
    assert_equal(PBSpecies::PIKACHU, luis.species)
    assert_equal("Ana", luis.ot)
    assert_equal("Chispa", luis.name)
    assert_equal(PBItems::LEFTOVERS, luis.item)
    assert_equal([PBSpecies::MACHOKE], p.host_game.registered)
    assert_equal([PBSpecies::PIKACHU], p.guest_game.registered)
    assert_equal(1, p.host_game.saves)
    assert_equal(1, p.guest_game.saves)
    assert_conserved(p, true)
    assert_journals_empty(p)
    assert_equal(T::S_DONE, p.hj.state_of(trade))
    assert_equal(T::S_DONE, p.gj.state_of(trade))
    # El resto del equipo no cambia.
    assert_equal(PBSpecies::BULBASAUR, p.host_game.party[1].species)
    assert_equal(PBSpecies::KADABRA, p.guest_game.party[1].species)
  end

  def test_el_dado_en_otro_hueco_y_mensajes_en_el_log
    p = pair
    assert_nil(p.ht.offer(1))
    assert_nil(p.gt.offer(1))
    p.pump
    p.hm.accept
    p.gm.accept
    p.pump
    p.gt.guest_prepare!; p.pump
    p.ht.host_decide!; p.pump
    p.gt.guest_finish!; p.pump
    p.ht.host_finish!
    assert_equal(PBSpecies::KADABRA, p.host_game.party[1].species)
    assert_equal(PBSpecies::BULBASAUR, p.guest_game.party[1].species)
    assert_equal(PBSpecies::PIKACHU, p.host_game.party[0].species)
    text = @logs.join("\n")
    ["oferta enviada", "los dos aceptan", "decidido y guardado", "terminado y guardado"].each do |part|
      assert_include(text, part)
    end
  end

  # --- reglas -----------------------------------------------------------------

  def test_no_se_ofrece_el_unico_pokemon_sano_ni_huevos_ni_oscuros
    p = pair
    game = p.host_game
    game.party[1].hp = 0
    assert_include(p.ht.offer(0), "unico Pokemon sano")
    game.party[1].hp = 10
    game.party[1].eggsteps = 100
    assert_include(p.ht.offer_problem(0), "unico Pokemon sano")
    game.party[1].eggsteps = 0
    assert_nil(p.ht.offer_problem(0))
    game.party[0].eggsteps = 500
    assert_include(p.ht.offer_problem(0), "huevos")
    game.party[0].eggsteps = 0
    game.party[0].shadow = true
    game.party[0].heartgauge = 10
    assert_include(p.ht.offer_problem(0), "oscuros")
    assert_include(p.ht.offer_problem(5), "no hay Pokemon")
    p.pump
    assert(!p.gm.remote_offer?, "no deberia haber salido ninguna oferta")
  end

  def test_pokemon_con_campo_raro_no_se_ofrece
    p = pair
    p.host_game.party[0].instance_variable_set("@trucado", 1)
    assert_include(p.ht.offer(0), "no se puede mandar")
  end

  def test_oferta_con_especie_u_objeto_inexistente_se_rechaza_con_motivo
    p = pair
    p.gt.offer(0)
    # Ana manda a mano un Pokemon que no existe en el juego de Luis.
    malo = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 30, "Ana", 1111)
    malo.species = 700
    blob = Codec.encode(malo)
    p.hs.send_bulk(T::OFFER, P2P::Protocol.pack_fields(T::OFFER_SCHEMA,
                   "nonce" => T.new_nonce, "pokemon" => blob))
    p.pump
    assert(!p.gm.remote_offer?)
    assert_include(p.gm.cancel_reason, "no vale")
    assert_include(p.gm.cancel_reason, "especie 700")
    assert_include(p.hm.cancel_reason, "tu Pokemon no vale en el juego de Luis")
    # Objeto inexistente.
    p.gt.offer(0)
    malo = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 30, "Ana", 1111)
    malo.item = 650
    p.hs.send_bulk(T::OFFER, P2P::Protocol.pack_fields(T::OFFER_SCHEMA,
                   "nonce" => T.new_nonce, "pokemon" => Codec.encode(malo)))
    p.pump
    assert_include(p.gm.cancel_reason, "objeto 650")
  end

  def test_huevo_recibido_se_rechaza
    p = pair
    huevo = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 5, "Ana", 1111)
    huevo.eggsteps = 1000
    p.hs.send_bulk(T::OFFER, P2P::Protocol.pack_fields(T::OFFER_SCHEMA,
                   "nonce" => T.new_nonce, "pokemon" => Codec.encode(huevo)))
    p.pump
    assert_include(p.gm.cancel_reason, "huevo")
    assert(!p.gm.remote_offer?)
  end

  def test_oferta_mal_formada_no_rompe_nada
    p = pair
    p.hs.send_bulk(T::OFFER, "basura")
    p.pump
    assert(!p.gm.remote_offer?)
    assert(p.gs.connected?)
    assert(@logs.any? { |l| l.include?("descartado") })
  end

  # --- aceptar exactamente lo que se ve ----------------------------------------

  def test_cambiar_la_oferta_anula_las_aceptaciones
    p = pair
    p.ht.offer(0)
    p.gt.offer(0)
    p.pump
    p.hm.accept
    p.pump
    assert(p.gm.accepted_by_peer?)
    # Luis cambia de Pokemon antes de aceptar: lo de Ana ya no vale.
    p.gt.offer(1)
    p.pump
    assert(!p.gm.accepted_by_peer?)
    assert(!p.hm.accepted_locally?)
    p.gm.accept
    p.pump
    assert(!p.hm.committing?, "Ana no ha aceptado el Kadabra")
    assert(!p.gm.committing?)
    p.hm.accept
    p.pump
    assert(p.hm.committing? && p.gm.committing?)
    assert_equal(PBSpecies::KADABRA, p.hm.remote[:pokemon].species)
  end

  def test_accept_de_otras_ofertas_y_commit_fuera_de_lugar_se_ignoran
    p = pair
    p.ht.offer(0)
    p.gt.offer(0)
    p.pump
    p.gs.send_message(T::ACCEPT, "trade" => p.gm.trade_id, "mine" => "00", "theirs" => "11")
    p.gs.send_message(T::COMMIT, "trade" => p.gm.trade_id, "step" => T::PREPARED)
    p.hs.send_message(T::COMMIT, "trade" => p.hm.trade_id, "step" => T::GO)
    p.pump
    assert(!p.hm.accepted_by_peer?)
    assert(!p.hm.peer_prepared?)
    assert(!p.gm.go?)
    assert(@logs.any? { |l| l.include?("ACCEPT de otra pareja") })
    assert(@logs.any? { |l| l.include?("fuera de lugar") })
    assert(p.hs.connected? && p.gs.connected?)
  end

  # --- cancelaciones en cada fase -----------------------------------------------

  def test_cancelar_antes_de_ofertar_tras_ofertar_y_tras_aceptar
    [:antes, :ofertas, :aceptado].each do |fase|
      p = pair
      p.ht.offer(0) unless fase == :antes
      p.gt.offer(0) unless fase == :antes
      p.pump
      if fase == :aceptado
        p.hm.accept
        p.pump
      end
      p.gm.cancel("Luis se lo ha pensado mejor")
      p.pump
      assert_include(p.hm.cancel_reason.to_s, "Luis se lo ha pensado mejor") unless fase == :antes
      assert(!p.hm.committing? && !p.gm.committing?)
      assert(!p.hm.remote_offer?, "fase #{fase}: Ana sigue con la oferta de Luis")
      assert_conserved(p, false)
      assert_journals_empty(p)
      assert_equal(0, p.host_game.saves + p.guest_game.saves)
    end
  end

  def test_cancel_de_una_oferta_anterior_no_anula_la_nueva
    p = pair
    p.ht.offer(0)
    p.gt.offer(0)
    p.pump
    viejo = p.gm.local[:nonce]
    p.gt.offer(1)
    p.gs.send_message(T::CANCEL, "nonce" => viejo, "reason" => "viejo")
    p.pump
    assert(p.hm.remote_offer?)
    assert_nil(p.hm.cancel_reason)
  end

  def test_anfitrion_cancela_tras_preparado_y_el_invitado_anula_su_diario
    p = pair
    negotiate(p)
    trade = p.gm.trade_id
    p.gt.guest_prepare!
    p.hm.cancel("Ana cancelo") # antes de procesar el PREPARADO
    p.pump
    assert_equal(trade, p.gm.aborted_trade)
    p.gt.guest_abort!(p.gm.aborted_trade)
    assert_journals_empty(p)
    assert_equal(T::S_VOID, p.gj.state_of(trade))
    assert(!p.hm.peer_prepared?, "el PREPARADO tras cancelar no debe contar")
    assert_conserved(p, false)
  end

  def test_si_el_anfitrion_no_puede_guardar_se_deshace_y_se_cancela
    p = pair
    negotiate(p)
    trade = p.hm.trade_id
    p.gt.guest_prepare!
    p.pump
    p.host_game.fail_save = true
    assert_nil(p.ht.host_decide!)
    assert_equal(PBSpecies::PIKACHU, p.host_game.party[0].species, "no se deshizo")
    p.pump
    assert(!p.gm.go?)
    assert_include(p.gm.cancel_reason, "no se pudo guardar")
    p.gt.guest_abort!(p.gm.aborted_trade)
    assert_journals_empty(p)
    assert_equal(T::S_VOID, p.hj.state_of(trade))
    assert_conserved(p, false)
  end

  def test_si_el_invitado_no_puede_guardar_queda_pendiente_y_se_resuelve
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.ht.host_decide!; p.pump
    p.guest_game.fail_save = true
    got, saved = p.gt.guest_finish!
    assert_equal(false, saved)
    assert_equal(1, p.gj.pending.size, "el diario debe seguir")
    p.pump
    assert(!p.hm.peer_done?)
    # Luis cierra el juego sin guardar; la proxima vez se arregla solo.
    p.guest_game.crash!
    p.guest_game.fail_save = false
    p.drop!
    p.connect
    notes = p.recover!
    assert(notes.any? { |n| n.include?("Se completo el intercambio pendiente con Ana") }, notes.inspect)
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  # --- caidas en cada punto del commit + juego cerrado --------------------------

  def test_caida_antes_del_preparado_no_cambia_nada
    p = pair
    negotiate(p)
    p.drop!
    assert(!p.hs.connected?)
    p.connect
    p.recover!
    assert_conserved(p, false)
    assert_journals_empty(p)
  end

  def test_preparado_perdido_el_anfitrion_no_decide_y_se_anula_al_reconectar
    p = pair
    negotiate(p)
    p.cut!
    p.gt.guest_prepare! # no llega
    p.drop!
    assert_equal(1, p.gj.pending.size)
    p.guest_game.crash!
    p.connect
    notes = p.recover!
    assert(notes.any? { |n| n.include?("no se llego a hacer") }, notes.inspect)
    assert_conserved(p, false)
    assert_journals_empty(p)
  end

  def test_adelante_perdido_se_completa_al_reconectar
    p = pair
    negotiate(p)
    p.gt.guest_prepare!
    p.pump
    p.cut!
    assert(p.ht.host_decide!) # Ana guarda; su ADELANTE se pierde
    p.drop!
    # Ahora mismo Ana ya tiene a Machoke y Luis aun tiene a Machoke y a
    # Pikachu sin recibir: es el caso limite, pendiente en los diarios.
    assert_equal(T::S_SAVED, p.hj.pending[0]["state"])
    assert_equal(T::S_PREPARED, p.gj.pending[0]["state"])
    p.guest_game.crash!
    p.connect
    notes = p.recover!
    assert(notes.any? { |n| n.include?("Se completo") }, notes.inspect)
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  # Mientras no se resuelva el pendiente, el Pokemon ya comprometido (que el
  # anfitrion ya tiene) no se puede volver a ofrecer: saldria duplicado.
  def test_pokemon_comprometido_en_un_pendiente_no_se_vuelve_a_ofrecer
    p = pair
    negotiate(p)
    p.gt.guest_prepare!
    p.pump
    p.cut!
    assert(p.ht.host_decide!)
    p.drop!
    p.connect
    assert_include(p.gt.offer_problem(0).to_s, "intercambio pendiente con Ana")
    assert_include(p.gt.offer(0).to_s, "intercambio pendiente con Ana")
    assert(!p.gm.local, "no debe salir ninguna oferta")
    assert_nil(p.gt.offer_problem(1))
    assert_nil(p.ht.offer_problem(0)) # el recibido ya es de Ana
    # Con otra partida el diario no cuenta.
    p.guest_game.instance_variable_set(:@slot_number, 7)
    assert_nil(p.gt.offer_problem(0))
    p.guest_game.instance_variable_set(:@slot_number, 0)
    p.recover!
    assert_nil(p.gt.offer_problem(0))
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  def test_anfitrion_cierra_el_juego_tras_decidir_sin_guardar
    p = pair
    negotiate(p)
    p.gt.guest_prepare!
    p.pump
    p.cut!
    # host_decide! a medias: diario "decidido" y aplicado en memoria, y el
    # juego se cierra antes de pbSave.
    data = p.ht.entry(T::S_DECIDED)
    p.hj.write(data)
    p.ht.apply(data)
    p.host_game.crash!
    p.drop!
    assert_equal(PBSpecies::PIKACHU, p.host_game.party[0].species)
    p.connect
    p.recover!
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  def test_invitado_cierra_el_juego_tras_recibir_adelante_sin_guardar
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.ht.host_decide!; p.pump
    assert(p.gm.go?)
    data = p.gj.find(p.gm.trade_id)
    p.gt.apply(data) # aplicado en memoria...
    p.guest_game.crash! # ...y el juego se cierra antes de guardar
    p.drop!
    p.connect
    p.recover!
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  def test_hecho_perdido_el_anfitrion_cierra_al_reconectar
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.ht.host_decide!; p.pump
    p.cut!
    p.gt.guest_finish! # guarda y su HECHO se pierde
    p.drop!
    assert_equal(1, p.hj.pending.size)
    assert_equal(0, p.gj.pending.size)
    p.connect
    notes = p.recover!
    assert(notes.any? { |n| n.include?("terminado") }, notes.inspect)
    assert_conserved(p, true)
    assert_journals_empty(p)
  end

  def test_aplicar_dos_veces_no_duplica
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.ht.host_decide!; p.pump
    data = p.gj.find(p.gm.trade_id)
    p.gt.apply(data)
    p.gt.apply(data)
    p.gt.apply(data)
    ids = p.guest_game.identities
    assert_equal(1, ids.select { |x| x == @ana_id }.size)
    assert_equal(0, ids.select { |x| x == @luis_id }.size)
    assert_equal(2, p.guest_game.party.size)
  end

  def test_si_el_dado_se_movio_al_pc_o_se_libero_se_aplica_igual
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.cut!
    p.ht.host_decide!
    p.drop!
    # Mientras tanto Luis movio su Machoke al PC (y guardo).
    machoke = p.guest_game.party.delete_at(0)
    p.guest_game.boxes[1][7] = machoke
    p.guest_game.save!
    p.connect
    p.recover!
    assert_equal(Codec.identity(p.guest_game.boxes[1][7]), @ana_id, "Pikachu va donde estaba Machoke")
    assert_conserved(p, true)
    # Otro caso: lo libero. El recibido entra en el equipo.
    setup
    p = pair
    negotiate(p)
    p.gt.guest_prepare!; p.pump
    p.cut!
    p.ht.host_decide!
    p.drop!
    p.guest_game.party.delete_at(0)
    p.guest_game.save!
    p.connect
    p.recover!
    assert(p.guest_game.identities.include?(@ana_id))
    assert_journals_empty(p)
  end

  def test_pendiente_no_se_toca_con_otro_jugador_ni_con_otra_partida
    p = pair
    negotiate(p)
    p.cut!
    p.gt.guest_prepare!
    p.drop!
    # Luis se conecta con otra persona: su diario sigue pendiente.
    otra = FakeTradeGame.new("Eva", 3333, [PokeBattle_Pokemon.new(PBSpecies::RAICHU, 20, "Eva", 3333),
                                           PokeBattle_Pokemon.new(PBSpecies::BULBASAUR, 5, "Eva", 3333)])
    q = TradePair.new(otra, p.guest_game, [trade_tmpdir("eva"), @dirs[1]], @logs)
    q.recover!
    assert_equal(1, p.gj.pending.size)
    # Con Ana pero en otra ranura de guardado: tampoco.
    p.guest_game.slot_number = 2
    p.connect
    p.recover!
    assert_equal(1, p.gj.pending.size)
    p.guest_game.slot_number = 0
    p.drop!
    p.connect
    p.recover!
    assert_journals_empty(p)
    assert_conserved(p, false)
  end

  # --- diario -------------------------------------------------------------------

  def test_diario_ida_y_vuelta_y_archivos_rotos
    j = T::Journal.new(@dirs[0], proc { |l| @logs << l })
    entry = { "version" => 1, "trade" => "0123456789abcdef-fedcba9876543210", "role" => "guest",
              "state" => T::S_PREPARED, "peer_id" => 5, "peer_name" => "Íñigo", "me_id" => 6,
              "me_name" => "Ana", "save_slot" => 3, "slot" => 2, "given_id" => "a-b-c",
              "given" => "\x00\x01PZK", "received_id" => "d-e-f", "received" => "\xff\xfe", "time" => 99 }
    j.write(entry)
    back = j.find(entry["trade"])
    entry.each { |k, v| assert_equal(P2P::Protocol.binary(v.to_s), P2P::Protocol.binary(back[k].to_s), k) }
    assert_equal(1, j.pending.size)
    File.open(File.join(@dirs[0], "pendiente-roto.txt"), "wb") { |f| f.write("trade=../../x\n") }
    assert_equal(1, j.pending.size)
    assert(@logs.any? { |l| l.include?("ilegible") })
    assert_nil(j.find("../../etc"))
    j.finish(entry["trade"], "ok")
    assert_equal(T::S_DONE, j.state_of(entry["trade"]))
    assert_equal(T::S_UNKNOWN, j.state_of("1111111111111111-2222222222222222"))
  end

  # Cierre del juego entre File.delete y File.rename: solo queda el .tmp.
  def test_diario_sobrevive_a_un_cierre_a_mitad_de_escribir
    j = T::Journal.new(@dirs[0])
    trade = "0123456789abcdef-fedcba9876543210"
    entry = { "version" => 1, "trade" => trade, "role" => "host", "state" => T::S_DECIDED,
              "peer_id" => 5, "peer_name" => "Luis", "me_id" => 6, "me_name" => "Ana",
              "save_slot" => 0, "slot" => 0, "given_id" => "a", "given" => "x",
              "received_id" => "b", "received" => "y", "time" => 1 }
    j.write(entry)
    File.rename(j.path(trade), j.path(trade) + ".tmp")
    assert_equal(T::S_DECIDED, j.find(trade)["state"])
    assert_equal([trade], j.pending.map { |e| e["trade"] })
    j.update(trade, T::S_SAVED)
    assert_equal(T::S_SAVED, j.find(trade)["state"])
    assert_equal(1, j.pending.size, "no debe contar dos veces el mismo")
    File.open(j.path(trade) + ".tmp", "wb") { |f| f.write("basura") }
    assert_equal(T::S_SAVED, j.find(trade)["state"], "manda el definitivo")
    j.finish(trade, "ok")
    assert_equal([], j.pending)
    assert(!File.exist?(j.path(trade) + ".tmp"))
  end

  def test_describe_para_la_pantalla_de_revision
    pkmn = fake_full_pokemon
    text = T.describe(pkmn)
    assert_include(text, "Pikachu Nv. 42 \"Chispa\"")
    assert_include(text, "EO Ana (ID #{sprintf('%05d', 0xDEADBEEF & 0xFFFF)})")
    assert_include(text, "lleva Objeto#{PBItems::LEFTOVERS}")
    assert_include(text, "Mov.: Movimiento33")
    pkmn.name = "Mal\\c[2]nombre"
    assert(!T.describe(pkmn).include?("\\"), "las barras invertidas son codigos de pbMessage")
  end

  def test_sin_marshal_ni_hilos
    ["src/p2p/trade.rb", "src/p2p/trade_ui.rb"].each do |file|
      source = File.read(File.join($P2P_ROOT, file))
      assert_equal(nil, source[/Thread|Marshal\.(load|dump)|require_relative|JSON\.|\beval\b/], file)
    end
  end
end
