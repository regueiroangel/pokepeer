# Tests del modo aleatorio del combate (src/p2p/random_team.rb y la regla
# team=random de src/p2p/battle.rb). El generador del juego
# (pbRandomPokemonFromRule) se sustituye por uno falso con guion; la prueba
# con las funciones del juego simuladas esta en battle_game_probe.rb.
require File.join(File.dirname(__FILE__), "test_battle")

# Pokemon falso con EVs y calcStats, como los que crea PBPokemon#createPokemon.
class RandomFakePkmn < FakePkmn
  attr_accessor :ev, :calcs
  def initialize(name, species, opts = {})
    super(name, species, opts[:hp] || 150, opts[:speed] || 80,
          opts[:moves] || fake_moves([1, 40], [2, 35]), opts)
    @ev = opts[:ev] || [0, 0, 0, 0, 0, 0]
    @calcs = 0
    @hp = 1
  end

  def calcStats
    @calcs += 1
  end

  def hasItem?
    @item.to_i > 0
  end
end

# TinyTest no trae assert_raises.
module RandomTestHelpers
  def assert_raises(klass)
    begin
      yield
    rescue klass => error
      return error
    end
    raise "se esperaba #{klass}"
  end
end

class TestRandomTeam < TinyTest::Case
  include RandomTestHelpers
  # Generador con guion: cada llamada da el siguiente [especie, objeto].
  def generador(lista, registro = nil)
    cola = lista.dup
    proc do
      especie, objeto = cola.shift
      raise "guion agotado" if especie.nil?
      registro << especie if registro
      RandomFakePkmn.new("P#{especie}", especie, :item => objeto.to_i, :level => 100,
                         :ev => [510, 0, 0, 0, 0, 0])
    end
  end

  # Especies pares: ultimas evoluciones; impares: aun evolucionan.
  FINAL = proc { |especie| especie % 2 == 0 }

  def test_seis_ultimas_evoluciones_a_nivel_50_sin_repetir_especie
    pedidas = []
    guion = [[1, 0], [2, 10], [4, 11], [3, 0], [2, 12], [6, 13], [8, 14], [10, 15], [12, 16]]
    progreso = []
    equipo = P2P::RandomTeam.generate(:generator => generador(guion, pedidas),
                                      :fully_evolved => FINAL,
                                      :tick => proc { |hechos, total| progreso << [hechos, total] })
    assert_equal([2, 4, 6, 8, 10, 12], equipo.map { |p| p.species },
                 "solo ultimas evoluciones y sin especies repetidas")
    assert_equal([50] * 6, equipo.map { |p| p.level }, "todos a nivel 50")
    assert(equipo.all? { |p| p.calcs >= 1 }, "estadisticas recalculadas")
    assert(equipo.all? { |p| p.hp == p.totalhp }, "PS llenos")
    assert_equal(9, pedidas.size, "un intento por Pokemon pedido")
    assert_equal(9, progreso.size, "tick antes de cada intento")
    assert_equal([0, 6], progreso.first)
    assert_equal([5, 6], progreso.last)
  end

  def test_evs_dentro_del_limite_del_juego
    equipo = P2P::RandomTeam.generate(:size => 2, :generator => generador([[2, 0], [4, 0]]),
                                      :fully_evolved => FINAL)
    equipo.each do |p|
      assert(p.ev.max <= 252, "EV por encima de 252: #{p.ev.inspect}")
      assert(p.ev.inject(0) { |s, x| s + x } <= 510)
    end
  end

  def test_clausula_de_objeto_y_relajada_al_final
    # El 4 lleva el mismo objeto que el 2: se descarta y entra el 6.
    equipo = P2P::RandomTeam.generate(:size => 2, :fully_evolved => FINAL,
                                      :generator => generador([[2, 7], [4, 7], [6, 8]]))
    assert_equal([2, 6], equipo.map { |p| p.species })
    # Sin objeto no cuenta como repetido.
    equipo = P2P::RandomTeam.generate(:size => 2, :fully_evolved => FINAL,
                                      :generator => generador([[2, 0], [4, 0]]))
    assert_equal([2, 4], equipo.map { |p| p.species })
    # Tras RELAX_AFTER intentos el objeto repetido se admite (la especie no).
    guion = [[2, 7]] + [[3, 0]] * P2P::RandomTeam::RELAX_AFTER + [[2, 7], [4, 7]]
    equipo = P2P::RandomTeam.generate(:size => 2, :fully_evolved => FINAL,
                                      :generator => generador(guion))
    assert_equal([2, 4], equipo.map { |p| p.species })
  end

  # En Pokemon Z `Array#+` modifica el array de la izquierda (visto en el
  # juego real). Las clausulas no deben meter el candidato en el equipo.
  def test_clausulas_no_tocan_el_equipo_aunque_array_mas_mute
    equipo = [RandomFakePkmn.new("A", 2, :item => 5)]
    def equipo.+(otro)
      concat(otro)
    end
    candidato = RandomFakePkmn.new("B", 2, :item => 6)
    assert_equal(false, P2P::RandomTeam.team_ok?(equipo, candidato), "especie repetida")
    assert_equal(1, equipo.size, "el candidato rechazado acabo dentro del equipo")
    assert_equal(true, P2P::RandomTeam.team_ok?(equipo, RandomFakePkmn.new("C", 4, :item => 7)))
    assert_equal(1, equipo.size)
  end

  def test_si_no_hay_forma_de_completarlo_falla_con_motivo
    infinito = proc { RandomFakePkmn.new("Uno", 3) }
    error = assert_raises(P2P::Error) do
      P2P::RandomTeam.generate(:generator => infinito, :fully_evolved => FINAL)
    end
    assert_include(error.message, "no se pudo generar el equipo aleatorio")
  end

  def test_build_da_blob_valido_y_nombres
    equipo = P2P::RandomTeam.build(:codec => FakePokemonCodec, :fully_evolved => FINAL,
      :generator => generador([[2, 1], [4, 2], [6, 3], [8, 4], [10, 5], [12, 6]]))
    assert_equal(6, equipo[:team].size)
    copia = P2P::BattleTeam.decode(equipo[:blob], FakePokemonCodec)
    assert_equal([2, 4, 6, 8, 10, 12], copia.map { |p| p.species })
    assert_equal([50] * 6, copia.map { |p| p.level })
    esperados = [2, 4, 6, 8, 10, 12].map { |e| defined?(PBSpecies) ? PBSpecies.getName(e) : "P#{e}" }
    assert_equal(esperados, equipo[:names], "nombres de especie como en el juego")
  end

  # Reto aleatorio de Z (248 - RandomMain.rb): su interruptor cambiaria la
  # especie en PokeBattle_Pokemon.new. Se apaga mientras se genera.
  def test_interruptor_del_reto_aleatorio_de_z_apagado_al_generar
    definido = Object.const_defined?(:RandomizedChallenge)
    Object.const_set(:RandomizedChallenge, Module.new) unless definido
    ::RandomizedChallenge.const_set(:SWITCH, 409) unless ::RandomizedChallenge.const_defined?(:SWITCH)
    antes = $game_switches
    begin
      $game_switches = []
      $game_switches[409] = true
      visto = []
      gen = proc { visto << $game_switches[409]; RandomFakePkmn.new("X", 2 * (visto.size)) }
      P2P::RandomTeam.build(:codec => FakePokemonCodec, :fully_evolved => FINAL,
                            :size => 2, :generator => gen)
      assert_equal([false, false], visto, "el interruptor 409 debe estar apagado al generar")
      assert_equal(true, $game_switches[409], "y despues vuelve a estar encendido")
      # Si falla, tambien se restaura.
      assert_raises(RuntimeError) do
        P2P::RandomTeam.build(:codec => FakePokemonCodec, :fully_evolved => FINAL,
                              :generator => proc { raise "fallo" })
      end
      assert_equal(true, $game_switches[409])
      # Apagado se queda apagado.
      $game_switches[409] = false
      P2P::RandomTeam.build(:codec => FakePokemonCodec, :fully_evolved => FINAL,
                            :size => 1, :generator => proc { RandomFakePkmn.new("X", 2) })
      assert_equal(false, $game_switches[409])
    ensure
      $game_switches = antes
      Object.send(:remove_const, :RandomizedChallenge) unless definido
    end
  end

  def test_sin_el_generador_del_juego_no_esta_disponible
    assert(!P2P::RandomTeam.available?, "fuera del juego no hay pbRandomPokemonFromRule")
    assert_raises(P2P::Error) { P2P::RandomTeam.game_generator }
  end

  # El interruptor 409 tambien se apaga dentro del combate: con el reto
  # aleatorio de Z encendido, habilidades y tipos saldrian de las tablas al
  # azar de cada partida y los dos juegos se desincronizarian.
  def test_el_combate_apaga_el_reto_aleatorio_de_z
    assert(P2P::BattleGame::FORCED_OFF_SWITCHES.include?(409), "falta el 409")
  end
