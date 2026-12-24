# -*- coding: utf-8 -*-
# Flujo del intercambio (src/p2p/trade_ui.rb) de principio a fin con
# pantallas falsas (FakeTradeUi) y el otro jugador automatico (AutoPeer),
# y la integracion con el menu Online (MenuModel + menu_tick).
require File.join(File.dirname(__FILE__), "fake_trade")

class TestTradeFlow < TinyTest::Case
  Codec = P2P::PokemonCodec
  T = P2P::Trade

  def setup
    Codec::GameData.reset
    T.reset!
    @dirs = [trade_tmpdir("fa"), trade_tmpdir("fb")]
    @logs = []
  end

  def teardown
    T.reset!
    @dirs.each { |dir| FileUtils.rm_rf(dir) }
  end

  def games
    ana = FakeTradeGame.new("Ana", 1111, [PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 30, "Ana", 1111),
                                          PokeBattle_Pokemon.new(PBSpecies::BULBASAUR, 12, "Ana", 1111)])
    luis = FakeTradeGame.new("Luis", 2222, [PokeBattle_Pokemon.new(PBSpecies::MACHOKE, 35, "Luis", 2222),
                                            PokeBattle_Pokemon.new(PBSpecies::KADABRA, 33, "Luis", 2222)])
    [ana, luis]
  end

  # Prepara el flujo de un lado (:host = Ana, :guest = Luis) contra el otro
  # automatico. Devuelve [flow, ui, peer, pair].
  def setup_flow(side, ui_opts = {}, peer_opts = {})
    ana, luis = games
    @pair = p = TradePair.new(ana, luis, @dirs, @logs)
    if side == :host
      mine, theirs = [p.hm, p.hj, p.hs, ana], [p.gm, p.gt]
    else
      mine, theirs = [p.gm, p.gj, p.gs, luis], [p.hm, p.ht]
    end
    machine, journal, session, game = mine
    T.instance_variable_set(:@machine, machine)
    peer = AutoPeer.new(theirs[0], theirs[1], peer_opts)
    ui = FakeTradeUi.new(ui_opts)
    ui.pump = proc { p.gs.update; p.hs.update; peer.step }
    runtime = TradeRuntime.new(session, proc { |l| @logs << "local #{l}" })
    @game = game
    flow = T::Flow.new(runtime, ui, game, :journal => journal)
    [flow, ui, peer, p]
  end

  def settle(p, peer, times = 10)
    times.times { p.gs.update; p.hs.update; peer.step }
  end

  def test_invitado_completo_con_animacion
    flow, ui, peer, p = setup_flow(:guest)
    text = flow.run
    assert_equal("Intercambio completado con Ana. Partida guardada.", text)
    settle(p, peer)
    assert_equal(PBSpecies::PIKACHU, p.guest_game.party[0].species)
    assert_equal("Ana", p.guest_game.party[0].ot)
    assert_equal(PBSpecies::MACHOKE, p.host_game.party[0].species)
    assert_equal([[PBSpecies::MACHOKE, PBSpecies::PIKACHU, "Ana"]], ui.animations)
    assert_equal(1, ui.reviews_shown.size)
    assert_include(ui.reviews_shown[0][0], "Pikachu Nv. 30")
    assert_equal([], p.gj.pending)
    assert_equal([], p.hj.pending)
  end

  def test_anfitrion_completo
    flow, ui, peer, p = setup_flow(:host)
    text = flow.run
    assert_equal("Intercambio completado con Luis. Partida guardada.", text)
    assert_equal(PBSpecies::MACHOKE, p.host_game.party[0].species)
    assert_equal(PBSpecies::PIKACHU, p.guest_game.party[0].species)
    assert_equal([], p.hj.pending)
    assert_equal(1, p.host_game.saves)
  end

  def test_evolucion_por_intercambio_registra_y_guarda_otra_vez
    flow, ui, peer, p = setup_flow(:host, :evolve_to => PBSpecies::MACHAMP)
    flow.run
    assert_equal(PBSpecies::MACHAMP, p.host_game.party[0].species)
    assert_equal(2, p.host_game.saves, "debe guardar tras evolucionar")
    assert(p.host_game.registered.include?(PBSpecies::MACHAMP))
    assert(@logs.any? { |l| l.include?("evoluciona por intercambio") })
  end

  def test_b_mientras_espera_la_oferta_cancela_y_avisa
    flow, ui, peer, p = setup_flow(:host, { :on_wait => proc { |text, i| i == 2 ? :cancel : nil } },
                                   { :stop_at => :all })
    assert_equal("Intercambio cancelado.", flow.run)
    settle(p, peer)
    assert_include(p.gm.cancel_reason.to_s, "Ana cancelo el intercambio")
    assert_equal(0, p.host_game.saves)
  end

  def test_el_otro_cancela_mientras_espero_que_acepte
    canceled = false
    on_wait = proc do |text, i|
      if text.include?("acepte") && i == 2 && !canceled
        canceled = true
        @pair.hm.cancel("no me convence")
      end
      nil
    end
    flow, ui, peer, p = setup_flow(:guest, { :on_wait => on_wait }, { :accept => false })
    assert_equal("Intercambio cancelado.", flow.run)
    assert(ui.messages.any? { |m| m.include?("Ana cancelo: no me convence") }, ui.messages.inspect)
    assert_equal(PBSpecies::MACHOKE, p.guest_game.party[0].species)
  end

  # Lo que dice el otro mientras miro mi equipo se borraba al ofrecer y me
  # quedaba esperando sin saber por que.
  def test_el_otro_cancela_mientras_elijo_y_veo_el_motivo
    flow, ui, peer, p = setup_flow(:guest,
      { :on_wait => proc { |text, i| i == 2 ? :cancel : nil } }, { :stop_at => :all })
    p.ht.offer(0)
    ui.instance_variable_set(:@al_elegir, proc { settle(p, peer, 2); p.hm.cancel("tengo que irme"); settle(p, peer, 2) })
    def ui.choose_pokemon(*args)
      @al_elegir.call
      super
    end
    assert_equal("Intercambio cancelado.", flow.run)
    assert_equal(1, ui.messages.select { |m| m.include?("Ana cancelo: tengo que irme") }.size,
                 ui.messages.inspect)
  end

  def test_rechazar_en_la_revision_avisa_al_otro
    flow, ui, peer, p = setup_flow(:guest, :reviews => [:cancel])
    assert_equal("Intercambio cancelado.", flow.run)
    settle(p, peer)
    assert_include(p.hm.cancel_reason.to_s, "Luis rechazo la oferta")
  end

  def test_cambiar_mi_pokemon_y_luego_aceptar
    flow, ui, peer, p = setup_flow(:guest, :choices => [0, 1], :reviews => [:change, :accept])
    assert_include(flow.run, "completado")
    settle(p, peer)
    assert_equal(PBSpecies::KADABRA, p.host_game.party[0].species)
    assert_equal(PBSpecies::MACHOKE, p.guest_game.party[0].species)
    assert_equal(PBSpecies::PIKACHU, p.guest_game.party[1].species)
  end

  def test_hueco_no_valido_explica_y_deja_elegir_otro
    flow, ui, peer, p = setup_flow(:guest, :choices => [0, 1, 2])
    @game.party[0].eggsteps = 300
    @game.party << PokeBattle_Pokemon.new(PBSpecies::RAICHU, 40, "Luis", 2222)
    assert_include(flow.run, "completado")
    assert(ui.messages.any? { |m| m.include?("No puedes intercambiar este Pokemon: los huevos") })
    assert_nil(ui.problem_for(1))
    assert_include(ui.problem_for(0), "huevos")
    assert_equal(PBSpecies::PIKACHU, p.guest_game.party[1].species)
  end

  def test_elegir_nada_cancela
    flow, ui, peer, p = setup_flow(:host, { :choices => [nil] }, { :offer_first => true })
    settle(p, peer, 2) # la oferta de Luis ya ha llegado
    assert_equal("Intercambio cancelado.", flow.run)
    settle(p, peer)
    assert_include(p.gm.cancel_reason.to_s, "Ana no eligio ningun Pokemon")
  end

  def test_sin_conexion
    runtime = TradeRuntime.new(nil, proc { |l| })
    ui = FakeTradeUi.new
    text = T::Flow.new(runtime, ui, games[0]).run
    assert_include(text, "tienes que estar conectado")
  end

  def test_caida_tras_preparado_queda_pendiente_y_se_anula_al_volver
    dropped = false
    on_wait = proc do |text, i|
      if text.include?("Cerrando") && i == 3 && !dropped
        dropped = true
        @pair.drop!
      end
      nil
    end
    flow, ui, peer, p = setup_flow(:guest, { :on_wait => on_wait }, { :stop_at => :decide })
    assert_equal("Intercambio pendiente con Ana.", flow.run)
    assert(ui.messages.any? { |m| m.include?("queda pendiente") })
    assert_equal(1, p.gj.pending.size)
    p.connect
    notes = p.recover!
    assert(notes.any? { |n| n.include?("no se llego a hacer") }, notes.inspect)
    assert_equal([], p.gj.pending)
    assert_equal(PBSpecies::MACHOKE, p.guest_game.party[0].species)
  end

  # Al abrir Intercambiar justo despues de reconectar, primero se cierra el
  # pendiente y despues se elige: el Pokemon comprometido no vuelve a salir.
  def test_abrir_intercambiar_con_un_pendiente_lo_termina_antes_de_elegir
    ana, luis = games
    p = TradePair.new(ana, luis, @dirs, @logs)
    p.ht.offer(0); p.gt.offer(0); p.pump
    p.hm.accept; p.gm.accept; p.pump
    p.gt.guest_prepare!
    p.pump
    p.cut!
    assert(p.ht.host_decide!)
    p.drop!
    p.connect
    T.instance_variable_set(:@machine, p.gm)
    elegido = nil
    ui = FakeTradeUi.new({})
    ui.pump = proc { p.gs.update; p.hs.update; p.hm.update }
    (class << ui; self; end).send(:define_method, :choose_pokemon) do |party, problem|
      elegido = party[0].species
      nil
    end
    runtime = TradeRuntime.new(p.gs, proc { |l| @logs << l })
    T::Flow.new(runtime, ui, luis, :journal => p.gj).run
    assert_equal(PBSpecies::PIKACHU, elegido)
    assert(ui.messages.any? { |m| m.include?("Se completo el intercambio pendiente") }, ui.messages.inspect)
    assert_equal([], p.gj.pending)
  end

  def test_anfitrion_sin_hecho_termina_y_queda_pendiente_hasta_reconectar
    flow, ui, peer, p = setup_flow(:host, {}, { :stop_at => :finish })
    text = flow.run
    assert_include(text, "Falta que Luis confirme")
    assert_equal(1, p.hj.pending.size)
    assert_equal(T::S_SAVED, p.hj.pending[0]["state"])
    # Luis no llego a aplicar (se quedo en "preparado"): al reconectar se
    # completa en su lado y Ana cierra.
    p.drop!
    p.connect
    p.recover!
    assert_equal([], p.hj.pending)
    assert_equal([], p.gj.pending)
    assert_equal(PBSpecies::PIKACHU, p.guest_game.party[0].species)
  end

  def test_error_inesperado_se_explica_y_no_rompe_el_menu
    flow, ui, peer, p = setup_flow(:host)
    def ui.review(*args)
      raise NoMethodError, "algo del juego"
    end
    text = flow.run
    assert_include(text, "Error en el intercambio")
    assert(@logs.any? { |l| l.include?("ERROR en el intercambio") })
    settle(p, peer)
    assert_include(p.gm.cancel_reason.to_s, "error en el juego de Ana")
  end

  # --- menu Online -------------------------------------------------------------

  def test_menu_tiene_intercambiar_y_llama_al_flujo
    assert_equal(["Combatir", "Intercambiar", "Salir"], P2P::MenuModel::COMMANDS)
    llamado = []
    sesion = Object.new
    def sesion.connected?; true; end
    runtime = Object.new
    def runtime.session; @sesion; end
    def runtime.sesion=(s); @sesion = s; end
    def runtime.leave; true; end
    runtime.sesion = sesion
    model = P2P::MenuModel.new(runtime, :trade => proc { llamado << 1; "hecho!" })
    assert_equal("hecho!", model.choose(P2P::MenuModel::COMMANDS.index("Intercambiar")))
    assert_equal([1], llamado)
    assert_equal(:exit, model.choose(P2P::MenuModel::COMMANDS.index("Salir")))
    # Sin sesion conectada, Intercambiar explica como conectar en vez de fallar.
    sin = P2P::MenuModel.new(Object.new)
    assert_include(sin.choose(P2P::MenuModel::COMMANDS.index("Intercambiar")), "conectate")
  end

  def test_menu_tick_reconcilia_y_avisa_de_ofertas
    ana, luis = games
    p = TradePair.new(ana, luis, @dirs, @logs)
    # Pendiente: Luis preparo y se cayo la conexion antes de que Ana lo viera.
    p.gt.offer(0); p.ht.offer(0); p.pump
    p.hm.accept; p.gm.accept; p.pump
    p.cut!
    p.gt.guest_prepare!
    p.drop!
    p.connect
    T.reset!
    T.instance_variable_set(:@machine, p.gm)
    runtime = TradeRuntime.new(p.gs, proc { |l| @logs << l })
    shown = []
    10.times do
      p.hs.update
      p.hm.update
      p.ht.recover_step!
      p.gs.update
      T.menu_tick(runtime, luis, proc { |t| shown << t })
    end
    assert(shown.any? { |t| t.include?("no se llego a hacer") }, shown.inspect)
    assert_equal([], p.gj.pending)
    # Oferta de Ana con Luis en el menu: un aviso, una sola vez.
    p.ht.offer(1)
    3.times { p.hs.update; p.gs.update; T.menu_tick(runtime, luis, proc { |t| shown << t }) }
    avisos = shown.select { |t| t.include?("te ofrece a Bulbasaur") }
    assert_equal(1, avisos.size, shown.inspect)
  end

  def test_menu_tick_sin_sesion_o_con_runtime_raro_no_falla
    T.menu_tick(TradeRuntime.new(nil, nil), games[0], proc { |t| raise "no" })
    T.menu_tick(Object.new, games[0], proc { |t| raise "no" })
  end
end
