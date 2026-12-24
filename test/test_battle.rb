# Tests del combate link (src/p2p/battle.rb y src/p2p/battle_engine.rb).
#
# Sin el juego: una batalla falsa con la API de Essentials que usa el mixin
# (FakeEssentialsBattle) y una escena con guion (FakeBattleScene). Las dos
# simulaciones del lockstep corren en dos hilos SOLO en los tests (el mod no
# usa hilos), conectadas por Session reales sobre transportes falsos.
require "thread"
require File.join(File.dirname(__FILE__), "fake_game")

# --- Reloj y transporte ------------------------------------------------------

class BattleClock
  def initialize
    @now = 5000.0
    @lock = Mutex.new
  end

  def call
    @lock.synchronize { @now }
  end

  def advance(seconds)
    @lock.synchronize { @now += seconds }
  end
end

# FakeTransport con cerrojo (dos hilos) y cortes simulados: durante un corte
# los frames se retienen (como el enlace directo, que reenvia al volver) y
# reconnecting? es verdadero.
class LockedTransport < P2P::Transport::FakeTransport
  attr_accessor :cut

  def initialize
    super
    @lock = Mutex.new
    @held = []
    @cut = false
  end

  def receive_frame(frame)
    @lock.synchronize { super }
  end

  def send_frame(frame)
    raise P2P::ClosedError, "transporte cerrado" if closed?
    if @cut
      @lock.synchronize { @held << frame }
      return true
    end
    flush_held
    super
  end

  def flush_held
    held = nil
    @lock.synchronize { held = @held; @held = [] }
    held.each { |frame| @peer.receive_frame(frame) if @peer }
  end

  def poll
    return [] if @cut
    flush_held
    @lock.synchronize { super }
  end

  def reconnecting?
    @cut
  end
end

# --- Pokemon y codec falsos (doble de P2P::PokemonCodec) ---------------------

class FakeBattleMoveData
  attr_accessor :id, :pp, :totalpp, :power, :accuracy
  def initialize(id, pp, totalpp, power, accuracy)
    @id = id; @pp = pp; @totalpp = totalpp; @power = power; @accuracy = accuracy
  end
end

class FakePkmn
  attr_accessor :name, :species, :level, :hp, :totalhp, :speed, :status,
                :statusCount, :item, :form, :ability, :moves, :egg, :mega
  def initialize(name, species, hp, speed, moves, opts = {})
    @name = name; @species = species; @level = opts[:level] || 50
    @hp = hp; @totalhp = opts[:totalhp] || hp; @speed = speed
    @status = opts[:status] || 0; @statusCount = 0; @item = opts[:item] || 0
    @form = 0; @ability = opts[:ability] || 0; @moves = moves; @egg = false
    @mega = opts[:mega] || 0
  end

  def isEgg?; @egg; end

  def heal
    @hp = @totalhp
    @status = 0
    @moves.each { |m| m.pp = m.totalpp }
  end
end

module FakePokemonCodec
  def self.encode(p)
    moves = p.moves.map { |m| [m.id, m.pp, m.totalpp, m.power, m.accuracy].join(":") }.join("/")
    [p.name, p.species, p.level, p.hp, p.totalhp, p.speed, p.status, p.item,
     p.ability, p.mega, moves].join(",")
  end

  def self.decode(text)
    f = text.to_s.split(",")
    raise P2P::Error, "pokemon falso invalido" unless f.size == 11
    moves = f[10].split("/").map do |m|
      a = m.split(":").map { |x| x.to_i }
      FakeBattleMoveData.new(a[0], a[1], a[2], a[3], a[4])
    end
    FakePkmn.new(f[0], f[1].to_i, f[3].to_i, f[5].to_i, moves,
                 :level => f[2].to_i, :totalhp => f[4].to_i, :status => f[6].to_i,
                 :item => f[7].to_i, :ability => f[8].to_i, :mega => f[9].to_i)
  end
end

def fake_moves(*specs)
  specs.map { |id, power, acc| FakeBattleMoveData.new(id, 10, 10, power, acc || 90) }
end

# Movimientos de la batalla falsa: 50 = Ida y vuelta (cambio a mitad de
# turno), 77 = Hiperrayo (pierde el turno siguiente, eleccion retenida),
# 99 = Huevo magico (rand suelto, como 084:10158), 60 = Toxico (veneno).
def fake_team_a
  [FakePkmn.new("Alfa", 1, 120, 80, fake_moves([1, 40], [50, 20, 100], [99, 30, 100], [60, 0, 85]), :mega => 1),
   FakePkmn.new("Beta", 2, 100, 95, fake_moves([2, 35], [77, 60, 90])),
   FakePkmn.new("Gamma", 3, 90, 60, fake_moves([3, 50, 75]))]
end

def fake_team_b
  [FakePkmn.new("Delta", 4, 110, 80, fake_moves([4, 45], [60, 0, 85], [99, 25, 100])),
   FakePkmn.new("Epsilon", 5, 95, 100, fake_moves([5, 30], [50, 20, 100])),
   FakePkmn.new("Zeta", 6, 130, 50, fake_moves([6, 55, 80], [77, 65, 90]))]
end

# --- Batalla falsa con la API de Essentials ---------------------------------

module FakePBEffects
  SkipTurn = 0
  SkyDrop = 1
  Recharge = 2
end

class FakeBattler
  include P2P::BattleRandHook
  attr_accessor :index, :pokemon, :pokemonIndex, :species, :hp, :totalhp,
                :speed, :status, :statusCount, :moves, :effects, :level,
                :item, :ability, :form, :stages, :turncount, :lastMoveUsed,
                :name, :mega, :fainted

  def initialize(battle, index)
    @battle = battle
    @index = index
    pbInitBlank
  end

  def pbInitBlank
    @pokemon = nil; @pokemonIndex = -1; @species = 0; @hp = 0; @totalhp = 0
    @speed = 0; @status = 0; @statusCount = 0; @moves = []; @level = 0
    @item = 0; @ability = 0; @form = 0; @stages = [0, 0, 0]; @turncount = 0
    @lastMoveUsed = -1; @name = ""; @mega = false; @fainted = true
    @effects = [false, false, 0]
  end

  def pbInitialize(pkmn, index)
    @pokemon = pkmn; @pokemonIndex = index; @species = pkmn.species
    @hp = pkmn.hp; @totalhp = pkmn.totalhp; @speed = pkmn.speed
    @status = pkmn.status; @moves = pkmn.moves; @level = pkmn.level
    @name = pkmn.name; @mega = false; @fainted = false; @turncount = 0
    @effects = [false, false, 0]; @stages = [0, 0, 0]
  end

  def isFainted?; @hp <= 0; end

  # Imita pbThis del juego (081 - PokeBattle_Battler.rb:584): el texto
  # depende de la paridad y del dueno. P2P::BattlerPerspective (incluido
  # aqui abajo) lo reescribe solo cuando el combate espeja la escena.
  def pbThis(lower = false)
    if @battle.pbIsOpposing?(@index)
      "#{@name} rival"
    elsif @battle.pbOwnedByPlayer?(@index)
      @name
    else
      "#{@name} aliado"
    end
  end
  def hasMega?; @pokemon && @pokemon.mega == 1 && !@mega; end
  def isMega?; @mega; end
  def pbAbilitiesOnSwitchIn(onactive); @battle.events << "habilidad #{@index}"; end

  # rand suelto (como el Huevo magico de 084:10158).
  def huevo_magico
    rand(3)
  end

  def sync
    @pokemon.hp = [@hp, 0].max if @pokemon
  end
end

FakeBattler.send(:include, P2P::BattlerPerspective)
P2P::BattlerPerspective.install(FakeBattler)

