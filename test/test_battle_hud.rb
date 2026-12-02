# Temporizador de la eleccion y Poke Balls del rival (docs/combate.md,
# «Temporizador y equipo del rival»): P2P::TurnClock (battle.rb), su uso en
# el motor (battle_engine.rb) y la logica pura del HUD (battle_hud.rb). La
# parte grafica se prueba con clases falsas en un subproceso
# (hud_fake_game.rb) para que Sprite/Bitmap no existan en el resto de la suite.
require File.join(File.dirname(__FILE__), "test_battle")
# :wait_until y cancel_on_wait de la escena falsa (cancelar la eleccion).
require File.join(File.dirname(__FILE__), "test_battle_cancel")

# La escena falsa puede tardar en el menu ([:think, s]) o mirar el combate
# desde dentro del menu ([:probe, proc]).
class FakeBattleScene
  attr_accessor :think

  unless method_defined?(:p2p_hud_test_pbCommandMenu)
    alias_method :p2p_hud_test_pbCommandMenu, :pbCommandMenu
    def pbCommandMenu(i)
      while @script.first && [:think, :probe].include?(@script.first[0])
        action = @script.shift
        if action[0] == :think
          @think.call(action[1]) if @think
        else
          action[1].call
        end
      end
      p2p_hud_test_pbCommandMenu(i)
    end
  end
end

class TestTurnClock < TinyTest::Case
  def reloj(opts = {})
    P2P::TurnClock.new(120.0, 60.0, 10.0, 1000.0, opts)
  end

  def test_cuenta_atras_avisos_y_final
    c = reloj
    c.tick(1000.0)
    assert_equal(:normal, c.phase)
    assert_equal("2:00", c.text)
    c.tick(1000.5)
    assert_equal("2:00", c.text, "el primer segundo se ve 2:00")
    c.tick(1001.0)
    assert_equal("1:59", c.text)
    c.tick(1059.9)
    assert_equal(:normal, c.phase)
    c.tick(1060.0)
    assert_equal(:warn, c.phase, "a los 60 s se avisa")
    assert_equal("1:00", c.text)
    c.tick(1109.5)
    assert_equal(:warn, c.phase)
    assert_equal(11, c.seconds_left)
    c.tick(1110.0)
    assert_equal(:critical, c.phase, "los ultimos 10 s parpadean")
    c.tick(1119.2)
    assert_equal("0:01", c.text)
    assert(!c.expired?)
    c.tick(1120.0)
    assert(c.expired?)
    assert_equal(:expired, c.phase)
    assert_equal("0:00", c.text)
    c.tick(1500.0)
    assert_equal(0.0, c.remaining)
    assert_equal(0.0, c.fraction)
  end

  def test_la_pausa_congela_el_reloj
    c = reloj
    c.tick(1010.0)
    assert_equal(10.0, c.elapsed)
    c.tick(1040.0, true)
    assert_equal(10.0, c.elapsed, "reconectando no cuenta")
    assert_equal(:paused, c.phase)
    assert(c.paused?)
    c.tick(1041.0)
    assert_equal(11.0, c.elapsed, "solo cuenta desde el ultimo tick")
    assert_equal(:normal, c.phase)
  end

  def test_espera_a_que_el_otro_llegue_al_turno
    listo = nil
    c = reloj(:ready => proc { listo }, :hold_max => 30.0)
    c.tick(1005.0)
    assert(c.held?)
    assert_equal(:held, c.phase)
    assert_equal("2:00", c.text)
    assert(!c.expired?)
    listo = 1007.0
    c.tick(1010.0)
    assert(!c.held?)
    assert_equal(3.0, c.elapsed, "cuenta desde que llego el otro")
  end

  def test_si_el_otro_ya_habia_llegado_cuenta_desde_el_principio
    c = reloj(:ready => proc { 900.0 }, :hold_max => 30.0)
    c.tick(1030.0)
    assert(!c.held?)
    assert_equal(30.0, c.elapsed, "nunca desde antes de esta eleccion")
  end

  def test_si_el_otro_no_llega_empieza_igualmente
    c = reloj(:ready => proc { nil }, :hold_max => 30.0)
    c.tick(1020.0)
    assert(c.held?)
    c.tick(1040.0)
    assert(!c.held?, "a los 30 s empieza aunque el otro no llegue")
    assert_equal(10.0, c.elapsed, "solo cuenta lo que pasa de los 30 s")
  end

  def test_la_pausa_no_gasta_la_espera_del_otro
    c = reloj(:ready => proc { nil }, :hold_max => 30.0)
    c.tick(1100.0, true)
    c.tick(1125.0)
    assert(c.held?, "el rato en pausa no cuenta para empezar")
  end

  def test_sin_espera_maxima_empieza_en_el_primer_tick
    c = reloj(:ready => proc { nil }, :hold_max => 0)
    c.tick(1000.0)
    assert(!c.held?)
    c.tick(1100.0)
    assert_equal(100.0, c.elapsed)
  end

  def test_seguir_esperando_da_otra_vuelta
    c = reloj
    c.tick(1130.0)
    assert(c.expired?)
    c.restart(1130.0)
    assert(!c.expired?)
    assert_equal(:normal, c.phase)
    assert_equal("2:00", c.text)
    c.tick(1131.0)
    assert_equal("1:59", c.text)
  end

  def test_el_reloj_no_va_hacia_atras
    c = reloj
    c.tick(1010.0)
    c.tick(1005.0)
    assert_equal(10.0, c.elapsed)
    c.tick(1011.0)
    assert_equal(11.0, c.elapsed)
  end

  def test_formato
    assert_equal("0:00", P2P::TurnClock.format(0))
    assert_equal("0:05", P2P::TurnClock.format(5))
    assert_equal("1:05", P2P::TurnClock.format(65))
    assert_equal("2:00", P2P::TurnClock.format(120))
    assert_equal("0:00", P2P::TurnClock.format(-3))
  end

  def test_valores_por_defecto_coherentes_con_los_de_siempre
    assert_equal(120.0, P2P::BattleLink::TURN_LIMIT)
    assert_equal(60.0, P2P::BattleLink::TURN_WARN)
    assert(P2P::BattleLink::TURN_CRITICAL < P2P::BattleLink::TURN_LIMIT - P2P::BattleLink::TURN_WARN)
    assert(P2P::BattleLink::TURN_SYNC_MAX > 0)
  end
