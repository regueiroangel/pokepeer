# Tests del modo aleatorio del combate (src/p2p/random_team.rb, la regla
# team=random de src/p2p/battle.rb y lo que toca battle_engine.rb). Los datos
# del juego son el doble de test/fake_random.rb; la prueba con las funciones
# del juego simuladas esta en battle_game_probe.rb y la del juego real en
# tools/ingame_random_test.rb.
require File.join(File.dirname(__FILE__), "test_battle")
require File.join(File.dirname(__FILE__), "fake_random")

module RandomTestHelpers
  def assert_raises(klass)
    begin
      yield
    rescue klass => error
      return error
    end
    raise "se esperaba #{klass}"
  end

  def data
    @data ||= FakeRandom::Data.new
  end

  def pkmn(species, moves, item = 0)
    FakeRandom::Pkmn.new(data, species, moves, item)
  end

  def rng(seed = 1)
    P2P::BattleRng.new(seed)
  end

  def move_ids(p)
    P2P::RandomTeam.move_ids(p)
  end
end

# --- 1. Movimientos -----------------------------------------------------------

class TestRandomMoves < TinyTest::Case
  include RandomTestHelpers

  def ok?(ids, types, relaxed = false)
    P2P::RandomTeam.moveset_ok?(ids, types, data, relaxed)
  end

  def test_set_bueno_con_ataque_de_su_tipo
    assert(ok?([1, 11, 20, 21], [1]), "Lanzallamas + A Bocajarro + 2 de estado vale")
    assert(ok?([1, 2, 11, 21], [1]), "fuego especial y fuego fisico no son redundantes")
  end

  def test_rechaza_lo_inutil_y_el_relleno
    assert(!ok?([1, 11, 100, 21], [1]), "Salpicadura")
    assert(!ok?([1, 11, 101, 21], [1]), "Grunido")
    assert(!ok?([1, 11, 8, 21], [1]), "Placaje: ataque flojo sin efecto")
    assert(ok?([1, 11, 9, 21], [1]), "Ataque Rapido tiene prioridad: vale")
  end

  def test_exige_dos_ataques_uno_de_su_tipo_y_sin_redundancia
    assert(!ok?([1, 20, 21, 22], [1]), "un solo ataque")
    assert(!ok?([3, 11, 20, 21], [1]), "sin ataque de su tipo (fuego)")
    assert(!ok?([1, 14, 20, 21], [1]), "Lanzallamas y Llamarada: mismo tipo y categoria")
    assert(ok?([1, 20, 21, 22], [1], true), "relajado: basta un ataque")
    assert(!ok?([100, 20, 21, 22], [1], true), "relajado sigue sin admitir lo inutil")
  end

  def test_rehace_el_set_malo_con_la_lista_legal
    p = pkmn(1, [8, 100, 101, 20])
    assert(P2P::RandomTeam.fix_moves(p, data, rng(5)), "debia rehacerse")
    ids = move_ids(p)
    assert(ok?(ids, [1]), "set rehecho no valido: #{ids.inspect}")
    assert(ids.all? { |id| data.legal_moves(1).include?(id) }, "solo movimientos que puede aprender")
    # Mismo PRNG, mismo set.
    q = pkmn(1, [8, 100, 101, 20])
    P2P::RandomTeam.fix_moves(q, data, rng(5))
    assert_equal(ids, move_ids(q))
  end

  def test_set_bueno_del_generador_se_respeta
    p = pkmn(1, [1, 11, 20, 21])
    assert(P2P::RandomTeam.fix_moves(p, data, rng))
    assert_equal([1, 11, 20, 21], move_ids(p))
  end

  def test_especie_sin_ataques_se_queda_como_esta
    p = pkmn(14, [20])
    assert(P2P::RandomTeam.fix_moves(p, data, rng), "Copion (como Ditto) no tiene ataques que elegir")
    assert_equal([20], move_ids(p))
  end
end

# --- 2. Objetos ---------------------------------------------------------------

