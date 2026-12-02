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
    p && p.hp > 0 && !p.isEgg?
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

  class FakeV21MirrorScene
    attr_reader :command_index, :sent_out, :changed, :party_index
    def pbCommandMenu(index, _first); @command_index = index; 0; end
    def pbPartyScreen(index, _lax, _cancel); @party_index = index; 0; end
    def pbSendOutBattlers(list, _start); @sent_out = list; end
    def pbChangePokemon(index, _pkmn); @changed = index; end
  end

  def test_espejo_v21_mapea_los_indices_de_la_escena
    scene = FakeV21MirrorScene.new
    proxy = P2P::SceneMirror::Proxy.new(scene, true)
    proxy.pbCommandMenu(1, true)
    assert_equal(0, scene.command_index, "el menu del invitado debe pedir el indice 0")
    proxy.pbPartyScreen(1, false, false)
    assert_equal(0, scene.party_index, "la pantalla de equipo debe pedir el indice 0")
    proxy.pbSendOutBattlers([[1, :pkmn]], false)
    assert_equal([[0, :pkmn]], scene.sent_out, "el envio debe espejar el indice")
    proxy.pbChangePokemon(1, :pkmn)
    assert_equal(0, scene.changed, "el cambio de sprite debe espejar el indice")
  end

  def test_lockstep_v21_con_elecciones_simbolo
    make_links(:team_a => one("Alfa", 1, 60, 80),
               :team_b => one("Beta", 2, 60, 70))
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
          results[name] = battle.pbStartBattle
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
    assert_equal(results[:a], results[:b], "decision distinta")
    assert_equal(battle_a.scene.ended, battle_b.scene.ended, "fin distinto")
    assert(battle_a.p2p_rng.count > 0, "el combate v21 no uso el PRNG compartido")
    assert(battle_a.p2p_rng.count == battle_b.p2p_rng.count, "PRNG distinto")
  end
end