end

class TestRivalBalls < TinyTest::Case
  include BattleRig

  def pkmn(hp, status = 0)
    FakePkmn.new("X", 1, hp, 50, fake_moves([1, 40]), :status => status, :totalhp => 100)
  end

  def test_estados_ordenados_sin_huevos_ni_huecos
    huevo = pkmn(100)
    huevo.egg = true
    party = [pkmn(100), pkmn(0), pkmn(40, 2), nil, huevo, pkmn(1)]
    assert_equal([:ok, :ok, :status, :fainted], P2P::BattleHud.ball_states(party))
    assert_equal(3, P2P::BattleHud.remaining(P2P::BattleHud.ball_states(party)))
  end

  def test_el_orden_no_dice_que_hueco_es_cada_uno
    a = [pkmn(0), pkmn(100), pkmn(50, 1)]
    b = [pkmn(50, 1), pkmn(0), pkmn(100)]
    assert_equal(P2P::BattleHud.ball_states(a), P2P::BattleHud.ball_states(b))
  end

  def test_solo_simbolos_y_como_mucho_seis
    party = (0...8).map { pkmn(100) }
    states = P2P::BattleHud.ball_states(party)
    assert_equal(6, states.size)
    assert(states.all? { |s| [:ok, :status, :fainted].include?(s) }, "solo el estado, nada del Pokemon")
    assert_equal([], P2P::BattleHud.ball_states(nil))
    assert_equal([:fainted], P2P::BattleHud.ball_states([pkmn(0, 3)]), "debilitado manda sobre el estado")
  end

  # Los 6 huecos de la fila del juego: los estados ordenados primero y
  # ballempty en los que faltan (088:1735-1746).
  def test_seis_huecos_con_vacios
    assert_equal([:ok, :status, :fainted, :empty, :empty, :empty],
                 P2P::BattleHud.lineup_slots([:ok, :status, :fainted]))
    assert_equal([:empty] * 6, P2P::BattleHud.lineup_slots([]))
    assert_equal([:ok] * 6, P2P::BattleHud.lineup_slots([:ok] * 8))
    huevo = pkmn(100)
    huevo.egg = true
    assert_equal([:ok, :fainted, :empty, :empty, :empty, :empty],
                 P2P::BattleHud.lineup_slots(P2P::BattleHud.ball_states([pkmn(0), huevo, pkmn(5)])))
  end

  # La fila usa la geometria de la del rival en un combate NPC (087:68-72):
  # primer hueco en x 174 y los demas cada 32 px hacia el borde, barra hasta
  # x 248 y 30 px por debajo de las Balls. Solo baja lo justo (14 px) para
  # quedar debajo de la caja del rival (y 36 + 62 = 98), que en el juego no
  # esta en pantalla mientras se ve la fila (y 84).
  def test_geometria_de_la_fila_del_juego
    g = P2P::BattleHud.lineup_geometry
    assert_equal({ :bar_end => 248, :first => 174, :gap => 32, :ball_y => 98,
                   :bar_y => 128, :shift => 14 }, g)
    assert_equal([174, 142, 110, 78, 46, 14], P2P::BattleHud.lineup_x)
    assert_equal([174], P2P::BattleHud.lineup_x(1))
    assert_equal([], P2P::BattleHud.lineup_x(0))
    assert_equal(6, P2P::BattleHud.lineup_x(9).size)
    assert(P2P::BattleHud.lineup_x.all? { |x| x >= 0 && x + 30 <= g[:bar_end] })
    assert_equal(30, g[:bar_y] - g[:ball_y], "la barra a la distancia del juego")
    assert(g[:ball_y] >= 36 + 62, "no pisa la caja del rival")
    timer_x = 512 - P2P::BattleHud::TIMER_W - P2P::BattleHud::TIMER_MARGIN
    assert(g[:bar_end] < timer_x, "ni el temporizador")
    # Con una caja mas baja que la normal, baja menos; nunca sube.
    assert_equal(84, P2P::BattleHud.lineup_geometry(40)[:ball_y])
    assert_equal(106, P2P::BattleHud.lineup_geometry(70)[:ball_y])
  end

  # Con las constantes de la escena del juego, se usan las suyas.
  def test_geometria_con_las_constantes_de_la_escena
    assert(!defined?(::PokeBattle_SceneConstants), "la suite no tiene la escena del juego")
    k = Module.new
    Object.const_set(:PokeBattle_SceneConstants, k)
    begin
      k.const_set(:FOEPARTYBAR_X, 300)
      k.const_set(:FOEPARTYBAR_Y, 160)
      k.const_set(:FOEPARTYBALL1_X, 226)
      k.const_set(:FOEPARTYBALL1_Y, 130)
      k.const_set(:FOEPARTYBALL_GAP, 34)
      k.const_set(:FOEBOX_Y, 20)
      assert_equal({ :bar_end => 300, :first => 226, :gap => 34, :ball_y => 130,
                     :bar_y => 160, :shift => 0 }, P2P::BattleHud.lineup_geometry)
      assert_equal([226, 192], P2P::BattleHud.lineup_x(2))
    ensure
      Object.send(:remove_const, :PokeBattle_SceneConstants)
    end
  end

  # El rival es el otro jugador desde cada pantalla: el anfitrion ve el
  # equipo del invitado y el invitado (espejado) el del anfitrion.
  def test_el_rival_es_el_otro_jugador_en_cada_lado
    make_links
    make_ready
    a = make_battle(@link_a, [], proc {})
    b = make_battle(@link_b, [], proc {}, :mirror => true)
    assert(a.p2p_rival_party.equal?(a.party2), "el anfitrion ve el equipo del invitado")
    assert(b.p2p_rival_party.equal?(b.party1), "el invitado ve el del anfitrion")
  end

  def test_sin_clases_graficas_no_hay_hud
    assert_equal(false, P2P::BattleHud.available?)
    assert_nil(P2P::BattleHud.open(Object.new, Object.new))
    assert_nil(P2P::BattleHud.current)
    assert_equal(false, P2P::BattleHud.close)
  end

  # HUD completo con clases graficas falsas: se monta en la primera
  # eleccion, fases del temporizador, pausa, Balls del rival, liberacion
  # en todos los caminos y un combate espejado con los mismos hashes.
  def test_hud_con_graficos_falsos
    script = File.join($P2P_ROOT, "test", "hud_fake_game.rb")
    salida = `#{p2p_ruby_exe.inspect} #{script.inspect} 2>&1`
    assert($?.exitstatus == 0, "el HUD falla:\n#{salida.split("\n").grep(/HUD-|Error|error/).join("\n")}")
    assert_include(salida, "HUD TODO OK")
  end

  def test_el_hud_se_bombea_en_cada_frame_desde_el_runtime
    assert(P2P::Runtime.extensions.include?(P2P::BattleHud::Hook))
    P2P::BattleHud::Hook.update(nil)   # sin HUD abierto no hace nada
    loader = File.read(File.join($P2P_ROOT, "src/p2p_loader.rb"))
    assert_include(loader, '"battle_engine.rb",')
    assert_include(loader, '"battle_hud.rb"]')
    fuente = File.read(File.join($P2P_ROOT, "src/p2p/battle_hud.rb"))
    assert_nil(fuente[/Thread|Marshal\.(load|dump)|require_relative|JSON\.|__dir__|\.then\b|&\.|pbRandom|p2p_rng/],
               "el HUD no usa APIs prohibidas ni el PRNG del combate")
  end