class TestRandomItems < TinyTest::Case
  include RandomTestHelpers
  I = FakeRandom::ITEMS

  def fix(p, team = [])
    P2P::RandomTeam.fix_item(p, team, data, rng(3))
    p.item
  end

  def test_eleccion_solo_con_cuatro_ataques
    p = pkmn(1, [1, 11, 20, 21], I[:CHOICESCARF])
    item = fix(p)
    assert(![I[:CHOICESCARF], I[:CHOICEBAND], I[:CHOICESPECS], I[:ASSAULTVEST]].include?(item),
           "Eleccion con movimientos de estado: #{item}")
    assert(item > 0, "debe llevar un objeto de reserva")
    p = pkmn(1, [1, 2, 11, 10], I[:CHOICESCARF])
    assert_equal(I[:CHOICESCARF], fix(p), "con 4 ataques se queda")
  end

  def test_cinta_y_gafas_segun_la_categoria
    p = pkmn(18, [3, 12, 1, 7], I[:CHOICEBAND])
    assert_equal(I[:CHOICESPECS], fix(p), "4 especiales: Gafas, no Cinta")
    p = pkmn(5, [11, 10, 2, 13], I[:CHOICESPECS])
    assert_equal(I[:CHOICEBAND], fix(p), "4 fisicos: Cinta, no Gafas")
  end

  def test_llamasfera_solo_con_habilidad_o_imagen
    p = pkmn(5, [11, 10, 20, 21], I[:FLAMEORB])
    p.setAbility(1)   # Intimidacion
    assert(fix(p) != I[:FLAMEORB], "Llamasfera sin Agallas ni Imagen")
    p = pkmn(5, [11, 10, 20, 21], I[:FLAMEORB])
    p.setAbility(0)   # Agallas
    assert_equal(I[:FLAMEORB], fix(p))
    p = pkmn(5, [11, 102, 20, 21], I[:FLAMEORB])
    p.setAbility(1)
    assert_equal(I[:FLAMEORB], fix(p), "con Imagen vale")
  end

  def test_panuelo_seda_roca_calor_y_lodo_negro
    assert(fix(pkmn(2, [3, 4, 21, 22], I[:SILKSCARF])) != I[:SILKSCARF], "sin ataques Normal")
    assert_equal(I[:SILKSCARF], fix(pkmn(6, [10, 11, 20, 21], I[:SILKSCARF])))
    assert(fix(pkmn(1, [1, 11, 20, 21], I[:HEATROCK])) != I[:HEATROCK], "sin Dia Soleado")
    assert_equal(I[:HEATROCK], fix(pkmn(1, [1, 11, 104, 21], I[:HEATROCK])))
    assert(fix(pkmn(1, [1, 11, 20, 21], I[:BLACKSLUDGE])) != I[:BLACKSLUDGE], "no es Veneno")
    assert_equal(I[:BLACKSLUDGE], fix(pkmn(3, [5, 7, 20, 21], I[:BLACKSLUDGE])))
  end

  def test_objeto_repetido_en_el_equipo_se_cambia
    otro = pkmn(2, [3, 4, 21, 22], I[:LEFTOVERS])
    p = pkmn(1, [1, 11, 20, 21], I[:LEFTOVERS])
    item = fix(p, [otro])
    assert(item > 0 && item != I[:LEFTOVERS], "Restos repetidos: #{item}")
  end
end

# --- 3. Equilibrio y habilidad -----------------------------------------------

