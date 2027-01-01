# Combate link con la API de Essentials v21 (Battle: elecciones con simbolos).
# Usa los dobles de test_battle.rb y corre las dos simulaciones en dos hilos,
# como el resto de pruebas de lockstep. Asi se comprueba que battle_anil.rb
# convierte :UseMove/:SwitchOut/:None y que los dos hashes coinciden.
require "thread"
require File.join(File.dirname(__FILE__), "test_battle")

class FakeEssentialsBattle
  def opposes?(i); pbIsOpposing?(i); end
  def pbGetOwnerIndexFromBattlerIndex(i); pbGetOwnerIndex(i); end
  def singleBattle?; !@doublebattle; end
  def pbCanSwitchIn?(i, idx)
    p = pbParty(i)[idx]
    p && p.hp > 0 && !p.isEgg? && @battlers[i].pokemonIndex != idx
  end
end

class FakeBattler
  def fainted?; isFainted?; end
end

class FakeV21Battle < FakeEssentialsBattle
  include P2P::LinkBattle
  include P2P::AnilBattle

  def initialize(scene, p1, p2, player, opponent)
    super
    @choices = (0...4).map { [:None, 0, nil, -1] }
  end

  # Final del turno. El motor de v21 llama a pbEORSwitch (pbSwitch no existe)
  # y los combatientes 2 y 3 de un individual son nil.
  def pbSwitch(*args)
    todos = @battlers
    @battlers = todos[0, 2] + [nil, nil]
    pbEORSwitch(*args)
  ensure
    @battlers = todos
  end

  def pbOnBattlerEnteringBattle(indices, skip_event_reset = false)
    @events << "entran #{indices.inspect}"
  end

  # Primer Pokemon que puede salir, como si lo eligiera el jugador.
  def pbPartyScreen(i, lax = false, cancel = false, register = false)
    (0...pbParty(i).length).find { |k| pbCanSwitchLax?(i, k, false) } || -1
  end

  # El doble no hereda de Battle; para el mixin es v21.
  def p2p_v21?; true; end
  def p2p_turn_count; @turncount.to_i; end

  def pbClearChoice(i); @choices[i] = [:None, 0, nil, -1]; end

  def pbRegisterMove(i, idx, msgs = true)
    return false unless pbCanChooseMove?(i, idx, msgs)
    @choices[i] = [:UseMove, idx, @battlers[i].moves[idx], -1]
    true
  end

  def pbRegisterTarget(i, t); @choices[i][3] = t; true; end

  def pbAutoChooseMove(i, msgs = true)
    @choices[i] = [:UseMove, -1, :struggle, -1]
  end

  def pbRegisterSwitch(i, idx)
    return false unless pbCanSwitchLax?(i, idx, false)
    @choices[i] = [:SwitchOut, idx, nil, -1]
    true
  end

  def pbCommandMenu(i, first = true); 0; end

  def pbFightMenu(i)
    pbRegisterMove(i, 0, false)
    @choices[i][0] == :UseMove
  end

  def pbPartyMenu(i); false; end
end