class FakeEssentialsBattle
  class BattleAbortedException < Exception; end

  attr_reader :scene, :battlers, :party1, :party2, :turncount, :sides, :field,
              :player, :opponent, :events, :exp_calls
  attr_accessor :decision, :choices, :megaEvolution, :doublebattle,
                :internalbattle, :weather, :weatherduration, :shiftStyle,
                :endspeech, :items, :environment, :battlescene,
                :party1order, :party2order, :fullparty1, :fullparty2

  FakeSide = Struct.new(:effects)

  def initialize(scene, p1, p2, player, opponent)
    @scene = scene; @party1 = p1; @party2 = p2; @player = player
    @opponent = opponent; @decision = 0; @turncount = 0; @doublebattle = false
    @internalbattle = true; @weather = 0; @weatherduration = 0
    @party1order = (0...12).to_a; @party2order = (0...12).to_a
    @battlers = (0...4).map { |i| FakeBattler.new(self, i) }
    @choices = [[0, 0, nil, -1], [0, 0, nil, -1], [0, 0, nil, -1], [0, 0, nil, -1]]
    @megaEvolution = [[-1], [-1]]
    @sides = [FakeSide.new([0, 0]), FakeSide.new([0, 0])]
    @field = FakeSide.new([0])
    @events = []
    @exp_calls = 0
  end

  def pbRandom(x); Kernel.rand(x); end
  def pbAbort; raise BattleAbortedException, "abortado"; end
  def pbIsOpposing?(i); (i % 2) == 1; end
  def pbIsDoubleBattler?(i); i >= 2; end
  def pbGetOwnerIndex(i); 0; end

  # Como 085 - PokeBattle_Battle.rb: pbOwnedByPlayer? para pbThis.
  def pbOwnedByPlayer?(index)
    return false if pbIsOpposing?(index)
    return false if @player.is_a?(Array) && index == 2
    true
  end
  def pbParty(i); (i % 2) == 0 ? @party1 : @party2; end
  def pbCommandMenu(i); @scene.pbCommandMenu(i); end
  def pbDisplay(m); @scene.pbDisplayMessage(m); end
  def pbDisplayBrief(m); @scene.pbDisplayMessage(m, true); end
  def pbDisplayPaused(m); @scene.pbDisplayPausedMessage(m); end
  def pbDisplayConfirm(m); @scene.pbDisplayConfirmMessage(m); end
  def pbGainEXP; @exp_calls += 1; end

  def pbCanShowCommands?(i)
    b = @battlers[i]
    return false if b.isFainted?
    return false if b.effects[FakePBEffects::Recharge] > 0
    true
  end

  def pbCanChooseMove?(i, idx, msgs, sleeptalk = false)
    m = @battlers[i].moves[idx]
    m && m.pp > 0
  end

  def pbCanShowFightMenu?(i)
    pbCanShowCommands?(i) && (0...4).any? { |k| pbCanChooseMove?(i, k, false) }
  end

  def pbRegisterMove(i, idx, msgs = true)
    return false unless pbCanChooseMove?(i, idx, msgs)
    @choices[i] = [1, idx, @battlers[i].moves[idx], -1]
    true
  end

  def pbRegisterTarget(i, t); @choices[i][3] = t; true; end

  def pbAutoChooseMove(i, msgs = true)
    @choices[i] = [1, -1, :struggle, -1]
  end

  def pbRegisterMegaEvolution(i)
    @megaEvolution[pbIsOpposing?(i) ? 1 : 0][0] = i
  end

  def pbCanSwitchLax?(i, idx, msgs)
    p = pbParty(i)[idx]
    return false if p.nil? || p.hp <= 0 || p.isEgg?
    return false if @battlers[i].pokemonIndex == idx && !@battlers[i].isFainted?
    true
  end

  def pbCanSwitch?(i, idx, msgs, ignore = false); pbCanSwitchLax?(i, idx, msgs); end

  def pbRegisterSwitch(i, idx)
    return false unless pbCanSwitch?(i, idx, false)
    @choices[i] = [2, idx, nil, -1]
    true
  end

  def pbCanChooseNonActive?(i)
    (0...pbParty(i).length).any? { |k| pbCanSwitchLax?(i, k, false) }
  end

  def pbGetLastPokeInTeam(i); pbParty(i).length - 1; end

  def pbRecallAndReplace(i, newpoke, name = -1, bp = false, mb = false)
    @battlers[i].sync
    @battlers[i].pbInitialize(pbParty(i)[newpoke], newpoke)
    @events << "sale #{i}:#{newpoke}"
  end

  def pbJudge
    a = @party1.all? { |p| p.hp <= 0 }
    b = @party2.all? { |p| p.hp <= 0 }
    @decision = 5 if a && b
    @decision = 1 if b && !a
    @decision = 2 if a && !b
  end

  def pbPriority
    list = [@battlers[0], @battlers[1]]
    if list[0].speed == list[1].speed
      list.reverse! if pbRandom(2) == 0
    elsif list[1].speed > list[0].speed
      list.reverse!
    end
    list
  end

  def pbStartBattle(canlose = false)
    begin
      pbStartBattleCore(canlose)
    rescue BattleAbortedException
      @decision = 0
      @scene.pbEndBattle(@decision)
    end
    @decision
  end

  def pbStartBattleCore(canlose)
    @battlers[0].pbInitialize(@party1[0], 0)
    @battlers[1].pbInitialize(@party2[0], 0)
    loop do
      pbCommandPhase
      break if @decision > 0
      pbAttackPhase
      break if @decision > 0
      pbEndOfRoundPhase
      break if @decision > 0
      @turncount += 1
      if @turncount > 300
        @decision = 5
        break
      end
    end
    pbEndOfBattle(canlose)
  end

  def pbCommandPhase
    raise "sin mixin: la IA no deberia decidir en un combate link"
  end

  def pbAttackPhase
    order = pbPriority
    order.each do |b|
      side = pbIsOpposing?(b.index) ? 1 : 0
      if @megaEvolution[side][0] == b.index && b.hasMega?
        b.mega = true
        @megaEvolution[side][0] = -2
        @events << "mega #{b.index}"
      end
    end
    order.each do |b|
      next if b.isFainted?
      if b.effects[FakePBEffects::Recharge] > 0
        b.effects[FakePBEffects::Recharge] -= 1
        next
      end
      choice = @choices[b.index]
      if choice[0] == 2 || choice[0] == :SwitchOut
        pbRecallAndReplace(b.index, choice[1], choice[1])
        next
      end
      next unless choice[0] == 1 || choice[0] == :UseMove
      target = @battlers[1 - b.index]
      next if target.isFainted?
      move = choice[1] >= 0 ? b.moves[choice[1]] : nil
      power = move ? move.power : 20
      acc = move ? move.accuracy : 100
      move.pp -= 1 if move
      b.lastMoveUsed = move ? move.id : -1
      if pbRandom(100) >= acc
        @events << "falla #{b.index}"
        next
      end
      dmg = power + pbRandom(power / 2 + 1)
      dmg *= 2 if pbRandom(16) == 0
      dmg = (dmg * 3) / 2 if b.mega
      dmg += b.huevo_magico * 7 if move && move.id == 99
      target.status = 1 if move && move.id == 60 && target.status == 0
      target.hp -= dmg
      @events << "golpe #{b.index}:#{dmg}"
      if target.isFainted?
        target.hp = 0
        target.sync
        pbGainEXP
      end
      b.effects[FakePBEffects::Recharge] = 1 if move && move.id == 77
      if move && move.id == 50 && !b.isFainted? && pbCanChooseNonActive?(b.index)
        pick = pbSwitchInBetween(b.index, true, false)
        pbRecallAndReplace(b.index, pick, pick) if pick >= 0
      end
    end
    pbSwitch
  end

  def pbEndOfRoundPhase
    order = pbPriority
    order.each do |b|
      next if b.isFainted? || b.status != 1
      b.hp -= [b.totalhp / 8, 1].max
      if b.isFainted?
        b.hp = 0
        b.sync
      end
    end
    @battlers.each { |b| b.sync if b.pokemon }
    pbSwitch
  end

  def pbEndOfBattle(canlose)
    raise "sin mixin: el fin original tocaria la partida"
  end
end

class FakeLinkBattle < FakeEssentialsBattle
  include P2P::LinkBattle
end

# PBEffects falso para el mixin (SkipTurn/SkyDrop). Solo si no existe.
PBEffects = FakePBEffects unless defined?(PBEffects)

# Escena con guion: cada accion del jugador sale de una lista.
#   [:fight, n] [:mega, n] [:switch, n] [:bag] [:run, si] [:replace, n]
#   [:answer, i] (pbShowCommands) y [:hook, proc] (se ejecuta al empezar
#   la fase de comandos).
class FakeBattleScene
  attr_reader :messages, :waits, :wait_texts, :ended, :battle
  attr_accessor :pump, :script, :p2p_environment

  # Llamadas registradas con sus indices tal cual llegaron a la escena: con
  # el espejo del invitado deben llegar ya traducidos (0 abajo).
  attr_reader :command_calls, :fight_calls, :switch_calls, :start_battles

  def initialize(script, pump = nil)
    @script = script.dup
    @pump = pump
    @messages = []
    @waits = 0
    @wait_texts = []
    @ended = nil
    @pending_fight = nil
    @command_calls = []
    @fight_calls = []
    @switch_calls = []
    @start_battles = []
  end

  def battle=(battle); @battle = battle; end

  def next_action(kinds)
    action = @script.shift
    raise "guion agotado (se pedia #{kinds.inspect})" unless action
    unless kinds.include?(action[0])
      raise "guion: se esperaba #{kinds.inspect} y llego #{action.inspect}"
    end
    action
  end

  def pbBeginCommandPhase
    while @script.first && @script.first[0] == :hook
      @script.shift[1].call(@battle)
    end
  end

  def pbResetCommandIndices; end

  def pbCommandMenu(i)
    @command_calls << i
    action = next_action([:fight, :mega, :switch, :bag, :run, :back, :cancel_menu])
    case action[0]
    when :fight, :mega
      @pending_fight = action
      0
    when :switch
      @pending_switch = action[1]
      2
    when :bag then 1
    when :run
      @confirm = action[1]
      3
    when :back
      # Elige Luchar y luego B en la lista de movimientos.
      @pending_fight = [:back]
      0
    when :cancel_menu then -1   # B en el menu de accion: no confirma nada
    end
  end

  def pbFightMenu(i)
    @fight_calls << i
    action = @pending_fight
    @pending_fight = nil
    return -1 unless action
    return -1 if action[0] == :back
    @battle.pbRegisterMegaEvolution(i) if action[0] == :mega
    action[1]
  end

  def pbSwitch(index, lax, cancancel)
    @switch_calls << index
    if @pending_switch
      pick = @pending_switch
      @pending_switch = nil
      return pick
    end
    next_action([:replace])[1]
  end

  def pbShowCommands(msg, commands, default)
    @messages << msg
    next_action([:answer])[1]
  end

  def pbDisplayMessage(msg, brief = false); @messages << msg; end
  def pbDisplayPausedMessage(msg); @messages << msg; end

  def pbDisplayConfirmMessage(msg)
    @messages << msg
    answer = @confirm
    @confirm = nil
    answer ? true : false
  end

  def pbEndBattle(result); @ended = result; end

  # Como en el juego (088 - PokeBattle_Scene.rb:1791): la escena recibe el
  # combate (o su View espejada) aqui.
  def pbStartBattle(battle); @start_battles << battle; end

  def pbTrainerBattleSuccess; @messages << "musica de victoria"; end

  def p2p_wait_frame(text)
    @waits += 1
    @wait_texts << text if @wait_texts.last != text
    @pump.call if @pump
  end

  def p2p_wait_done; end
end

class FakeTrainer
  attr_accessor :name, :trainertype, :id, :party
  def initialize(name); @name = name; @trainertype = 1; @id = 0; @party = []; end