class TestRandomBalance < TinyTest::Case
  include RandomTestHelpers

  def test_habilidad_sin_ausente_y_a_veces_la_oculta
    vistas = {}
    40.times do |seed|
      p = pkmn(1, [1, 11, 20, 21])
      P2P::RandomTeam.choose_ability(p, data, rng(seed + 1))
      vistas[p.abilityflag] = true
    end
    assert(vistas[0] && vistas[2], "deben salir la normal y la oculta: #{vistas.keys.inspect}")
    p = pkmn(6, [10, 11, 20, 21])
    P2P::RandomTeam.choose_ability(p, data, rng)
    assert_equal(90, p.ability, "si solo tiene Ausente, se queda con ella")
  end

  def test_como_mucho_un_legendario_y_una_mega_por_equipo
    12.times do |seed|
      pair = FakeRandom.pair(seed + 100)
      [pair[:host], pair[:guest]].each do |team|
        legends = team.select { |p| data.legendary?(p.species) }.size
        megas = team.select { |p| P2P::RandomTeam.mega?(p, data) }.size
        assert(legends <= 1, "#{legends} legendarios (semilla #{seed + 100})")
        assert(megas <= 1, "#{megas} megas (semilla #{seed + 100})")
        assert_equal(6, team.map { |p| p.species }.uniq.size)
        assert(team.all? { |p| data.fully_evolved?(p.species) }, "solo ultimas evoluciones")
        items = team.map { |p| p.item }.select { |i| i > 0 }
        assert_equal(items.size, items.uniq.size, "objetos repetidos")
      end
    end
  end

  def test_equipos_emparejados_por_estadisticas_base
    difs = []
    10.times do |seed|
      pair = FakeRandom.pair(seed + 7)
      6.times do |i|
        difs << (data.bst(pair[:host][i].species) - data.bst(pair[:guest][i].species)).abs
      end
    end
    within = difs.select { |d| d <= P2P::RandomTeam::BST_MARGIN }.size
    assert(within * 10 >= difs.size * 8, "la mayoria de huecos deben ir parejos: #{difs.inspect}")
    assert(difs.max <= 400)
  end
end

# --- 4. Lo deciden los dos juegos a la vez ------------------------------------