class TestBattleAnil < TinyTest::Case
  include BattleRig

  def one(name, species, hp, speed)
    [FakePkmn.new(name, species, hp, speed, fake_moves([1, 30, 100], [2, 25, 100]))]
  end

  def make_v21_battle(link, pump)
    setup = link.setup
    host_party = P2P::BattleTeam.decode(setup[:host_team], FakePokemonCodec)
    guest_party = P2P::BattleTeam.decode(setup[:guest_team], FakePokemonCodec)
    [host_party, guest_party].each { |party| party.each { |p| p.heal } }
    scene = FakeBattleScene.new([], pump)
    battle = FakeV21Battle.new(scene, host_party, guest_party,
                               FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
    battle.p2p_setup(link, :seed => setup[:seed], :local_index => setup[:local_index],
                     :names => { 0 => "Rojo", 1 => "Azul" }, :clock => @clock,
                     :end_wait => 30.0, :hud => false)
    battle.internalbattle = false
    link.begin!
    battle
  end

  # Combatiente y combate minimos con la API de v21.
  class MirrorBattler
    attr_reader :index, :pokemonIndex, :battle, :name
    attr_accessor :hp

    def initialize(battle, index, name)
      @battle, @index, @name, @pokemonIndex, @hp = battle, index, name, 0, 100
    end

    def opposes?(other = 0)
      other = other.index if other.respond_to?(:index)
      (@index & 1) != (other & 1)
    end

    def pbOwnedByPlayer?; !opposes?; end
    def pbDirectOpposing; @battle.battlers[@index ^ 1]; end
  end

  class MirrorBattle
    attr_accessor :battlers, :choices, :scene

    def initialize
      @battlers = [MirrorBattler.new(self, 0, "Host"), MirrorBattler.new(self, 1, "Guest")]
      @choices = [:host, :guest]
    end

    def player; [:host]; end
    def opponent; [:guest]; end
    def opposes?(a, b = 0); (a & 1) != (b & 1); end
    def pbParty(i); (i & 1) == 0 ? [:p_host] : [:p_guest]; end
    def pbGetOwnerName(idxBattler); opposes?(idxBattler) ? "Leo" : "Alex"; end
    def pbAbleCount(idxBattler = 0); opposes?(idxBattler) ? 2 : 5; end
    def allOtherSideBattlers(idxBattler = 0); [@battlers[(idxBattler & 1) ^ 1]]; end
    def pbGetOpposingIndicesInOrder(idxBattler); [(idxBattler & 1) ^ 1]; end
    def pbMoveCanTarget?(idxUser, idxTarget, _data); [idxUser, idxTarget]; end
  end

  class FakeV21MirrorScene
    attr_reader :calls, :battle, :sprites

    def initialize
      @calls = []
      @sprites = { "pokemon_0" => :abajo, "pokemon_1" => :arriba, "messageWindow" => :texto }
    end

    def pbStartBattle(battle); @battle = battle; end
    def pbCommandMenu(idxBattler, _first); @calls << idxBattler; 0; end
    # Como si un plugin lo envolviera con otro nombre de parametro.
    def pbPartyScreen(idx, *_args); @calls << idx; 0; end
    def pbSendOutBattlers(list, _start = false); @calls << list; end
    def pbChangePokemon(idxBattler, _pkmn); @calls << idxBattler; end
    def pbShowPartyLineup(side, _full = false); @calls << side; end
    def pbItemMenu(*args); @calls << args[0]; end
    def pbAnimation(_move, user, targets, hitNum = 0); @calls << [user, targets, hitNum]; end
    def pbHitAndHPLossAnimation(targets); @calls << targets; end
    def pbChooseTarget(idxBattler, _data); @calls << idxBattler; idxBattler ^ 1; end
  end

  def mirror
    @scene = FakeV21MirrorScene.new
    @proxy = P2P::AnilMirror::Proxy.new(@scene)
    @battle = MirrorBattle.new
    @battle.scene = @proxy
    @proxy.pbStartBattle(@battle)
    @scene.battle
  end

  def test_espejo_v21_mapea_los_indices_de_la_escena
    mirror
    @proxy.pbCommandMenu(1, true)
    @proxy.pbPartyScreen(1, false, false)
    @proxy.pbSendOutBattlers([[1, :pkmn]], false)
    @proxy.pbChangePokemon(1, :pkmn)
    @proxy.pbShowPartyLineup(0)
    @proxy.pbItemMenu(1, true)
    assert_equal([0, 0, [[0, :pkmn]], 0, 1, 0], @scene.calls)
    assert_equal(1, @proxy.pbChooseTarget(0, nil))
    assert_equal(1, @scene.calls.last, "la escena recibe el indice de pantalla")
  end

  # El fallo de beta.6: Array responde a :index y los objetivos son un Array.
  def test_espejo_v21_traduce_los_objetivos_dentro_de_arrays
    mirror
    host, guest = @battle.battlers
    @proxy.pbAnimation(:TACKLE, guest, [host], 1)
    user, targets, hit = @scene.calls.last
    assert_equal([0, "Guest"], [user.index, user.name])
    assert_equal([1, "Host"], [targets[0].index, targets[0].name])
    assert_equal(1, hit, "el numero de golpe no es un indice")
    @proxy.pbHitAndHPLossAnimation([[host, 80, 1], [guest, 90, 0]])
    datos = @scene.calls.last
    assert_equal([[1, 80, 1], [0, 90, 0]], datos.map { |b, hp, e| [b.index, hp, e] })
    @proxy.pbHitAndHPLossAnimation(vacio = [])
    assert(@scene.calls.last.equal?(vacio))
  end

  def test_espejo_v21_el_combate_que_ve_la_escena
    view = mirror
    assert_equal(["Guest", "Host"], view.battlers.map { |b| b.name })
    assert_equal([0, 1], view.battlers.map { |b| b.index })
    assert_equal([[:guest], [:host]], [view.player, view.opponent])
    assert_equal([:p_guest], view.pbParty(0))
    assert_equal("Leo", view.pbGetOwnerName(0))
    assert_equal([2, 2, 5], [view.pbAbleCount, view.pbAbleCount(0), view.pbAbleCount(1)])
    assert_equal([false, true], [view.opposes?(0), view.opposes?(1)])
    assert_equal([1], view.pbGetOpposingIndicesInOrder(0))
    assert_equal([1, 0], view.pbMoveCanTarget?(0, 1, nil))
    assert_equal([[1, "Host"]], view.allOtherSideBattlers(0).map { |b| [b.index, b.name] })
    assert_equal([:guest, :host], [view.choices[0], view.choices[1]])
    assert(view.scene.equal?(@scene), "la escena no se traduce a si misma")
  end

  def test_espejo_v21_el_combatiente_que_ve_la_escena
    mine, theirs = mirror.battlers
    assert_equal([true, false], [mine.pbOwnedByPlayer?, theirs.pbOwnedByPlayer?])
    assert_equal([false, true], [mine.opposes?, theirs.opposes?])
    assert(theirs.opposes?(mine))
    assert_equal([1, "Host"], [mine.pbDirectOpposing.index, mine.pbDirectOpposing.name])
    assert_equal([:guest], mine.battle.player)
    mine.hp = 40
    assert_equal(40, @battle.battlers[1].hp)
    assert(mine == @battle.battlers[1])
  end

  def test_espejo_v21_sprites_pedidos_por_el_motor
    mirror
    assert_equal(:abajo, @battle.scene.sprites["pokemon_1"])
    assert_equal(:texto, @battle.scene.sprites["messageWindow"])
  end

  def test_lockstep_v21_con_elecciones_simbolo
    battle_a, battle_b, results = run_v21(one("Alfa", 1, 60, 80), one("Beta", 2, 60, 70))
    assert_equal(results[:a], results[:b], "decision distinta")
    assert_equal(battle_a.scene.ended, battle_b.scene.ended, "fin distinto")
    assert(battle_a.p2p_rng.count > 0, "el combate v21 no uso el PRNG compartido")
    assert(battle_a.p2p_rng.count == battle_b.p2p_rng.count, "PRNG distinto")
  end

  # Antes: al caer el primero de varios, el motor llamaba a pbSwitchInBetween
  # con un solo argumento y los dos juegos se paraban con un ArgumentError.
  def test_v21_saca_sustituto_al_debilitarse
    battle_a, battle_b, results = run_v21(fake_team_a, fake_team_b)
    assert_equal(results[:a], results[:b], "decision distinta")
    assert([1, 2, 5].include?(results[:a]), "el combate no termino: #{results[:a].inspect}")
    entran = battle_a.events.select { |e| e =~ /\Aentran/ }
    assert(entran.size >= 2, "no salio ningun sustituto: #{battle_a.events.inspect}")
    assert_equal(battle_a.events, battle_b.events, "los dos juegos no sacan lo mismo")
    assert(battle_a.p2p_rng.count == battle_b.p2p_rng.count, "PRNG distinto")
  end

  # Los dos caen a la vez: cada lado elige el suyo y entran en orden de indice.
  def test_v21_doble_debilitado
    battle_a, battle_b, = run_v21(fake_team_a, fake_team_b) do |battle|
      [0, 1].each do |i|
        battle.battlers[i].pbInitialize(battle.pbParty(i)[0], 0)
        battle.battlers[i].hp = 0
        battle.battlers[i].sync
      end
      battle.pbSwitch
    end
    assert_equal(["sale 0:1", "sale 1:1", "entran [0, 1]"], battle_a.events)
    assert_equal(battle_a.events, battle_b.events)
  end

  # Ida y Vuelta, Boton Escape...: v21 omite los argumentos opcionales.
  def test_v21_cambio_a_mitad_de_turno_sin_argumentos_opcionales
    _, _, results = run_v21(fake_team_a, fake_team_b) do |battle|
      [0, 1].each { |i| battle.battlers[i].pbInitialize(battle.pbParty(i)[0], 0) }
      [battle.pbSwitchInBetween(1), battle.pbSwitchInBetween(0, true)]
    end
    assert_equal([1, 1], results[:a])
    assert_equal([1, 1], results[:b])
  end

  # Sin movimientos con PP el juego registra Forcejeo con indice -1: el otro
  # lado lo rechazaba y el combate acababa como "desincronizacion".
  def test_v21_forcejeo
    battle_a, battle_b, = run_v21(one("Alfa", 1, 60, 80), one("Beta", 2, 60, 70)) do |battle|
      [0, 1].each { |i| battle.battlers[i].pbInitialize(battle.pbParty(i)[0], 0) }
      def battle.pbFightMenu(i); pbAutoChooseMove(i); true; end
      battle.pbCommandPhase
    end
    [battle_a, battle_b].each do |battle|
      assert_equal([[:UseMove, -1], [:UseMove, -1]],
                   [0, 1].map { |i| battle.choices[i][0, 2] })
    end
  end

  # Un menu que tira dados (datos del movimiento) solo en un juego.
  def test_v21_los_menus_locales_no_mueven_el_prng_compartido
    battle_a, battle_b, = run_v21(one("Alfa", 1, 60, 80), one("Beta", 2, 60, 70)) do |battle|
      [0, 1].each { |i| battle.battlers[i].pbInitialize(battle.pbParty(i)[0], 0) }
      def battle.pbCommandMenu(i, first = true)
        3.times { pbRandom(100) } if i == 1
        0
      end
      battle.pbCommandPhase
    end
    assert_equal(battle_a.p2p_rng.state, battle_b.p2p_rng.state, "el menu movio el PRNG")
    assert_equal(battle_a.p2p_rng.count, battle_b.p2p_rng.count)
  end

  class FakeBag
    def initialize(*items); @items = items; end
    def has?(item); @items.include?(item); end
  end

  # El juego solo mira la mochila para el indice 0: el invitado no podia.
  def test_v21_mega_aro_del_invitado
    old = $bag
    make_links(:team_a => one("Alfa", 1, 60, 80), :team_b => one("Beta", 2, 60, 70))
    make_ready
    guest = make_v21_battle(@link_b, proc {})
    guest.instance_variable_set(:@mega_rings, [:MEGARING])
    $bag = FakeBag.new(:MEGARING)
    assert(guest.pbHasMegaRing?(1), "el invitado tiene Mega Aro y no puede megaevolucionar")
    $bag = FakeBag.new
    assert(!guest.pbHasMegaRing?(1), "sin Mega Aro no se puede")
  ensure
    $bag = old
  end

  # En v19 el metodo del juego da Mega Aro al lado rival (indice 1 canonico,
  # que para el invitado es el propio): no se puede llamar a super.
  def test_v19_mega_aro_del_invitado_no_hereda_el_aro_del_rival
    had_bag = defined?($bag)
    old_bag = had_bag ? $bag : nil
    had_pbag = defined?($PokemonBag)
    old_pbag = had_pbag ? $PokemonBag : nil
    old_settings = defined?(Settings) ? Settings : nil
    added_settings = old_settings.nil?
    added_rings = false
    begin
      Object.const_set(:Settings, Module.new) if added_settings
      unless Settings.const_defined?(:MEGA_RINGS)
        Settings.const_set(:MEGA_RINGS, [:MEGARING])
        added_rings = true
      end
      bag_class = Class.new do
        def initialize(items); @items = items; end
        def pbHasItem?(item); @items.include?(item); end
      end
      $bag = nil
      fake = Object.new
      fake.extend(P2P::LinkBattle)
      fake.extend(P2P::AnilBattle)
      fake.instance_variable_set(:@p2p_local, 1)
      $PokemonBag = bag_class.new([:MEGARING])
      assert(fake.pbHasMegaRing?(1), "el invitado v19 con Mega Aro deberia poder")
      $PokemonBag = bag_class.new([])
      assert(!fake.pbHasMegaRing?(1), "sin Mega Aro no se puede")
    ensure
      $bag = old_bag if had_bag
      $bag = nil unless had_bag
      if had_pbag
        $PokemonBag = old_pbag
      else
        $PokemonBag = nil
      end
      if added_rings && defined?(Settings) && Settings.const_defined?(:MEGA_RINGS)
        Settings.send(:remove_const, :MEGA_RINGS)
      end
      Object.send(:remove_const, :Settings) if added_settings && defined?(Settings)
    end
  end

  # Array#sample usa el generador global de Ruby, distinto en cada juego.
  def test_v21_dado_trucado_da_los_mismos_golpes
    move_class = Class.new do
      def initialize(battle); @battle = battle; end
      def pbNumHits(_user, _targets); [4, 4, 4, 5, 5, 5].sample; end
    end
    move_class.send(:prepend, P2P::AnilBattle::SyncedHits)
    battle = Struct.new(:p2p_rng)
    hits = (0..1).map do
      rng = P2P::BattleRng.new(1234)
      move = move_class.new(battle.new(rng))
      srand
      (0...40).map { move.pbNumHits(nil, nil) }
    end
    assert_equal(hits[0], hits[1], "los dos juegos dan golpes distintos")
    assert_equal([4, 5], hits[0].uniq.sort)
  end

  private

  # Corre los dos juegos en dos hilos. El bloque (opcional) sustituye a
  # pbStartBattle. Devuelve [anfitrion, invitado, {:a => .., :b => ..}].
  def run_v21(team_a, team_b)
    make_links(:team_a => team_a, :team_b => team_b)
    make_ready
    pump_a = proc { @host.update; @link_a.update; @clock.advance(0.02); Thread.pass }
    pump_b = proc { @guest.update; @link_b.update; @clock.advance(0.02); Thread.pass }
    battle_a = make_v21_battle(@link_a, pump_a)
    battle_b = make_v21_battle(@link_b, pump_b)
    results = {}
    errors = []
    threads = [[:a, battle_a], [:b, battle_b]].map do |name, battle|
      Thread.new do
        begin
          results[name] = block_given? ? yield(battle) : battle.pbStartBattle
        rescue Exception => e
          errors << "#{name}: #{e.class}: #{e.message} #{(e.backtrace || []).first(4).join(' | ')}"
        end
      end
    end
    threads.each do |t|
      unless t.join(30)
        threads.each { |x| x.kill }
        raise "combate v21 colgado"
      end
    end
    raise errors.join(" ; ") unless errors.empty?
    [battle_a, battle_b, results]
  end
end