end

class TestBattleLinkTurnSync < TinyTest::Case
  include BattleRig

  def test_se_apunta_cuando_llega_el_hash_del_otro
    make_links
    make_ready
    assert_nil(@link_a.remote_turn_ready_at(3))
    t = @clock.call
    @link_b.send_hash(3, "abc", "rng=1")
    pump_all
    assert_equal(t, @link_a.remote_turn_ready_at(3))
    @clock.advance(5)
    @link_b.send_hash(3, "abc", "rng=1")
    pump_all
    assert_equal(t, @link_a.remote_turn_ready_at(3), "vale la primera vez que llego")
    assert_nil(@link_a.desync)
  end
end

class TestTurnClockInBattle < TinyTest::Case
  include BattleRig

  def pump_un_segundo
    proc { @host.update; @guest.update; @link_a.update; @link_b.update; @clock.advance(1.0) }
  end

  # El plazo cuenta desde que empieza la eleccion: si el anfitrion tarda
  # 100 s en elegir, le quedan 20 s de espera antes de poder terminar.
  def test_el_tiempo_de_elegir_cuenta_para_el_plazo
    make_links
    make_ready
    battle = make_battle(@link_a, [[:think, 100], [:fight, 0], [:answer, 1]],
                         pump_un_segundo, :turn_sync => 0)
    battle.scene.think = proc { |s| @clock.advance(s) }
    battle.pbStartBattle(true)
    assert_equal(P2P::BattleLink::TIMEOUT, @link_a.result[:reason])
    waits = battle.scene.waits
    assert(waits >= 15 && waits <= 25, "quedaban unos 20 s de espera: #{waits}")
    assert(battle.scene.messages.any? { |m| m.include?("no responde desde hace 120 s") },
           battle.scene.messages.inspect)
    assert(battle.scene.wait_texts.any? { |t| t =~ /Esperando a Azul\.\.\. \(20 s\)/ },
           "la cuenta atras del texto es la del reloj: #{battle.scene.wait_texts.first(3).inspect}")
  end

  # En la fase de comandos el reloj no corre hasta que el otro llega al
  # turno (su BATTLE_HASH): aqui llega a los 20 s y el plazo vence a los 140.
  def test_el_reloj_empieza_cuando_el_otro_llega_al_turno
    make_links
    make_ready
    frames = 0
    pump = proc do
      @host.update; @guest.update; @link_a.update; @link_b.update
      frames += 1
      mine = @link_a.local_hashes[0]
      @link_b.send_hash(0, mine[0], mine[1]) if frames == 20 && mine
      @clock.advance(1.0)
    end
    battle = make_battle(@link_a, [[:fight, 0], [:answer, 1]], pump)
    battle.pbStartBattle(true)
    assert_equal(P2P::BattleLink::TIMEOUT, @link_a.result[:reason])
    assert_nil(@link_a.desync)
    waits = battle.scene.waits
    assert(waits >= 136 && waits <= 145, "el reloj debe empezar al llegar el otro (~20 s): #{waits}")
  end

  # Si el otro no llega nunca al turno, el reloj empieza a los 30 s.
  def test_si_el_otro_no_llega_al_turno_el_reloj_empieza_igual
    make_links
    make_ready
    battle = make_battle(@link_a, [[:fight, 0], [:answer, 1]], pump_un_segundo)
    battle.pbStartBattle(true)
    assert_equal(P2P::BattleLink::TIMEOUT, @link_a.result[:reason])
    waits = battle.scene.waits
    sync = P2P::BattleLink::TURN_SYNC_MAX.to_i
    limit = P2P::BattleLink::TURN_LIMIT.to_i
    assert(waits >= sync + limit - 3 && waits <= sync + limit + 3, "#{waits} esperas")
  end

  # El reloj existe mientras se elige (tambien dentro del menu) y mientras
  # se espera, y desaparece entre elecciones y al terminar.
  def test_el_reloj_vive_durante_la_eleccion_y_se_quita_despues
    make_links
    make_ready
    seen = []
    modes = []
    probe = proc { t = @battle_a.p2p_turn; seen << (t ? t.mode : nil) }
    on_pump = proc { t = @battle_a && @battle_a.p2p_turn; modes << t.mode if t }
    a = AutoScript.new([[:probe, probe], [:fight, 0], [:probe, probe], [:run, true]])
    b = AutoScript.new([[:fight, 0]] * 10)
    run_pair(a, b, :on_pump => on_pump)
    assert_equal(P2P::BattleLink::FORFEIT, @link_a.result[:reason])
    assert_equal([:choosing, :choosing], seen, "el reloj corre mientras eliges")
    assert(modes.include?(:waiting), "y mientras esperas al otro")
    assert_nil(@battle_a.p2p_turn, "sin eleccion no hay reloj")
    assert_nil(@battle_b.p2p_turn)
    assert_nil(P2P::BattleHud.current, "sin clases graficas no se monta el HUD")
  end

  # Cancelar la eleccion ya confirmada (B mientras el otro no ha elegido,
  # docs/combate.md «Cancelar la eleccion») no reinicia el reloj.
  def test_cancelar_la_eleccion_no_reinicia_el_reloj
    make_links
    make_ready
    clocks = []
    host_scene = nil
    probe = proc { clocks << @battle_a.p2p_turn }
    pump_a = proc { @host.update; @link_a.update; @clock.advance(0.01); Thread.pass }
    pump_b = proc { @guest.update; @link_b.update; @clock.advance(0.01); Thread.pass }
    script_a = AutoScript.new([[:probe, probe], [:fight, 0], [:probe, probe], [:fight, 3], [:run, true]])
    script_b = AutoScript.new([[:wait_until, proc { host_scene.cancels.to_i >= 1 }]] +
                              [[:fight, 0]] * 5)
    @battle_a = make_battle(@link_a, script_a, pump_a)
    battle_b = make_battle(@link_b, script_b, pump_b)
    host_scene = @battle_a.scene
    host_scene.cancel_on_wait = 1
    errors = []
    threads = [@battle_a, battle_b].map do |battle|
      Thread.new do
        begin
          battle.pbStartBattle(true)
        rescue Exception => e
          errors << "#{e.class}: #{e.message}"
        end
      end
    end
    threads.each do |t|
      unless t.join(60)
        threads.each { |x| x.kill }
        raise "se colgo; log: #{@logs.last(6).inspect}"
      end
    end
    assert_equal([], errors)
    assert_equal(1, host_scene.cancels.to_i, "el anfitrion cancelo una vez")
    assert_equal(2, clocks.size)
    assert(clocks[0] && clocks[0].equal?(clocks[1]), "mismo reloj antes y despues de cancelar")
    assert_equal(9, @battle_a.party1[0].moves[3].pp, "vale la eleccion nueva")
  end

  # Solo presentacion: el reloj y lo que lee el HUD no cambian el hash ni
  # mueven el PRNG del combate.
  def test_reloj_y_poke_balls_no_tocan_la_simulacion
    make_links
    make_ready
    battle = make_battle(@link_a, [], proc {})
    battle.battlers[0].pbInitialize(battle.party1[0], 0)
    battle.battlers[1].pbInitialize(battle.party2[0], 0)
    before = P2P::BattleDigest.compute(battle)[0]
    tiradas = battle.p2p_rng.count
    battle.p2p_turn_begin(0)
    @clock.advance(42)
    battle.p2p_turn_tick
    battle.p2p_turn.mode = :waiting
    P2P::BattleHud.ball_states(battle.p2p_rival_party)
    battle.p2p_turn_end
    assert_equal(before, P2P::BattleDigest.compute(battle)[0], "el hash no cambia")
    assert_equal(tiradas, battle.p2p_rng.count, "el PRNG no se mueve")
  end
end