end

class TestRandomRules < TinyTest::Case
  def test_reglas_del_modo_aleatorio
    parse = P2P::BattleLink.method(:parse_rules)
    reglas = parse.call("heal=1;items=0;mega=1;level=50;team=random")
    assert(reglas, "las reglas del modo aleatorio deben entenderse")
    assert_equal(true, reglas["random"])
    assert_equal(50, reglas["level"])
    assert_equal(false, parse.call("heal=1;items=0;mega=1;level=50")["random"])
    assert_equal(false, parse.call("heal=1;items=0;mega=1")["random"])
    assert_nil(parse.call("heal=1;items=0;mega=1;level=100;team=random"), "aleatorio solo a nivel 50")
    assert_nil(parse.call("heal=1;items=0;mega=1;team=random"), "aleatorio sin nivel no vale")
    assert_nil(parse.call("heal=1;items=0;mega=1;level=50;team=draft"), "modo de equipo desconocido")
  end

  def test_texto_de_las_reglas
    assert_equal("heal=1;items=0;mega=1", P2P::BattleLink.rules_text(0))
    assert_equal("heal=1;items=0;mega=1;level=100", P2P::BattleLink.rules_text(100))
    assert_equal("heal=1;items=0;mega=1;level=50;team=random", P2P::BattleLink.rules_text(100, true))
    assert_equal("aleatorio, nivel 50", P2P::BattleLink.rules_label(0, true))
    assert_equal("todos a nivel 50", P2P::BattleLink.rules_label(50))
    assert_equal("", P2P::BattleLink.rules_label(0))
  end

  def test_aviso_del_reto_aleatorio
    texto = P2P::BattleGame.incoming_text("Azul", :level => 50, :random => true)
    assert_include(texto, "Azul te reta a un combate aleatorio")
    assert_include(texto, "nivel 50")
    assert_include(texto, "6 Pok")
    assert_include(texto, "Aceptas?")
  end

  def test_menu_tiene_aleatorio_con_ayuda_y_no_retar_al_final
    assert(P2P::MenuModel::LEVEL_OPTIONS.include?("Aleatorio"), "falta Aleatorio")
    assert_equal("No retar", P2P::MenuModel::LEVEL_OPTIONS.last)
    assert_equal(:random, P2P::MenuModel::LEVEL_BY_NAME["Aleatorio"])
    assert_include(P2P::UI.help("Aleatorio").to_s, "nivel 50") if defined?(P2P::UI)
  end