end

# --- Montaje de dos jugadores conectados -------------------------------------

module BattleRig
  def identity(name, id)
    { "name" => name, "trainer_id" => id, "trainertype" => 3, "gender" => 0 }
  end

  # Dos sesiones conectadas y un BattleLink en cada lado.
  def make_links(opts = {})
    @clock = BattleClock.new
    @logs = []
    @log_lock = Mutex.new
    logger = proc { |line| @log_lock.synchronize { @logs << line } }
    @ta = LockedTransport.new
    @tb = LockedTransport.new
    @ta.peer = @tb
    @tb.peer = @ta
    timeout = opts[:timeout] || 100000.0
    @host = P2P::Session.new(@ta, identity("Rojo", 11), :role => :host,
      :logger => logger, :clock => @clock, :timeout => timeout)
    @guest = P2P::Session.new(@tb, identity("Azul", 22), :role => :guest,
      :logger => logger, :clock => @clock, :timeout => timeout)
    @host.start
    @guest.start
    4.times { @guest.update; @host.update }
    raise "sin handshake" unless @host.connected? && @guest.connected?
    team_a = opts[:team_a] || fake_team_a
    team_b = opts[:team_b] || fake_team_b
    @party_a = team_a
    @party_b = team_b
    nonce_a = [101, 7001, 7002, 7003]
    nonce_b = [202, 8001, 8002, 8003]
    @link_a = P2P::BattleLink.new(@host, :log => logger, :clock => @clock, :codec => FakePokemonCodec,
      :nonce => proc { nonce_a.shift || 1 },
      :team_provider => proc { P2P::BattleTeam.encode(team_a, FakePokemonCodec) })
    @link_b = P2P::BattleLink.new(@guest, :log => logger, :clock => @clock, :codec => FakePokemonCodec,
      :nonce => proc { nonce_b.shift || 1 },
      :team_provider => proc { P2P::BattleTeam.encode(team_b, FakePokemonCodec) })
  end

  def pump_all(times = 3)
    times.times do
      @host.update
      @guest.update
      @link_a.update
      @link_b.update
    end
  end

  def make_ready
    assert(@link_a.challenge!, "no se pudo retar")
    pump_all
    assert(@link_b.incoming?, "el invitado no recibio el reto")
    assert(@link_b.answer!(true), "no se pudo aceptar")
    pump_all(4)
    assert(@link_a.ready?, "anfitrion no listo: #{@link_a.state} #{@link_a.result.inspect}")
    assert(@link_b.ready?, "invitado no listo: #{@link_b.state} #{@link_b.result.inspect}")
  end

  # Crea la batalla de un lado como BattleGame.run: equipos decodificados
  # (copias), curados, ajustados al nivel de las reglas, y el mixin
  # configurado. Con :mirror, la escena del invitado va detras del Proxy de
  # SceneMirror y su combate es la View (como en el juego real).
  def make_battle(link, script, pump, opts = {})
    setup = link.setup
    host_party = P2P::BattleTeam.decode(setup[:host_team], FakePokemonCodec)
    guest_party = P2P::BattleTeam.decode(setup[:guest_team], FakePokemonCodec)
    [host_party, guest_party].each { |party| party.each { |p| p.heal } }
    nivel = opts[:level].to_i
    if nivel > 0
      P2P::BattleLink.scale_party(host_party, nivel)
      P2P::BattleLink.scale_party(guest_party, nivel)
    end
    scene = FakeBattleScene.new(script, pump)
    real_scene = scene
    mirror = opts[:mirror] ? true : false
    scene = P2P::SceneMirror::Proxy.new(scene, mirror) if mirror
    battle = FakeLinkBattle.new(scene, host_party, guest_party,
                                FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
    real_scene.battle = (mirror ? P2P::SceneMirror::View.new(battle) : battle)
    battle.p2p_setup(link, { :seed => setup[:seed], :local_index => setup[:local_index],
                             :names => { 0 => "Rojo", 1 => "Azul" }, :clock => @clock,
                             :end_wait => 30.0, :mirror => mirror }.merge(opts))
    battle.internalbattle = false
    link.begin!
    battle
  end

  # Corre las dos simulaciones en paralelo (hilos de test).
  def run_pair(script_a, script_b, opts = {})
    pump_a = proc { @host.update; @link_a.update; opts[:on_pump].call if opts[:on_pump]; @clock.advance(0.02); Thread.pass }
    pump_b = proc { @guest.update; @link_b.update; @clock.advance(0.02); Thread.pass }
    @battle_a = make_battle(@link_a, script_a, pump_a, opts[:battle_opts] || {})
    @battle_b = make_battle(@link_b, script_b, pump_b,
                            (opts[:battle_opts] || {}).merge(opts[:battle_opts_b] || {}))
    results = {}
    errors = []
    threads = [[:a, @battle_a], [:b, @battle_b]].map do |name, battle|
      Thread.new do
        begin
          results[name] = battle.pbStartBattle(true)
        rescue Exception => e
          errors << "#{name}: #{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(' | ')}"
        end
      end
    end
    threads.each do |t|
      unless t.join(60)
        threads.each { |x| x.kill }
        raise "las simulaciones se colgaron; esperas a=#{@battle_a.scene.waits} " +
              "b=#{@battle_b.scene.waits} log=#{@logs.last(5).inspect}"
      end
    end
    raise errors.join(" ; ") unless errors.empty?
    results
  end
end

# --- Tests ------------------------------------------------------------------

class TestBattleRng < TinyTest::Case
  def test_misma_semilla_misma_secuencia_y_rangos
    a = P2P::BattleRng.new(12345)
    b = P2P::BattleRng.new(12345)
    xs = (1..200).map { a.rand(100) }
    ys = (1..200).map { b.rand(100) }
    assert_equal(xs, ys)
    assert(xs.all? { |x| x >= 0 && x < 100 }, "rand(100) fuera de rango")
    assert(xs.uniq.size > 50, "secuencia poco variada")
    assert_equal(200, a.count)
    c = P2P::BattleRng.new(12346)
    assert((1..20).map { c.rand(1000) } != (1..20).map { P2P::BattleRng.new(12345).rand(1000) })
  end

  def test_vector_fijo_xorshift32
    # Primeros valores de xorshift32 con semilla 1 (Marsaglia 2003): si
    # cambian, dos versiones del mod ya no se entenderian.
    r = P2P::BattleRng.new(1)
    assert_equal([270369, 67634689, 2647435461], [r.next32, r.next32, r.next32])
  end

  def test_firmas_del_rand_del_juego
    r = P2P::BattleRng.new(99)
    v = r.rand(3..5)
    assert(v >= 3 && v <= 5)
    w = r.rand(10, 20)
    assert(w >= 10 && w < 20)
    f = r.rand
    assert(f.is_a?(Float) && f >= 0 && f < 1)
    assert(r.rand(0).is_a?(Float))
    assert_equal(0, r.rand(1))
    assert(r.rand(2.9) < 2, "rand(Float) trunca como Ruby 1.8")
    s = P2P::BattleRng.new(0)
    assert(s.state != 0, "semilla 0 no debe dejar el xorshift parado")
  end

  def test_hook_de_rand_suelto_usa_el_prng_de_su_batalla
    scene = FakeBattleScene.new([])
    battle = FakeLinkBattle.new(scene, fake_team_a, fake_team_b, nil, nil)
    battle.p2p_setup(nil, :seed => 777, :local_index => 0)
    battler = battle.battlers[0]
    copy = P2P::BattleRng.new(777)
    assert_equal(copy.rand(3), battler.huevo_magico)
    assert_equal(1, battle.p2p_rng.count)
    # Fuera de un combate link: rand de siempre, el PRNG no se mueve.
    normal = FakeEssentialsBattle.new(scene, fake_team_a, fake_team_b, nil, nil)
    x = normal.battlers[0].huevo_magico
    assert(x >= 0 && x < 3)
  end
end

class TestBattleProtocol < TinyTest::Case
  def test_mensajes_battle_ida_y_vuelta_y_tamano
    samples = {
      P2P::Protocol::BATTLE_CHALLENGE => { "id" => 99, "format" => "singles",
        "rules" => P2P::BattleLink::RULES, "nonce" => 2147483647, "mod" => P2P::MOD_VERSION },
      P2P::Protocol::BATTLE_ACCEPT => { "id" => 99, "ok" => 1, "nonce" => 5, "reason" => "" },
      P2P::Protocol::BATTLE_SEED => { "id" => 99, "seed" => 4294967295, "host_team" => "0011aabb",
        "guest_team" => "ffeeddcc" },
      P2P::Protocol::BATTLE_CHOICE => { "id" => 99, "seq" => 123, "battler" => 1, "kind" => 1,
        "a" => 3, "b" => -1, "c" => 1 },
      P2P::Protocol::BATTLE_HASH => { "id" => 99, "turn" => 7, "hash" => "deadbeef",
        "parts" => (["x=12345678"] * 12).join(",") },
      P2P::Protocol::BATTLE_END => { "id" => 99, "reason" => 2, "decision" => 1,
        "hash" => "deadbeef", "text" => "Rojo se ha rendido" }
    }
    samples.each do |type, values|
      frame = P2P::Protocol.encode_message(type, values)
      assert(frame.size < P2P::Link::MAX_FRAME - 100, "#{type} no cabe en un datagrama")
      decoded_type, decoded = P2P::Protocol.decode_frame(frame)
      assert_equal(type, decoded_type)
      values.each { |k, v| assert_equal(v, decoded[k], "#{type}.#{k}") }
    end
  end

  def test_tipos_registrados_en_la_base_comun
    [P2P::Protocol::BATTLE_CHALLENGE, P2P::Protocol::BATTLE_ACCEPT, P2P::Protocol::BATTLE_SEED,
     P2P::Protocol::BATTLE_CHOICE, P2P::Protocol::BATTLE_HASH, P2P::Protocol::BATTLE_END].each do |t|
      assert(P2P::Protocol.app_type?(t), "#{t} sin registrar")
      assert(!P2P::Protocol.bulk_type?(t), "#{t} debe llevar esquema")
    end
    assert(P2P::Protocol.bulk_type?(P2P::Protocol::BATTLE_TEAM), "el equipo es un blob")
    assert_equal(36, P2P::Protocol::BATTLE_TEAM)
    assert(P2P::Protocol::BATTLE_TYPES.all? { |t| t >= 30 && t <= 39 }, "rango del combate: 30-39")
  end

  # Los mensajes del combate quedan en el buzon de la sesion (base comun)
  # y BattleLink#poll_inbox los saca; los demas tipos se quedan.
  def test_buzon_de_la_sesion_y_equipo_por_trozos
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b; b.peer = a
    clock = BattleClock.new
    host = P2P::Session.new(a, {"name" => "H"}, :role => :host, :clock => clock)
    guest = P2P::Session.new(b, {"name" => "G"}, :role => :guest, :clock => clock)
    host.start; guest.start
    3.times { guest.update; host.update }
    assert(guest.send_message(P2P::Protocol::BATTLE_CHOICE, "id" => 1, "seq" => 2,
      "battler" => 1, "kind" => 1, "a" => 0, "b" => -1, "c" => 0))
    big = "x" * 2500
    assert(guest.send_bulk(P2P::Protocol::BATTLE_TEAM, big))
    assert(b.sent.all? { |f| f.size <= P2P::Link::MAX_FRAME },
           "ningun frame del equipo supera el tope del enlace")
    host.update
    got = host.take(P2P::Protocol::BATTLE_TYPES)
    assert_equal([P2P::Protocol::BATTLE_CHOICE, P2P::Protocol::BATTLE_TEAM], got.map { |t, v| t })
    assert_equal(2, got[0][1]["seq"])
    assert_equal(big, got[1][1])
    assert(host.connected?)
  end
end

class TestBattleTeamAndDigest < TinyTest::Case
  def test_equipo_ida_y_vuelta_son_copias_y_valida
    team = fake_team_a
    team << FakePkmn.new("Huevo", 9, 10, 10, fake_moves([1, 1]))
    team.last.egg = true
    blob = P2P::BattleTeam.encode(team, FakePokemonCodec)
    back = P2P::BattleTeam.decode(blob, FakePokemonCodec)
    assert_equal(3, back.size, "los huevos no combaten")
    assert_equal(["Alfa", "Beta", "Gamma"], back.map { |p| p.name })
    back[0].hp = 1
    assert_equal(120, team[0].hp, "la copia no debe tocar el original")
    bad = blob.dup
    bad[7, 1] = [9].pack("C")
    begin
      P2P::BattleTeam.decode(bad, FakePokemonCodec)
      raise "debia fallar"
    rescue P2P::Error
    end
    begin
      P2P::BattleTeam.decode(blob + "x", FakePokemonCodec)
      raise "debia fallar"
    rescue P2P::Error
    end
  end

  def test_hash_estable_y_partes_distintas
    scene = FakeBattleScene.new([])
    one = FakeLinkBattle.new(scene, fake_team_a, fake_team_b, nil, nil)
    two = FakeLinkBattle.new(scene, fake_team_a, fake_team_b, nil, nil)
    [one, two].each do |b|
      b.p2p_setup(nil, :seed => 5, :local_index => 0)
      b.battlers[0].pbInitialize(b.party1[0], 0)
      b.battlers[1].pbInitialize(b.party2[0], 0)
    end
    h1, s1, = P2P::BattleDigest.compute(one, one.p2p_rng)
    h2, s2, = P2P::BattleDigest.compute(two, two.p2p_rng)
    assert_equal(h1, h2)
    two.battlers[1].hp -= 1
    h3, s3, = P2P::BattleDigest.compute(two, two.p2p_rng)
    assert(h1 != h3)
    assert_equal(["b1"], P2P::BattleDigest.diff(s1, s3))
    two.p2p_rng.rand(2)
    h4, s4, = P2P::BattleDigest.compute(two, two.p2p_rng)
    assert(P2P::BattleDigest.diff(s3, s4).include?("rng"))
  end

  # Con el codec REAL de la base (P2P::PokemonCodec) y el PokeBattle_Pokemon
  # falso de test/fake_game.rb: los dos lados decodifican lo mismo y el hash
  # del combate sale igual.
  def test_equipo_con_el_codec_real_mismo_hash_en_los_dos_lados
    team = [PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 30), fake_full_pokemon]
    blob = P2P::BattleTeam.encode(team)
    one = P2P::BattleTeam.decode(blob)
    two = P2P::BattleTeam.decode(blob)
    assert_equal(2, one.size)
    assert(!one[0].equal?(team[0]), "debe ser una copia")
    texts = [one, two].map { |party| party.map { |p| P2P::BattleDigest.pokemon(p) }.join("|") }
    assert_equal(texts[0], texts[1])
    assert_equal(team[0].species, one[0].species)
    assert_equal(team[0].totalhp, one[0].totalhp, "calcStats al decodificar")
  end

  def test_volcado_sin_object_id
    # En Ruby 1.8.7 Object#id existe y da el object_id: no debe salir.
    obj = Object.new
    assert_equal("Object", P2P::BattleDigest.dump(obj))
    assert_equal("FakeBattleMoveData#7", P2P::BattleDigest.dump(FakeBattleMoveData.new(7, 1, 1, 1, 1)))
  end