class TestRandomDeterminism < TinyTest::Case
  include RandomTestHelpers

  def test_misma_semilla_mismos_equipos_y_otra_semilla_otros
    a = FakeRandom.pair(424242)
    b = FakeRandom.pair(424242)
    assert_equal(a[:host_blob], b[:host_blob], "mismo equipo del anfitrion")
    assert_equal(a[:guest_blob], b[:guest_blob], "mismo equipo del invitado")
    c = FakeRandom.pair(424243)
    assert(c[:host_blob] != a[:host_blob] || c[:guest_blob] != a[:guest_blob], "otra semilla, otros equipos")
  end

  def test_el_rand_del_juego_sale_del_prng_y_vuelve
    visto = nil
    P2P::RandomTeam.with_rng(P2P::BattleRng.new(9)) { visto = [rand(1000), rand(1000)] }
    esperado = P2P::BattleRng.new(9)
    assert_equal([esperado.rand(1000), esperado.rand(1000)], visto)
    assert_nil(P2P::RandomTeam.active_rng, "fuera del bloque, rand normal")
  end

  def test_lo_que_dibuja_el_tick_no_cambia_los_equipos
    base = FakeRandom.pair(777)
    ruido = 0
    otro = FakeRandom.pair(777, :tick => proc { |h, t| (h % 3).times { ruido += rand(10) } })
    assert_equal(base[:host_blob], otro[:host_blob], "el tick toco el PRNG compartido")
    assert_equal(base[:guest_blob], otro[:guest_blob])
  end

  def test_dueno_de_cada_lado_y_datos_del_pc_fijados
    pair = FakeRandom.pair(31337)
    pair[:host].each do |p|
      assert_equal(11, p.instance_variable_get("@trainerID"))
      assert_equal("Rojo", p.instance_variable_get("@ot"))
      assert_nil(p.instance_variable_get("@timeReceived"))
      assert_equal(0, p.instance_variable_get("@obtainMap"))
    end
    pair[:guest].each do |p|
      assert_equal(22, p.instance_variable_get("@trainerID"))
      assert_equal("Azul", p.instance_variable_get("@ot"))
    end
  end

  def test_todos_a_nivel_50_con_evs_validos
    pair = FakeRandom.pair(55)
    (pair[:host] + []).concat(pair[:guest]).each do |p|
      assert_equal(50, p.level)
      assert(p.ev.max <= 252, "EV #{p.ev.inspect}")
    end
  end

  # Reto aleatorio de Z (248 - RandomMain.rb, interruptor 409): apagado al
  # generar y restaurado despues, tambien si falla.
  def test_interruptor_del_reto_aleatorio_de_z
    definido = Object.const_defined?(:RandomizedChallenge)
    Object.const_set(:RandomizedChallenge, Module.new) unless definido
    ::RandomizedChallenge.const_set(:SWITCH, 409) unless ::RandomizedChallenge.const_defined?(:SWITCH)
    antes = $game_switches
    begin
      $game_switches = []
      $game_switches[409] = true
      visto = []
      gen = FakeRandom.generator(data)
      espia = proc { visto << $game_switches[409]; gen.call }
      FakeRandom.pair(1, :generator => espia)
      assert(visto.all? { |v| v == false }, "el 409 debe estar apagado al generar")
      assert_equal(true, $game_switches[409])
      # Un generador que siempre falla: intentos descartados y al final un
      # error claro; el interruptor vuelve a estar como estaba.
      error = assert_raises(P2P::Error) { FakeRandom.pair(1, :generator => proc { raise "fallo" }) }
      assert_include(error.message, "no se pudo generar")
      assert_equal(true, $game_switches[409])
    ensure
      $game_switches = antes
      Object.send(:remove_const, :RandomizedChallenge) unless definido
    end
  end

  def test_si_no_hay_forma_de_completarlo_falla_con_motivo
    solo_crias = FakeRandom::Data.new([10, 11])
    error = assert_raises(P2P::Error) { FakeRandom.pair(3, :data => solo_crias) }
    assert_include(error.message, "no se pudo generar el equipo aleatorio")
  end

  # En Pokemon Z `Array#+` modifica el array de la izquierda (visto en el
  # juego real). Las reglas de equipo no deben meter el candidato.
  def test_reglas_de_equipo_no_tocan_el_equipo_aunque_array_mas_mute
    equipo = [pkmn(1, [1, 11], 5)]
    def equipo.+(otro)
      concat(otro)
    end
    assert_equal(false, P2P::RandomTeam.team_ok?(equipo, pkmn(1, [1, 11], 6)), "especie repetida")
    assert_equal(1, equipo.size, "el candidato rechazado acabo dentro del equipo")
    assert_equal(true, P2P::RandomTeam.team_ok?(equipo, pkmn(2, [3, 4], 7)))
    assert_equal(1, equipo.size)
  end

  def test_sin_el_generador_del_juego_no_esta_disponible
    assert(!P2P::RandomTeam.available?, "fuera del juego no hay pbRandomPokemonFromRule")
    assert_raises(P2P::Error) { P2P::RandomTeam.game_generator }
  end

  def test_el_combate_apaga_el_reto_aleatorio_de_z
    assert(P2P::BattleGame::FORCED_OFF_SWITCHES.include?(409), "falta el 409")
  end
end

# --- 7. Megas y formas --------------------------------------------------------

class TestRandomMegaForms < TinyTest::Case
  include RandomTestHelpers

  def test_megapiedra_a_veces_y_nunca_dos
    con_mega = 0
    20.times do |seed|
      pair = FakeRandom.pair(seed + 900)
      [pair[:host], pair[:guest]].each do |team|
        megas = team.select { |p| P2P::RandomTeam.mega?(p, data) }
        assert(megas.size <= 1)
        con_mega += 1 unless megas.empty?
      end
    end
    assert(con_mega > 0, "en 40 equipos deberia salir alguna mega")
  end

  def test_formas_de_la_lista_y_congeladas
    formas = {}
    30.times do |seed|
      p = pkmn(12, [5, 11, 20])
      P2P::RandomTeam.set_form(p, data, rng(seed + 1))
      formas[p.form] = true
    end
    assert(formas[0] && formas[1], "deben salir las dos formas: #{formas.keys.inspect}")
    p = pkmn(12, [5, 11, 20])
    p.form = 1
    assert_equal([3, 5], P2P::RandomTeam.types_of(p), "la forma cambia los tipos (STAB)")
    p = pkmn(13, [7, 11])
    p.form = 1
    P2P::RandomTeam.normalize(p, nil, 50, data)
    assert_equal(1, p.instance_variable_get("@forcedform"), "forma por mapa/hora: congelada")
  end
end