end

# El reto aleatorio por la red, con Session reales (helpers de TestBattleLink).
class TestRandomChallenge < TinyTest::Case
  include BattleRig

  def equipo_aleatorio(base)
    team = (0...6).map do |i|
      RandomFakePkmn.new("R#{base + i}", base + i, :item => base + i, :speed => 60 + i,
                         :hp => 60, :moves => fake_moves([1, 80, 100], [2, 70, 100]))
    end
    team.each { |p| p.heal }
    P2P::BattleTeam.encode(team, FakePokemonCodec)
  end

  def test_reto_aleatorio_manda_los_equipos_al_azar_y_nunca_los_de_la_partida
    make_links
    llamadas = []
    @link_a.team_provider = proc { llamadas << :a; raise "no debe mandar su equipo" }
    @link_b.team_provider = proc { llamadas << :b; raise "no debe mandar su equipo" }
    blob_a = equipo_aleatorio(200)
    blob_b = equipo_aleatorio(300)
    assert(@link_a.challenge!(0, :random_team => blob_a), "no se pudo retar en aleatorio")
    assert(@link_a.random?)
    pump_all
    assert(@link_b.incoming?, "el invitado no recibio el reto")
    assert_equal(true, @link_b.incoming_info[:random], "el invitado no ve el modo aleatorio")
    assert_equal(50, @link_b.incoming_info[:level], "aleatorio siempre a nivel 50")
    assert(@logs.any? { |l| l.include?("aleatorio, nivel 50") }, "el log debe decir el modo")
    assert(@link_b.answer!(true, :team => blob_b))
    pump_all(4)
    assert(@link_a.ready? && @link_b.ready?, "no quedaron listos (#{@link_a.state}/#{@link_b.state})")
    [@link_a, @link_b].each do |link|
      setup = link.setup
      assert_equal(true, setup[:random])
      assert_equal(50, setup[:level])
      assert_equal(blob_a, setup[:host_team], "el anfitrion debe llevar su equipo aleatorio")
      assert_equal(blob_b, setup[:guest_team], "el invitado debe llevar su equipo aleatorio")
    end
    assert_equal([], llamadas, "no se pidio el equipo de la partida")
  end

  def test_aceptar_un_reto_aleatorio_sin_equipo_no_manda_el_de_la_partida
    make_links
    llamadas = []
    @link_b.team_provider = proc { llamadas << :b; P2P::BattleTeam.encode(fake_team_b, FakePokemonCodec) }
    assert(@link_a.challenge!(0, :random_team => equipo_aleatorio(200)))
    pump_all
    @link_b.answer!(true)
    pump_all(4)
    assert_equal([], llamadas, "un reto aleatorio nunca manda el equipo de la partida")
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "no puede preparar su equipo")
  end

  def test_aceptar_con_el_proveedor_aleatorio
    make_links
    blob_b = equipo_aleatorio(300)
    @link_b.random_team_provider = proc { blob_b }
    assert(@link_a.challenge!(0, :random_team => equipo_aleatorio(200)))
    pump_all
    assert(@link_b.answer!(true))
    pump_all(4)
    assert(@link_a.ready?, "no quedo listo (#{@link_a.state})")
    assert_equal(blob_b, @link_a.setup[:guest_team])
  end

  def test_rechazo_con_motivo
    make_links
    assert(@link_a.challenge!(0, :random_team => equipo_aleatorio(200)))
    pump_all
    @link_b.answer!(false, :reason => "no pudo generar su equipo aleatorio")
    pump_all
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "no pudo generar su equipo aleatorio")
    assert_include(@link_b.result[:text], "no pudo generar su equipo aleatorio")
  end

  def test_reto_normal_tras_uno_aleatorio_vuelve_a_su_equipo
    make_links
    assert(@link_a.challenge!(0, :random_team => equipo_aleatorio(200)))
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
    blob_a = equipo_aleatorio(200)
    blob_b = equipo_aleatorio(300)
    make_links
    assert(@link_a.challenge!(0, :random_team => blob_a))
    pump_all
    assert(@link_b.answer!(true, :team => blob_b))
    pump_all(4)
    script = AutoScript.new([[:fight, 0]] * 120)
    results = run_pair(script, AutoScript.new([[:fight, 0]] * 120), :battle_opts => { :level => 50 })
    assert(results[:a] > 0 && results[:a] == results[:b], "finales distintos #{results.inspect}")
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    assert(ha.size >= 2, "pocos turnos")
    ha.keys.each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
    assert_equal((200...206).to_a, @battle_a.party1.map { |p| p.species })
    assert_equal((300...306).to_a, @battle_b.party2.map { |p| p.species })
  end
end