end

class TestBattleLinkFlow < TinyTest::Case
  include BattleRig

  def test_reto_aceptado_equipos_y_misma_semilla
    make_links
    make_ready
    sa = @link_a.setup
    sb = @link_b.setup
    assert_equal(sa[:seed], sb[:seed])
    assert_equal(sa[:host_team], sb[:host_team])
    assert_equal(sa[:guest_team], sb[:guest_team])
    assert_equal(0, sa[:local_index])
    assert_equal(1, sb[:local_index])
    assert_equal(1, @host.stats[:bulk_sent], "el equipo va por la base comun (send_bulk)")
    assert_equal(1, @host.stats[:bulk_received])
    assert_equal(0, @host.inbox_size, "el combate vacia su buzon")
    expected = P2P::BattleDigest.fnv("101:7001:202").to_i(16)
    assert_equal(expected, sa[:seed], "la semilla sale del id y de los dos nonces")
  end

  def test_reto_rechazado
    make_links
    @link_a.challenge!
    pump_all
    @link_b.answer!(false)
    pump_all
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "rechazado")
  end

  # --- Regla de niveles (docs/combate.md) ------------------------------------

  def test_reglas_se_leen_con_y_sin_nivel
    parse = P2P::BattleLink.method(:parse_rules)
    base = parse.call("heal=1;items=0;mega=1")
    assert_equal(0, base["level"], "sin level vale como estan")
    assert_equal(50, parse.call("heal=1;items=0;mega=1;level=50")["level"])
    assert_equal(100, parse.call("heal=1;items=0;mega=1;level=100")["level"])
    assert_equal(0, parse.call("heal=1;items=0;mega=1;level=0")["level"])
    assert_nil(parse.call("heal=1;items=0;mega=1;level=55"), "nivel raro: reglas de otra version")
    assert_nil(parse.call("heal=0;items=0;mega=1"), "regla que cambia la cura no se acepta")
    assert_nil(parse.call("nivel=50"), "sin las reglas comunes no se acepta")
  end

  def test_reto_con_nivel_viaja_y_el_invitado_lo_ve
    make_links
    assert(@link_a.challenge!(50), "no se pudo retar a nivel 50")
    pump_all
    assert(@link_b.incoming?, "el invitado no recibio el reto")
    assert_equal(50, @link_b.incoming_info[:level], "el invitado no ve la eleccion")
    assert(@logs.any? { |l| l.include?("nivel 50") }, "el log debe decir el nivel")
    @link_b.answer!(true)
    pump_all(4)
    assert_equal(50, @link_a.setup[:level])
    assert_equal(50, @link_b.setup[:level])
    make_links
    assert(@link_a.challenge!(100))
    pump_all
    assert(@link_b.answer!(true))
    pump_all(4)
    assert_equal(100, @link_a.setup[:level])
    assert_equal(100, @link_b.setup[:level])
  end

  def test_reto_como_estan_mantiene_las_reglas_de_la_beta_2
    make_links
    assert(@link_a.challenge!(0))
    pump_all
    assert(@link_b.incoming?)
    assert_equal(0, @link_b.incoming_info[:level])
    make_links
    assert(@link_a.challenge!(nil), "sin elegir nivel vale como estan")
    pump_all
    assert(@link_b.incoming?)
    assert_equal(0, @link_b.incoming_info[:level])
  end

  def test_reto_con_reglas_de_otra_version_se_rechaza
    make_links
    @guest.send_message(P2P::Protocol::BATTLE_CHALLENGE, "id" => 555, "format" => "singles",
      "rules" => "heal=1;items=0;mega=1;level=55", "nonce" => 1, "mod" => "x")
    pump_all
    assert_equal(:idle, @link_b.state, "no debe aceptar reglas que no entiende")
    assert(@logs.any? { |l| l.include?("reglas distintas") })
  end

  def test_ajustar_nivel_solo_toca_las_copias
    equipo = fake_team_a
    equipo.each_with_index { |p, i| p.level = 20 + i }
    antes = equipo.map { |p| p.level }
    copia = equipo.map { |p| FakePokemonCodec.decode(FakePokemonCodec.encode(p)) }
    P2P::BattleLink.scale_party(copia, 50)
    assert_equal([50] * copia.size, copia.map { |p| p.level }, "las copias se ajustan")
    assert_equal(antes, equipo.map { |p| p.level }, "el equipo original no se toca")
    P2P::BattleLink.scale_party(copia, 0)
    assert_equal([50] * copia.size, copia.map { |p| p.level }, "nivel 0 no cambia nada")
    P2P::BattleLink.scale_party(copia, nil)
    assert_equal([50] * copia.size, copia.map { |p| p.level })
  end

  def test_reto_sin_respuesta_caduca
    make_links
    @link_a.challenge!
    pump_all
    @clock.advance(P2P::BattleLink::CHALLENGE_TIMEOUT + 1)
    pump_all
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "no respondio")
    assert_equal(:over, @link_b.state, "el retado debe enterarse de la cancelacion")
  end

  def test_retos_cruzados_gana_el_del_anfitrion
    make_links
    @link_a.challenge!
    @link_b.challenge!
    pump_all
    assert_equal(:challenging, @link_a.state)
    assert(@link_b.incoming?, "el invitado debe atender el reto del anfitrion")
  end

  def test_ocupado_rechaza_otro_reto
    make_links
    make_ready
    @guest.send_message(P2P::Protocol::BATTLE_CHALLENGE, "id" => 555, "format" => "singles",
      "rules" => P2P::BattleLink::RULES, "nonce" => 1, "mod" => "x")
    pump_all
    assert(@link_a.ready?, "un segundo reto no debe romper el combate preparado")
  end

  def test_equipo_no_valido_del_otro_para_la_preparacion
    make_links
    @link_b.team_provider = proc { P2P::BattleTeam::MAGIC + [1].pack("C") + [3].pack("N") + "xyz" }
    @link_a.challenge!
    pump_all
    @link_b.answer!(true)
    pump_all(4)
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "no es valido")
    assert_equal(:over, @link_b.state, "el otro debe enterarse")
    assert(@logs.any? { |l| l.include?("NO valido") })
  end

  def test_desconexion_durante_la_preparacion
    make_links
    @link_a.challenge!
    pump_all
    @ta.close
    pump_all
    assert_equal(:over, @link_a.state)
    assert_include(@link_a.result[:text], "conexion")
  end