# --- Reglas, aviso y menu -----------------------------------------------------

class TestRandomRules < TinyTest::Case
  def test_reglas_del_modo_aleatorio
    parse = P2P::BattleLink.method(:parse_rules)
    reglas = parse.call("heal=1;items=0;mega=1;level=50;team=random")
    assert(reglas, "las reglas del modo aleatorio deben entenderse")
    assert_equal(true, reglas["random"])
    assert_equal(50, reglas["level"])
    assert_equal(false, parse.call("heal=1;items=0;mega=1;level=50")["random"])
    assert_nil(parse.call("heal=1;items=0;mega=1;level=100;team=random"), "aleatorio solo a nivel 50")
    assert_nil(parse.call("heal=1;items=0;mega=1;level=50;team=draft"), "modo de equipo desconocido")
  end

  def test_aviso_del_reto_aleatorio
    texto = P2P::BattleGame.incoming_text("Azul", :level => 50, :random => true)
    assert_include(texto, "Azul te reta a un combate aleatorio")
    assert_include(texto, "nivel 50")
    assert_include(texto, "los dos juegos")
  end

  def test_menu_tiene_aleatorio_con_ayuda_y_no_retar_al_final
    assert(P2P::MenuModel::LEVEL_OPTIONS.include?("Aleatorio"), "falta Aleatorio")
    assert_equal("No retar", P2P::MenuModel::LEVEL_OPTIONS.last)
    assert_equal(:random, P2P::MenuModel::LEVEL_BY_NAME["Aleatorio"])
  end

  def test_pantalla_de_equipos_sin_graficos_es_un_mensaje
    data = FakeRandom::Data.new
    own = [FakeRandom::Pkmn.new(data, 1, [1, 11], 1)]
    rival = [FakeRandom::Pkmn.new(data, 2, [3, 4], 2)]
    texto = P2P::BattleGame.preview_text(own, rival, "Azul")
    assert_include(texto, "Tu equipo:")
    assert_include(texto, "Equipo de Azul:")
  end
end

# --- El reto aleatorio por la red ---------------------------------------------