end

# --- Espejo de la escena del invitado (Fase 4, docs/combate.md) --------------

class RecordingScene
  attr_reader :calls

  def initialize(returns = {})
    @calls = []
    @returns = returns
  end

  def method_missing(method, *args)
    @calls << [method, *args]
    @returns[method]
  end

  def respond_to?(method, include_private = false)
    true
  end
end

class TestSceneMirror < TinyTest::Case
  # Battle de prueba con combatientes reales y mixin, como el invitado.
  def batalla_espejada
    scene = FakeBattleScene.new([])
    battle = FakeLinkBattle.new(scene, fake_team_a, fake_team_b,
                                FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
    battle.battlers[0].pbInitialize(fake_team_a[0], 0)
    battle.battlers[1].pbInitialize(fake_team_b[0], 0)
    battle.battlers[2].pbInitialize(fake_team_a[1], 1)
    battle.battlers[3].pbInitialize(fake_team_b[1], 1)
    battle.p2p_setup(nil, :seed => 1, :local_index => 1, :mirror => true)
    [battle, scene]
  end

  def test_mapa_de_indices_y_es_involucion
    assert_equal(1, P2P::SceneMirror.map_index(0))
    assert_equal(0, P2P::SceneMirror.map_index(1))
    assert_equal(3, P2P::SceneMirror.map_index(2))
    assert_equal(2, P2P::SceneMirror.map_index(3))
    assert_equal(9, P2P::SceneMirror.map_index(9))
    (0..3).each do |i|
      assert_equal(i, P2P::SceneMirror.map_index(P2P::SceneMirror.map_index(i)))
    end
  end

  def test_la_view_del_invitado_abajo_va_el_y_su_equipo
    battle, _ = batalla_espejada
    view = P2P::SceneMirror::View.new(battle)
    abajo = view.battlers[0]
    assert_equal(0, abajo.index, "el de abajo se ve con el indice 0")
    assert(abajo.battler.equal?(battle.battlers[1]), "abajo va el combatiente real del invitado")
    arriba = view.battlers[1]
    assert_equal(1, arriba.index)
    assert(arriba.battler.equal?(battle.battlers[0]), "arriba va el del anfitrion")
    assert_equal("Azul", view.player.name, "el entrenador de abajo es el del invitado")
    assert_equal("Rojo", view.opponent.name, "el de arriba es el anfitrion")
    assert_equal("Azul", view.pbPlayer.name)
    assert(view.party1.equal?(battle.party2), "el equipo de abajo es el del invitado")
    assert(view.party2.equal?(battle.party1))
    assert(view.party1order.equal?(battle.party2order))
    assert(view.party1order.is_a?(Array))
    # La paridad se conserva: abajo no es rival, arriba si (como en pantalla).
    assert_equal(false, view.pbIsOpposing?(0))
    assert_equal(true, view.pbIsOpposing?(1))
    assert(view.pbParty(0).equal?(battle.party2), "el menu de equipo muestra el del invitado")
    assert(view.pbParty(1).equal?(battle.party1))
    # Todo lo demas se delega en el combate real.
    assert_equal(battle.decision, view.decision)
    assert_equal(battle.doublebattle, view.doublebattle)
    assert(view.battle.equal?(battle))
  end

  def test_la_view_traduce_las_llamadas_con_indice
    battle, _ = batalla_espejada
    view = P2P::SceneMirror::View.new(battle)
    # Mega para el de abajo (pantalla 0) => combatiente real 1.
    view.pbRegisterMegaEvolution(0)
    assert_equal(1, battle.megaEvolution[1][0], "el mega del invitado se registra en su indice real")
    # Cambio valido para el de abajo: la comprobacion usa el indice real.
    assert(view.pbCanSwitchLax?(0, 1, false), "el cambio se comprueba sobre el invitado")
    assert(!view.pbCanSwitch?(0, 0, false), "el que ya esta en combate no vale")
  end

  def test_el_proxy_traduce_lo_que_el_motor_pide_a_la_escena
    scene = RecordingScene.new(:pbChooseTarget => 0)
    proxy = P2P::SceneMirror::Proxy.new(scene, true)
    proxy.pbCommandMenu(1)
    proxy.pbFightMenu(1)
    proxy.pbSwitch(1, false, true)
    proxy.pbSendOut(1, "poke")
    proxy.pbRecall(1)
    proxy.pbResetMoveIndex(1)
    proxy.pbChooseTarget(1, 3)
    esperados = [0, 0, 0, 0, 0, 0]
    scene.calls.each do |call|
      metodo = call[0]
      next if metodo == :pbChooseTarget
      assert_equal(esperados.shift, call[1], "#{metodo} llega espejado a la escena")
    end
    assert_equal(0, scene.calls.assoc(:pbChooseTarget)[1], "el objetivo se pide espejado")
    # El objetivo que devuelve la escena es de pantalla: el motor recibe el real.
    target = proxy.pbChooseTarget(1, 3)
    assert_equal(1, target, "la respuesta del objetivo se traduce de vuelta")
  end

  def test_el_invitado_saca_su_pokemon_de_espaldas_y_el_del_anfitrion_de_frente
    scene = RecordingScene.new
    proxy = P2P::SceneMirror::Proxy.new(scene, true)
    # El motor ve al invitado como "rival" (indice 1) y le manda
    # pbTrainerSendOut; al anfitrion (indice 0) le manda pbSendOut. En la
    # pantalla del invitado tiene que ser al reves.
    proxy.pbTrainerSendOut(1, "poke-del-invitado")
    proxy.pbSendOut(0, "poke-del-anfitrion")
    propio = scene.calls[0]
    assert_equal(:pbSendOut, propio[0], "abajo debe dibujarse con sprite de espaldas")
    assert_equal(0, propio[1], "el invitado se ve en el sprite de abajo")
    assert_equal("poke-del-invitado", propio[2])
    rival = scene.calls[1]
    assert_equal(:pbTrainerSendOut, rival[0], "arriba debe dibujarse con sprite de frente")
    assert_equal(1, rival[1], "el anfitrion se ve en el sprite de arriba")
    assert_equal("poke-del-anfitrion", rival[2])
  end

  def test_el_proxy_envuelve_los_combatientes_que_viajan_como_objeto
    battle, _ = batalla_espejada
    scene = RecordingScene.new
    proxy = P2P::SceneMirror::Proxy.new(scene, true)
    proxy.pbDamageAnimation(battle.battlers[1], 0)
    proxy.pbChangePokemon(battle.battlers[1], "poke")
    proxy.pbAnimation(1, battle.battlers[1], battle.battlers[0], 1)
    # 081:867/882 y 083:1610 llaman a pbHPChanged con el combatiente real; sin
    # envolverlo la barra del rival se anima en la caja del invitado.
    proxy.pbHPChanged(battle.battlers[0], 10)
    proxy.pbFainted(battle.battlers[0])
    dano = scene.calls[0]
    assert_equal(0, dano[1].index, "el sprite se busca por el indice de pantalla")
    assert(dano[1].battler.equal?(battle.battlers[1]), "los datos son del combatiente real")
    cambio = scene.calls[1]
    assert_equal(0, cambio[1].index)
    anim = scene.calls[2]
    assert_equal(0, anim[2].index, "animacion: el que ataca se ve abajo")
    assert_equal(1, anim[3].index, "animacion: el objetivo se ve arriba")
    hp = scene.calls[3]
    assert_equal(1, hp[1].index, "la barra del anfitrion se anima arriba, no en la caja propia")
    assert(hp[1].battler.equal?(battle.battlers[0]))
    desmayo = scene.calls[4]
    assert_equal(1, desmayo[1].index, "el sprite que se cae es el del anfitrion")
    assert(desmayo[1].battler.equal?(battle.battlers[0]))
    # Red de seguridad: un metodo nuevo que reciba un combatiente tambien se
    # espeja aunque no este todavia en la tabla explicita.
    proxy.pbShowDamageNumber(battle.battlers[0], 10)
    generico = scene.calls[5]
    assert_equal(1, generico[1].index)
    assert(generico[1].battler.equal?(battle.battlers[0]))
  end

  def test_el_proxy_de_pantalla_invierte_para_pbstartbattle
    battle, _ = batalla_espejada
    scene = RecordingScene.new
    proxy = P2P::SceneMirror::Proxy.new(scene, true)
    proxy.pbStartBattle(battle)
    entregado = scene.calls[0][1]
    assert(entregado.is_a?(P2P::SceneMirror::View), "la escena recibe la View del combate")
    assert_equal(0, entregado.battlers[0].index)
    assert(entregado.battlers[0].battler.equal?(battle.battlers[1]))
  end

  def test_el_proxy_del_anfitrion_no_espeja_nada
    scene = RecordingScene.new(:pbChooseTarget => 0)
    proxy = P2P::SceneMirror::Proxy.new(scene, false)
    proxy.pbCommandMenu(0)
    proxy.pbSwitch(0, false, true)
    proxy.pbChooseTarget(0, 3)
    assert_equal(0, scene.calls[0][1])
    assert_equal(0, scene.calls[1][1])
    assert_equal(0, proxy.pbChooseTarget(0, 3))
    assert(!proxy.mirror?)
    proxy.pbStartBattle("combate")
    assert_equal("combate", scene.calls.last[1], "sin espejo la escena recibe el combate real")
    # El anfitrion no invierte los metodos de envio: suyo abajo, rival arriba.
    proxy.pbSendOut(0, "propio")
    proxy.pbTrainerSendOut(1, "rival")
    assert_equal(:pbSendOut, scene.calls[-2][0])
    assert_equal(0, scene.calls[-2][1])
    assert_equal(:pbTrainerSendOut, scene.calls[-1][0])
    assert_equal(1, scene.calls[-1][1])
  end

  def test_el_envoltorio_de_battler_delega_todo
    battle, _ = batalla_espejada
    wrapper = P2P::SceneMirror::Battler.new(battle.battlers[1], 0)
    assert_equal(0, wrapper.index, "en pantalla el indice es el del lado propio")
    assert_equal("Delta", wrapper.name, "el nombre es el del combatiente real")
    assert_equal(battle.battlers[1].hp, wrapper.hp)
    assert_equal(battle.battlers[1].moves, wrapper.moves)
    assert_equal(battle.battlers[1].isFainted?, wrapper.isFainted?)
    assert(wrapper.respond_to?(:name))
    assert(wrapper.respond_to?(:index))
  end

  def test_pbthis_dice_rival_y_propio_segun_la_pantalla
    battle, _ = batalla_espejada
    assert_equal("Delta", battle.battlers[1].pbThis,
                 "el Pokemon del invitado se nombra pelado en su pantalla (abajo)")
    assert_equal("Alfa rival", battle.battlers[0].pbThis,
                 "el del anfitrion es el rival en la pantalla del invitado (arriba)")
    assert_equal("Beta rival", battle.battlers[2].pbThis, "el aliado del anfitrion tambien es rival")
    assert_equal("Epsilon", battle.battlers[3].pbThis, "el aliado del invitado va pelado")
    # Sin espejo (anfitrion): los textos de siempre.
    scene = FakeBattleScene.new([])
    battle2 = FakeLinkBattle.new(scene, fake_team_a, fake_team_b,
                                 FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
    battle2.battlers[0].pbInitialize(fake_team_a[0], 0)
    battle2.battlers[1].pbInitialize(fake_team_b[0], 0)
    battle2.p2p_setup(nil, :seed => 1, :local_index => 0)
    assert_equal("Alfa", battle2.battlers[0].pbThis)
    assert_equal("Delta rival", battle2.battlers[1].pbThis)
    assert_nil(battle2.p2p_view_side(0), "el anfitrion no usa la perspectiva")
    assert(battle2.p2p_mirror? == false)
  end

  def test_p2p_view_side_del_invitado
    battle, _ = batalla_espejada
    assert_equal(0, battle.p2p_view_side(1), "el combatiente del invitado: lado propio")
    assert_equal(0, battle.p2p_view_side(3))
    assert_equal(1, battle.p2p_view_side(0), "el del anfitrion: lado rival")
    assert_equal(1, battle.p2p_view_side(2))
  end

  def test_el_motor_mantiene_la_orientacion_canonica_con_espejo
    # El espejo no puede cambiar la simulacion: los indices del motor siguen
    # siendo 0 anfitrion / 1 invitado y pbIsOpposing? el del juego.
    battle, _ = batalla_espejada
    assert_equal(0, battle.pbIsOpposing?(0) ? 1 : 0)
    assert_equal(1, battle.pbIsOpposing?(1) ? 1 : 0)
    assert_equal(1, battle.p2p_local, "el invitado sigue siendo el indice 1")
    assert_equal(1, battle.p2p_local?(1) ? 1 : 0)
    assert_equal(0, battle.p2p_local?(0) ? 1 : 0)
  end
end

class TestBattleBackdrop < TinyTest::Case
  def test_el_nombre_valido_no_se_cambia
    existe = proc { |n| n == "Pueblo" }
    assert_equal("Pueblo", P2P::BattleGame.backdrop_for("Pueblo", 0, existe))
  end

  def test_field_sin_archivo_cae_a_un_fondo_del_juego_segun_el_entorno
    existe = proc { |n| ["Pradera", "Cueva", "Agua"].include?(n) }
    assert_equal("Pradera", P2P::BattleGame.backdrop_for("Field", 1, existe),
                 "hierba: primer fondo valido de la lista del entorno")
    assert_equal("Cueva", P2P::BattleGame.backdrop_for("Cave", 6, existe))
    assert_equal("Agua", P2P::BattleGame.backdrop_for("Water", 3, existe))
    assert_equal("Pradera", P2P::BattleGame.backdrop_for("IndoorA", 0, existe),
                 "interior sin fondo propio: cualquiera de la lista general")
    interiors = proc { |n| ["Interior", "Pradera"].include?(n) }
    assert_equal("Interior", P2P::BattleGame.backdrop_for("IndoorA", 0, interiors),
                 "un interior prefiere Interior antes que un prado")
  end

  def test_sin_ningun_fondo_devuelve_nil
    assert_nil(P2P::BattleGame.backdrop_for("Field", 1, proc { |_n| false }))
  end
end

class TestBattleLockstep < TinyTest::Case
  include BattleRig

  # Guion largo: movimientos, megaevolucion, cambio voluntario, Ida y vuelta
  # (cambio a mitad de turno), Hiperrayo (eleccion retenida), objetos
  # rechazados y sustitutos tras debilitarse; hasta que uno gana.
  def test_dos_simulaciones_mismo_hash_cada_turno_y_mismo_final
    make_links
    make_ready
    script_a = [[:mega, 0], [:fight, 1], [:bag], [:fight, 2], [:fight, 3]] + [[:fight, 0]] * 60
    script_b = [[:fight, 1], [:switch, 1], [:fight, 1], [:fight, 0]] + [[:fight, 0]] * 60
    results = run_pair(auto_replace(script_a), auto_replace(script_b))
    assert(results[:a] > 0, "el combate no termino (#{results.inspect})")
    assert_equal(results[:a], results[:b], "los dos finales deben coincidir")
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    assert(ha.size >= 3, "pocos turnos: #{ha.size}")
    assert_equal(ha.keys.sort, hb.keys.sort)
    ha.keys.each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
    assert_nil(@link_a.desync)
    assert_nil(@link_b.desync)
    assert_equal(@battle_a.p2p_rng.count, @battle_b.p2p_rng.count)
    assert(@battle_a.p2p_rng.count > 10, "el PRNG compartido apenas se uso")
    assert_equal(@battle_a.events, @battle_b.events)
    assert(@battle_a.events.include?("mega 0"), "la megaevolucion local no se aplico")
    assert(@battle_a.events.any? { |e| e =~ /^sale 1:1/ }, "el cambio del invitado no llego")
    assert_equal(0, @battle_a.exp_calls + @battle_b.exp_calls, "sin EXP en combate link")
    oa = @battle_a.p2p_outcome
    ob = @battle_b.p2p_outcome
    assert([[:win, :lose], [:lose, :win], [:draw, :draw]].include?([oa, ob]),
           "resultados incoherentes #{oa}/#{ob}")
    assert_equal(P2P::BattleLink::FINISHED, @link_a.result[:reason])
    assert(@battle_a.scene.messages.any? { |m| m.include?("mochila") }, "Mochila debe avisar")
    winner = oa == :win ? @battle_a : @battle_b
    assert(winner.scene.messages.include?("musica de victoria"))
  end

  def test_otra_semilla_otro_combate
    make_links
    make_ready
    script = [[:fight, 0]] * 80
    run_pair(auto_replace(script), auto_replace(script))
    first = @link_a.local_hashes[1][0]
    make_links
    @link_a.instance_variable_set(:@nonce_source, proc { 999 })
    make_ready
    run_pair(auto_replace(script), auto_replace(script))
    assert(first != @link_a.local_hashes[1][0], "la semilla no cambia nada")
  end

  def test_cambio_a_mitad_de_turno_y_eleccion_retenida
    make_links(:team_a => [FakePkmn.new("Lento", 1, 300, 10, fake_moves([77, 30, 100]))] +
                          [FakePkmn.new("Reserva", 2, 300, 10, fake_moves([1, 10, 100]))],
               :team_b => [FakePkmn.new("Rapido", 3, 300, 90, fake_moves([50, 10, 100]))] +
                          [FakePkmn.new("Otro", 4, 300, 80, fake_moves([50, 10, 100]))])
    make_ready
    # Anfitrion: Hiperrayo (el turno siguiente no elige). Invitado: Ida y
    # vuelta cada turno, eligiendo a quien entra.
    a = [[:fight, 0], [:fight, 0], [:fight, 0]] + [[:run, true]]
    b = [[:fight, 0], [:replace, 1], [:fight, 0], [:replace, 0]] * 5
    run_pair(a, b)
    assert_equal(P2P::BattleLink::FORFEIT, @link_a.result[:reason])
    assert(@battle_a.events.include?("sale 1:1"), "Ida y vuelta no cambio al Pokemon 1")
    assert_equal(@battle_a.events, @battle_b.events)
    # El anfitrion uso Hiperrayo dos veces con un turno de recarga en medio:
    # en esos turnos no mando eleccion y el otro no la espero.
    a_choices = @logs.select { |l| l.include?("eleccion") && l.include?("(b0)") }.size
    assert(a_choices < @link_a.local_hashes.size, "con recarga no se elige")
  end

  def test_desync_se_detecta_y_para_los_dos
    make_links
    make_ready
    tamper = proc { |battle| battle.battlers[0].hp -= 1 if battle.turncount == 1 }
    a = auto_replace([[:fight, 0]] * 30)
    b = auto_replace([[:fight, 0], [:hook, tamper]] + [[:fight, 0]] * 30)
    run_pair(a, b)
    assert_equal(P2P::BattleLink::DESYNC, @link_a.result[:reason])
    assert_equal(P2P::BattleLink::DESYNC, @link_b.result[:reason])
    assert(@logs.any? { |l| l.include?("DESYNC en el turno 1") && l.include?("b0") },
           "el log debe decir turno y parte: #{@logs.grep(/DESYNC/).inspect}")
    assert(@logs.any? { |l| l.include?("DESYNC detalle local b0") })
    # Lo puede detectar primero cualquiera de los dos (el otro lo cuenta como
    # "se paro por una desincronizacion (detectada por ...)").
    assert(@battle_a.scene.messages.any? { |m| m =~ /desincronizacion/i })
    assert_equal(0, @battle_a.decision)
  end

  def test_rendirse
    make_links
    make_ready
    a = [[:fight, 0], [:run, false], [:run, true]]
    b = auto_replace([[:fight, 0]] * 10)
    run_pair(a, b)
    assert_equal(:lose, @battle_a.p2p_outcome)
    assert_equal(:win, @battle_b.p2p_outcome)
    assert_equal(P2P::BattleLink::FORFEIT, @link_b.result[:reason])
    assert_equal(:win, @link_b.result[:outcome])
    assert(@battle_b.scene.messages.any? { |m| m.include?("se ha rendido") })
    assert(@battle_a.scene.messages.any? { |m| m.include?("rendirte") }, "debe confirmar")
  end

  # --- Perspectiva del invitado en la escena (Fase 4) -------------------------

  def test_invitado_ve_su_lado_en_la_escena_falsa
    make_links
    make_ready
    script = auto_replace([[:fight, 0], [:run, true]])
    results = run_pair(script, auto_replace([[:fight, 0]] * 10),
                       :battle_opts_b => { :mirror => true })
    assert_equal(results[:a], results[:b], "el espejo no cambia el resultado")
    assert_nil(@link_a.desync)
    assert_nil(@link_b.desync)
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    assert(ha.size >= 2, "el combate debe durar al menos dos turnos")
    ha.keys.each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
    assert_equal(@battle_a.events, @battle_b.events)
    # La escena del invitado recibe TODO espejado: el indice 0 (abajo) es el
    # suyo (real 1), aunque el motor siga trabajando con el 1 canonico.
    proxy = @battle_b.scene
    assert(proxy.is_a?(P2P::SceneMirror::Proxy), "el invitado juega con la escena espejada")
    assert(proxy.mirror?)
    interna = proxy.scene
    # Cuantas veces sale el menu depende de si la rendicion del anfitrion
    # llega antes del segundo turno del invitado; siempre para el de abajo.
    assert(!interna.command_calls.empty? && interna.command_calls.uniq == [0],
           "el menu de accion se pide para el de abajo: #{interna.command_calls.inspect}")
    assert(!interna.fight_calls.empty? && interna.fight_calls.uniq == [0],
           "la lista de movimientos sale para el de abajo: #{interna.fight_calls.inspect}")
    # El anfitrion juega sin espejo y pide igualmente el 0 (su indice real).
    assert(!@battle_a.scene.is_a?(P2P::SceneMirror::Proxy))
    assert_equal([0, 0], @battle_a.scene.command_calls)
    # Y su combate llega a la escena como View: abajo el invitado, arriba el
    # anfitrion. (En el juego lo entrega pbStartBattleCore; aqui se hace a
    # mano porque la batalla falsa no abre escena.)
    proxy.pbStartBattle(@battle_b)
    assert_equal(1, interna.start_battles.size, "la escena recibe el combate al empezar")
    vista = interna.start_battles[0]
    assert(vista.is_a?(P2P::SceneMirror::View))
    assert_equal(0, vista.battlers[0].index)
    assert(vista.battlers[0].battler.equal?(@battle_b.battlers[1]))
    assert(vista.battlers[1].battler.equal?(@battle_b.battlers[0]))
    assert_equal("Azul", vista.player.name)
    assert_equal("Rojo", vista.opponent.name)
    assert(vista.party1.equal?(@battle_b.party2))
    # En la pantalla del invitado los textos invierten los papeles.
    assert(@battle_b.battlers[0].pbThis.include?("rival"), "el del anfitrion es el rival")
    assert(!@battle_b.battlers[1].pbThis.include?("rival"), "el suyo va pelado")
  end

  # --- Cancelar el turno con B (docs/combate.md) ------------------------------

  def test_b_en_la_lista_de_movimientos_vuelve_al_menu_de_accion
    make_links
    make_ready
    # Elige Luchar, vuelve con B y entonces confirma el golpe 1; se rinde
    # despues para terminar rapido.
    a = [[:back], [:fight, 0], [:run, true]]
    b = auto_replace([[:fight, 0]] * 10)
    run_pair(a, b)
    assert_equal(P2P::BattleLink::FORFEIT, @link_a.result[:reason])
    assert_equal([0, 0], @battle_a.scene.fight_calls,
                 "dos pasadas por la lista de movimientos: B y la eleccion")
    # Solo se manda UNA eleccion para el punto 1, y es la definitiva.
    enviadas = @logs.select { |l| l.include?("eleccion 1 (b0)") }
    assert_equal(1, enviadas.size, "B antes de confirmar no manda nada: #{enviadas.size}")
    assert(@logs.any? { |l| l.include?("eleccion 1 (b0): kind=1 a=0") },
           "la eleccion mandada es la del golpe confirmado")
  end

  def test_b_en_el_menu_de_accion_no_confirma_nada
    make_links
    make_ready
    a = [[:cancel_menu], [:fight, 0], [:run, true]]
    b = auto_replace([[:fight, 0]] * 10)
    run_pair(a, b)
    assert_equal(P2P::BattleLink::FORFEIT, @link_a.result[:reason])
    assert_equal(3, @battle_a.scene.command_calls.size,
                 "el menu se vuelve a pedir tras B (nada confirmado)")
    enviadas = @logs.select { |l| l.include?("eleccion 1 (b0)") }
    assert_equal(1, enviadas.size, "B en el menu de accion no manda eleccion")
  end

  def test_b_en_la_pantalla_de_equipo_vuelve_al_menu_de_accion
    make_links
    make_ready
    a = [[:switch, -1], [:fight, 0], [:run, true]]
    b = auto_replace([[:fight, 0]] * 10)
    run_pair(a, b)
    assert_equal(P2P::BattleLink::FORFEIT, @link_a.result[:reason])
    assert_equal([0], @battle_a.scene.switch_calls,
                 "una pasada por la pantalla de equipo, con B")
    assert_equal(3, @battle_a.scene.command_calls.size,
                 "el menu de accion se vuelve a pedir tras B (equipo, luchar, huir)")
    enviadas = @logs.select { |l| l.include?("eleccion 1 (b0)") }
    assert_equal(1, enviadas.size, "B en la pantalla de equipo no manda eleccion")
    assert(@logs.none? { |l| l.include?("kind=2") }, "no se registro ningun cambio")
  end

  # --- Todos al mismo nivel ----------------------------------------------------

  def test_todos_al_mismo_nivel_en_los_dos_lados
    team_a = fake_team_a
    team_b = fake_team_b
    team_a.each_with_index { |p, i| p.level = 25 + i * 5 }
    team_b.each_with_index { |p, i| p.level = 60 + i * 5 }
    antes_a = team_a.map { |p| p.level }
    antes_b = team_b.map { |p| p.level }
    make_links(:team_a => team_a, :team_b => team_b)
    assert(@link_a.challenge!(50))
    pump_all
    assert(@link_b.answer!(true))
    pump_all(4)
    assert_equal(50, @link_a.setup[:level])
    assert_equal(50, @link_b.setup[:level])
    script = auto_replace([[:fight, 0], [:run, true]])
    results = run_pair(script, script, :battle_opts => { :level => 50 })
    assert_equal(results[:a], results[:b])
    assert_nil(@link_a.desync)
    assert_nil(@link_b.desync)
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    assert(ha.size >= 2, "el combate debe durar al menos dos turnos")
    ha.keys.each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
    # Solo las copias de la simulacion se ajustan.
    assert_equal([50] * 3, @battle_a.party1.map { |p| p.level }, "copia del anfitrion ajustada")
    assert_equal([50] * 3, @battle_a.party2.map { |p| p.level })
    assert_equal([50] * 3, @battle_b.party1.map { |p| p.level }, "copia del invitado ajustada")
    assert_equal([50] * 3, @battle_b.party2.map { |p| p.level })
    # El equipo real de cada uno no se toca.
    assert_equal(antes_a, team_a.map { |p| p.level }, "el equipo real del anfitrion no cambia")
    assert_equal(antes_b, team_b.map { |p| p.level }, "el equipo real del invitado no cambia")
  end

  def test_tiempo_limite_pregunta_y_termina
    make_links
    make_ready
    # Solo juega el anfitrion; el invitado no elige nunca. Cada frame de
    # espera avanza 1 s: a los 120 s pregunta; seguir, y a los 120 s mas,
    # terminar.
    pump = proc { @host.update; @guest.update; @link_a.update; @link_b.update; @clock.advance(1.0) }
    battle = make_battle(@link_a, [[:fight, 0], [:answer, 0], [:answer, 1]], pump)
    battle.pbStartBattle(true)
    assert_equal(P2P::BattleLink::TIMEOUT, @link_a.result[:reason])
    texts = battle.scene.wait_texts
    assert(texts.any? { |t| t =~ /Esperando a Azul\.\.\. \(\d+ s\)/ }, "sin aviso de tiempo: #{texts.inspect}")
    assert(battle.scene.messages.any? { |m| m.include?("no responde desde hace") })
    assert(battle.scene.waits >= 240, "debio esperar dos veces el limite")
    pump_all
    assert_equal(P2P::BattleLink::TIMEOUT, @link_b.remote_end["reason"].to_i,
                 "el otro debe recibir el BATTLE_END")
  end

  def test_reconexion_pausa_y_sigue
    make_links
    make_ready
    frames = 0
    cut_done = false
    # Corte de 30 s simulados (dentro de la ventana de 25 s del enlace no
    # cabria; aqui solo importa que la espera no cuenta durante el corte).
    on_pump = proc do
      if !cut_done && @link_a.local_hashes[2]
        frames += 1
        if frames == 1
          @ta.cut = true; @tb.cut = true
        elsif frames == 3000
          @ta.cut = false; @tb.cut = false
          cut_done = true
        end
      end
    end
    script = auto_replace([[:fight, 0]] * 80)
    results = run_pair(script, script, :on_pump => on_pump,
                       :battle_opts => { :turn_limit => 50.0, :turn_warn => 40.0 })
    assert(cut_done, "no hubo corte")
    assert(results[:a] > 0, "el combate no siguio tras el corte")
    assert_equal(results[:a], results[:b])
    assert_nil(@link_a.desync)
    texts = @battle_a.scene.wait_texts + @battle_b.scene.wait_texts
    assert(texts.any? { |t| t.include?("Reconectando") }, "sin aviso de reconexion")
    assert(!@battle_a.scene.messages.any? { |m| m.include?("no responde") },
           "el corte no debe contar para el tiempo limite")
  end

  def test_conexion_perdida_termina_sin_resultado
    make_links(:timeout => 4.5)
    make_ready
    killed = false
    on_pump = proc do
      if !killed && @link_a.local_hashes[1]
        killed = true
        @ta.close
        @tb.close
      end
    end
    script = auto_replace([[:fight, 0]] * 80)
    run_pair(script, script, :on_pump => on_pump)
    assert_equal(P2P::BattleLink::LOST, @link_a.result[:reason])
    assert_equal(0, @battle_a.decision)
    assert(@battle_a.scene.messages.any? { |m| m.include?("Se perdio la conexion") })
  end

  def test_el_equipo_del_jugador_no_cambia
    original = fake_team_a
    snapshot = original.map { |p| [p.hp, p.status, p.moves.map { |m| m.pp }] }
    make_links(:team_a => original)
    make_ready
    script = auto_replace([[:fight, 0]] * 80)
    run_pair(script, script)
    after = original.map { |p| [p.hp, p.status, p.moves.map { |m| m.pp }] }
    assert_equal(snapshot, after, "el combate toco el equipo real")
    used = @battle_a.party1.map { |p| [p.hp, p.moves.map { |m| m.pp }] }
    assert(used != original.map { |p| [p.hp, p.moves.map { |m| m.pp }] },
           "la copia del combate deberia haber cambiado")
  end

  # Guion que, ademas, sabe elegir sustituto: cada :fight puede convertirse
  # en :replace si la escena lo pide (primer Pokemon sano).
  def auto_replace(script)
    AutoScript.new(script)
  end
end

# Lista de acciones que responde a pbSwitch forzados con el primer sano.
class AutoScript
  def initialize(actions); @actions = actions.dup; end
  def dup; AutoScript.new(@actions); end
  def first; @actions.first; end
  def shift; @actions.shift; end
  def empty?; @actions.empty?; end
end

class FakeBattleScene
  alias_method :p2p_test_pbSwitch, :pbSwitch
  def pbSwitch(index, lax, cancancel)
    if !@pending_switch && @script.is_a?(AutoScript) &&
       (@script.first.nil? || @script.first[0] != :replace)
      party = @battle.pbParty(index)
      (0...party.length).each do |k|
        return k if @battle.pbCanSwitchLax?(index, k, false)
      end
    end
    p2p_test_pbSwitch(index, lax, cancancel)
  end
end

class TestBattleSandbox < TinyTest::Case
  class FakeSwitches
    def initialize; @data = []; end
    def [](i); @data[i] || false; end
    def []=(i, v); @data[i] = v; end
  end

  # Hace creer al mod que corre en Z (false) o en Anil (true).
  def with_modern(value)
    singleton = (class << P2P::Game; self; end)
    singleton.send(:alias_method, :test_modern_original, :modern?)
    singleton.send(:define_method, :modern?) { value }
    yield
  ensure
    singleton.send(:alias_method, :modern?, :test_modern_original)
    singleton.send(:remove_method, :test_modern_original)
  end

  FakeGlobal = Struct.new(:random_enabled, :level_cap_enabled, :challenge_started)

  # Anil: 149 (sin IV/EV), 148 (inverso), 666 (radical)... cambian el combate
  # y dependen de cada partida. Se apagan todos, y tambien el tope de nivel,
  # el Modo Random y el Nuzlocke; al salir vuelve todo.
  def test_en_anil_se_apagan_todas_las_reglas_de_la_partida
    old_s, old_v, old_g = $game_switches, $game_variables, $PokemonGlobal
    $game_switches = FakeSwitches.new
    [10, 149, 666].each { |id| $game_switches[id] = true }
    $game_variables = [0, 5]
    $PokemonGlobal = FakeGlobal.new(true, true, true)
    inside = nil
    with_modern(true) do
      begin
        P2P::BattleGame.sandbox do
          inside = [10, 149, 666].map { |id| $game_switches[id] } + $PokemonGlobal.to_a
          raise "corte a mitad"
        end
      rescue RuntimeError
      end
    end
    assert_equal([false] * 6, inside, "quedan reglas de la partida activas")
    assert_equal([true, true, true], [10, 149, 666].map { |id| $game_switches[id] })
    assert_equal([true, true, true], $PokemonGlobal.to_a, "no se restauraron las reglas")
  ensure
    $game_switches, $game_variables, $PokemonGlobal = old_s, old_v, old_g
  end

  # v21 lo llama calc_stats; antes el nivel cambiaba y las estadisticas no.
  def test_ajustar_el_nivel_recalcula_las_estadisticas_en_v21
    pkmn = Class.new do
      attr_accessor :level, :totalhp
      def initialize; @level = 100; calc_stats; end
      def calc_stats; @totalhp = @level * 2; end
    end.new
    P2P::BattleLink.scale_party([pkmn], 50)
    assert_equal(100, pkmn.totalhp, "las estadisticas siguen siendo las del nivel 100")
  end

  # Sin orden ni direcciones de memoria, pero con el contenido.
  def test_el_hash_lee_etapas_y_datos_de_v21
    dump = proc { |v| P2P::BattleDigest.dump(v) }
    assert_equal(dump.call(:ATTACK => 1, :SPEED => 0), dump.call(:SPEED => 0, :ATTACK => 1))
    assert(dump.call(:ATTACK => 1) != dump.call(:ATTACK => 2), "las etapas no cuentan en el hash")
  end

  def test_interruptores_y_variables_vuelven_y_se_fuerzan
    with_modern(false) { check_sandbox_de_z }
  end

  def check_sandbox_de_z
    old_s = $game_switches
    old_v = $game_variables
    begin
      $game_switches = FakeSwitches.new
      $game_switches[279] = true
      $game_switches[10] = true
      $game_variables = [0, 5]
      original = $game_switches
      inside = nil
      P2P::BattleGame.sandbox do
        inside = [$game_switches[279], $game_switches[10]]
        $game_switches[10] = false
        $game_variables[1] = 99
      end
      assert_equal([false, true], inside, "279 forzado a false; el resto igual")
      assert($game_switches.equal?(original))
      assert_equal(true, $game_switches[10])
      assert_equal(5, $game_variables[1], "lo escrito en combate se descarta")
    ensure
      $game_switches = old_s
      $game_variables = old_v
    end
  end

  # El aviso de reto cuenta la eleccion de niveles que viajo en el reto.
  def test_aviso_de_reto_dice_la_eleccion_de_nivel
    texto = P2P::BattleGame.incoming_text("Azul", :level => 50)
    assert_include(texto, "Azul te reta")
    assert_include(texto, "todos a nivel 50")
    assert_include(P2P::BattleGame.incoming_text("Azul", :level => 100), "nivel 100")
    sin = P2P::BattleGame.incoming_text("Azul", :level => 0)
    assert_include(sin, "sin EXP")
    assert(!sin.include?("nivel"), "como estan no anuncia nivel")
    assert_include(P2P::BattleGame.incoming_text("Azul", nil), "sin EXP")
  end
end