class TestRandomChallenge < TinyTest::Case
  include BattleRig

  def aceptar_aleatorio
    make_links
    @llamadas = []
    @link_a.team_provider = proc { @llamadas << :a; raise "no debe mandar su equipo" }
    @link_b.team_provider = proc { @llamadas << :b; raise "no debe mandar su equipo" }
    assert(@link_a.challenge!(0, :random => true), "no se pudo retar en aleatorio")
    pump_all
    assert(@link_b.incoming? && @link_b.incoming_info[:random], "el invitado no ve el reto aleatorio")
    assert_equal(50, @link_b.incoming_info[:level])
    assert(@link_b.answer!(true))
    pump_all
    assert(@link_a.generating? && @link_b.generating?,
           "los dos deben generar (#{@link_a.state}/#{@link_b.state})")
  end

  # Cada lado genera los dos equipos con lo que le da su controlador.
  def generar(link)
    info = link.random_setup
    data = FakeRandom::Data.new
    P2P::RandomTeam.build_pair(:seed => info[:seed], :owners => [info[:host], info[:guest]],
                               :data => data, :generator => FakeRandom.generator(data),
                               :codec => FakePokemonCodec)
  end

  def test_los_dos_generan_lo_mismo_y_no_viaja_ningun_equipo
    aceptar_aleatorio
    ia = @link_a.random_setup
    ib = @link_b.random_setup
    assert_equal(ia[:seed], ib[:seed], "la semilla de los equipos debe coincidir")
    assert_equal({ :name => "Rojo", :id => 11 }, ia[:host])
    assert_equal(ia[:host], ib[:host], "mismo dueno del equipo del anfitrion")
    assert_equal(ia[:guest], ib[:guest])
    pa = generar(@link_a)
    pb = generar(@link_b)
    assert(@link_a.provide_random_teams!(pa[:host_blob], pa[:guest_blob]))
    assert(@link_b.provide_random_teams!(pb[:host_blob], pb[:guest_blob]))
    pump_all(4)
    assert(@link_a.ready? && @link_b.ready?, "no quedaron listos (#{@link_a.state}/#{@link_b.state})")
    [@link_a, @link_b].each do |link|
      assert_equal(true, link.setup[:random])
      assert_equal(50, link.setup[:level])
      assert_equal(pa[:host_blob], link.setup[:host_team])
      assert_equal(pa[:guest_blob], link.setup[:guest_team])
    end
    assert_equal([], @llamadas, "no se pidio el equipo de la partida")
    assert_equal(0, @host.stats[:bulk_sent].to_i, "en aleatorio no viaja ningun equipo")
    assert_equal(0, @guest.stats[:bulk_sent].to_i)
  end

  def test_equipos_distintos_paran_el_combate
    aceptar_aleatorio
    pa = generar(@link_a)
    malo = FakeRandom.pair(1)
    @link_a.provide_random_teams!(pa[:host_blob], pa[:guest_blob])
    @link_b.provide_random_teams!(malo[:host_blob], malo[:guest_blob])
    pump_all(4)
    assert_equal(:over, @link_a.state)
    assert_equal(:over, @link_b.state)
    assert_include(@link_a.result[:text], "no salieron iguales")
    assert(@logs.any? { |l| l.include?("semilla/equipos distintos") }, "el log debe contar la diferencia")
  end

  def test_el_hash_del_otro_llega_mientras_aun_generamos
    aceptar_aleatorio
    pa = generar(@link_a)
    @link_a.provide_random_teams!(pa[:host_blob], pa[:guest_blob])
    pump_all(3)
    assert(@link_b.generating?, "el invitado sigue generando")
    pb = generar(@link_b)
    @link_b.provide_random_teams!(pb[:host_blob], pb[:guest_blob])
    pump_all(3)
    assert(@link_a.ready? && @link_b.ready?, "el BATTLE_SEED adelantado se perdio")
  end

  def test_si_uno_no_puede_generar_el_otro_se_entera
    aceptar_aleatorio
    assert(@link_b.random_failed!("No se pudieron generar los equipos aleatorios (x)."))
    pump_all
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "no pudo generar los equipos aleatorios")
  end

  def test_generar_tiene_plazo_y_se_puede_cancelar
    aceptar_aleatorio
    @clock.advance(P2P::BattleLink::EXCHANGE_TIMEOUT + 1)
    @link_a.update
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "a tiempo")
    aceptar_aleatorio
    assert(@link_b.cancel!("cancelado"))
    pump_all
    assert_equal(:over, @link_a.state)
  end

  def test_reto_normal_tras_uno_aleatorio_vuelve_a_su_equipo
    make_links
    assert(@link_a.challenge!(0, :random => true))
    pump_all
    @link_b.answer!(false)
    pump_all
    @link_a.release!
    @link_b.release!
    assert(@link_a.challenge!(50), "no pudo retar normal")
    assert(!@link_a.random?, "el modo aleatorio no debe quedarse puesto")
    pump_all
    assert_equal(false, @link_b.incoming_info[:random])
    @link_b.answer!(true)
    pump_all(4)
    assert(@link_a.ready?)
    assert_equal(P2P::BattleTeam.encode(fake_team_a, FakePokemonCodec), @link_a.setup[:host_team])
  end

  def test_combate_aleatorio_completo_mismos_hashes
    aceptar_aleatorio
    pa = generar(@link_a)
    pb = generar(@link_b)
    @link_a.provide_random_teams!(pa[:host_blob], pa[:guest_blob])
    @link_b.provide_random_teams!(pb[:host_blob], pb[:guest_blob])
    pump_all(4)
    results = run_pair(AutoScript.new([[:fight, 0]] * 160), AutoScript.new([[:fight, 0]] * 160),
                       :battle_opts => { :level => 50 })
    assert(results[:a] > 0 && results[:a] == results[:b], "finales distintos #{results.inspect}")
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    assert(ha.size >= 2, "pocos turnos")
    ha.keys.each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
    assert_equal(pa[:host].map { |p| p.species }, @battle_a.party1.map { |p| p.species })
  end
end
