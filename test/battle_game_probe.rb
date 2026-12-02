# Subproceso de test_battle_game.rb: el lanzador del combate (BattleGame)
# con clases FALSAS del juego, aislado del proceso principal de la suite.
# Escribe "PROBE OK" al final o lanza con el motivo.
$stdout.sync = true
ROOT = File.expand_path(File.join(File.dirname(__FILE__), ".."))
Dir.chdir(ROOT)
require File.join(ROOT, "test", "test_helper")
require File.join(ROOT, "test", "test_battle")

def check(condition, message)
  raise "FALLO: " + message unless condition
end

# Base comun (feat/base-pokemon-red): Session#send_bulk y el buzon son los
# reales; el codec es el doble FakePokemonCodec porque los Pokemon de este
# test son FakePkmn.
P2P::BattleNet.codec = FakePokemonCodec
P2P::BattleNet.team_provider = proc { P2P::BattleTeam.encode($Trainer.party, FakePokemonCodec) }

# --- Juego falso -------------------------------------------------------------
PokeBattle_Battle = FakeEssentialsBattle
PokeBattle_Battler = FakeBattler
class PokeBattle_Move
  def initialize(battle); @battle = battle; end
  def roll; rand(1000); end
end
PokeBattle_Scene = FakeBattleScene

class PokeBattle_Trainer
  attr_accessor :name, :trainertype, :id, :party
  def initialize(name, trainertype)
    @name = name; @trainertype = trainertype; @id = rand(65536); @party = []
  end
end

module PBEnvironment; None = 0; Cave = 1; end
module PBTypes
  def self.setInverse(value); $inverse_calls << value; end
end
$inverse_calls = []

# El entorno del mapa del jugador (099 - PField_Field.rb:786 pbGetEnvironment):
# la escena debe usarlo para el Battleback, como en un combate NPC.
def pbGetEnvironment
  PBEnvironment::Cave
end

class FakePokemonSystem; def battlescene; 0; end; end
$PokemonSystem = FakePokemonSystem.new

class FakeGameSwitches
  def initialize; @data = []; end
  def [](i); @data[i] || false; end
  def []=(i, v); @data[i] = v; end
end
$game_switches = FakeGameSwitches.new
$game_switches[279] = true     # cortaria el combate a los 2 turnos
$game_switches[300] = true
$game_variables = [0, 0, 0]
$game_variables[2] = 77

module Graphics
  def self.update; $pump.call if $pump; end
  def self.width; 512; end
  def self.height; 384; end
end
module Input
  B = 13
  def self.update; end
  def self.trigger?(key); false; end
end

$messages = []
$confirms = []
module Kernel
  def self.pbMessage(message, *rest); $messages << message; 0; end
  def self.pbConfirmMessage(message); $confirms << message; true; end
end

$scripts = {}
def pbNewBattleScene
  scene = FakeBattleScene.new(AutoScript.new([[:fight, 0]] * 80), proc { Graphics.update })
  $local_scene = scene
  scene
end
def pbBattleAnimation(bgm, trainerid, trainername)
  $animation = [bgm, trainerid, trainername]
  # Dentro del sandbox del combate: el reto aleatorio de Z debe ir apagado.
  $switch409_in_battle = $game_switches[409]
  yield
end
def pbSceneStandby; yield; end
def pbGetTrainerBattleBGM(trainer); "Battle #{trainer.name}"; end

class FakeMapScene; def update; end; end
$scene = FakeMapScene.new

# El loader real (P2P::Loader: menu_blocked_reason, tell, boot_log) con su
# log en una carpeta temporal, no en el checkout.
require "fileutils"
$p2p_dir = File.join(ENV["TMPDIR"] || ENV["TEMP"] || "/tmp", "p2p_battle_probe_#{Process.pid}")
FileUtils.mkdir_p($p2p_dir)
at_exit { FileUtils.rm_rf($p2p_dir) }
load File.join(ROOT, "src", "p2p_loader.rb")

# --- Dos jugadores: el local (este juego) y uno remoto simulado -------------
clock = BattleClock.new
logs = []
lock = Mutex.new
logger = proc { |line| lock.synchronize { logs << line } }
ta = LockedTransport.new
tb = LockedTransport.new
ta.peer = tb
tb.peer = ta
local = P2P::Session.new(ta, { "name" => "Rojo", "trainer_id" => 11, "trainertype" => 3 },
  :role => :host, :logger => logger, :clock => clock, :timeout => 100000.0)
remote = P2P::Session.new(tb, { "name" => "Azul", "trainer_id" => 22, "trainertype" => 4 },
  :role => :guest, :logger => logger, :clock => clock, :timeout => 100000.0)
local.start
remote.start
4.times { remote.update; local.update }
check(local.connected?, "sin handshake")

class FakeRuntime
  attr_reader :session, :log
  def initialize(session, log); @session = session; @log = log; end
end
runtime = FakeRuntime.new(local, logger)

# Equipo real del jugador local: no debe cambiar.
$Trainer = FakeTrainer.new("Rojo")
$Trainer.party = fake_team_a
before = $Trainer.party.map { |p| [p.hp, p.status, p.moves.map { |m| m.pp }] }

P2P::BattleNet.attach(runtime, local)
link = P2P::BattleNet.link
check(link.session.equal?(local), "BattleNet no se engancho a la sesion")

$remote_link = P2P::BattleLink.new(remote, :log => logger, :clock => clock, :codec => FakePokemonCodec,
  :team_provider => proc { P2P::BattleTeam.encode(fake_team_b, FakePokemonCodec) })

$pump = proc do
  local.update
  P2P::BattleNet.update(runtime)
  clock.advance(0.02)
  Thread.pass
end

# La instalacion: P2PLinkBattle y el rand del combate.
check(P2P::BattleGame.install, "install fallo")
check(defined?(::P2PLinkBattle) && ::P2PLinkBattle.ancestors.include?(P2P::LinkBattle),
      "no se creo P2PLinkBattle")
check(PokeBattle_Move.include?(P2P::BattleRandHook), "rand de los movimientos sin enganchar")
move = PokeBattle_Move.new(nil)
x = move.roll
check(x >= 0 && x < 1000, "rand fuera de combate debe seguir funcionando")

# El remoto reta; el combate del remoto corre en otro hilo cuando este listo.
check($remote_link.challenge!, "el remoto no pudo retar")
remote_battle = nil
remote_result = nil
remote_thread = Thread.new do
  begin
    loop do
      remote.update
      $remote_link.update
      break if $remote_link.ready? || $remote_link.state == :over
      Thread.pass
    end
    if $remote_link.ready?
      setup = $remote_link.setup
      hp = P2P::BattleTeam.decode(setup[:host_team], FakePokemonCodec)
      gp = P2P::BattleTeam.decode(setup[:guest_team], FakePokemonCodec)
      (hp + gp).each { |p| p.heal }
      pump = proc { remote.update; $remote_link.update; clock.advance(0.02); Thread.pass }
      scene = FakeBattleScene.new(AutoScript.new([[:fight, 0]] * 80), pump)
      remote_battle = FakeLinkBattle.new(scene, hp, gp, FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
      scene.battle = remote_battle
      remote_battle.p2p_setup($remote_link, :seed => setup[:seed], :local_index => 1,
                              :names => { 0 => "Rojo", 1 => "Azul" }, :clock => clock)
      $remote_link.begin!
      remote_result = remote_battle.pbStartBattle(true)
    end
  rescue Exception => e
    remote_result = "#{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(' | ')}"
  end
end

# Llega el reto: el mapa pregunta, se acepta, se esperan los equipos y se
# juega el combate (todo dentro de map_update, como en Scene_Map#update).
5.times { $pump.call }
check(link.incoming?, "el reto no llego (#{link.state})")
# Antes de abrir la escena hay que darle la batalla: pbNewBattleScene crea la
# escena y P2PLinkBattle.new la recibe; la escena falsa necesita la batalla.
class P2PLinkBattle
  alias_method :probe_initialize, :initialize
  def initialize(*args)
    probe_initialize(*args)
    @scene.battle = self
    $local_battle = self
  end
end
P2P::BattleGame.map_update($scene)
check($confirms.size == 1 && $confirms[0].include?("Azul te reta"), "no pregunto: #{$confirms.inspect}")
check(remote_thread.join(60), "el combate remoto se colgo")
check(remote_result.is_a?(Integer), "el remoto fallo: #{remote_result.inspect}")
battle = $local_battle
check(battle, "no se creo la batalla local")
check(battle.decision > 0, "el combate local no termino")
check(battle.decision == remote_result, "finales distintos #{battle.decision}/#{remote_result}")
check(link.local_hashes.size >= 2, "pocos hashes")
link.local_hashes.each do |turn, value|
  check(value[0] == $remote_link.local_hashes[turn][0], "hash distinto en el turno #{turn}")
end
check(battle.internalbattle == false, "internalbattle debe ser false")
check(battle.turncount >= 2, "el interruptor 279 corto el combate")
check($animation[0] == "Battle Azul" && $animation[2] == "Azul", "animacion de entrada: #{$animation.inspect}")
check($inverse_calls == [false], "combate inverso no desactivado")

# Battleback como un combate NPC (pbBackdrop lee @battle.environment,
# 088:1621): la escena recibe el entorno de ESTE mapa y la simulacion sigue
# con None (Camuflaje y Poder Oculto dependen del entorno, 084:2646).
check($local_scene.p2p_environment == PBEnvironment::Cave,
      "la escena no recibio el entorno local para el Battleback (#{$local_scene.p2p_environment.inspect})")
check(battle.environment == PBEnvironment::None, "la simulacion no debe cambiar de entorno")

# La partida: equipo, interruptores y variables como antes.
after = $Trainer.party.map { |p| [p.hp, p.status, p.moves.map { |m| m.pp }] }
check(before == after, "el equipo del jugador cambio: #{before.inspect} -> #{after.inspect}")
check($game_switches[279] == true && $game_switches[300] == true, "interruptores no restaurados")
check($game_variables[2] == 77, "variables no restauradas")
check(P2P::BattleRng.current.nil?, "el PRNG del combate sigue activo")
check(link.state == :idle, "el controlador no quedo libre (#{link.state})")
check(P2P::BattleGame.last_result && P2P::BattleGame.last_result[:reason] == P2P::BattleLink::FINISHED,
      "sin resultado: #{P2P::BattleGame.last_result.inspect}")
check(local.stats[:bulk_sent] == 1 && remote.stats[:bulk_received] == 1,
      "el equipo debe ir por Session#send_bulk: #{local.stats.inspect}")
check(local.inbox_size == 0, "quedaron mensajes del combate en el buzon")

# Menu: "Combatir" sin conexion y con conexion.
class NoSessionRuntime; def session; nil; end; end
model = P2P::MenuModel.new(NoSessionRuntime.new)
check(model.choose(P2P::MenuModel::COMMANDS.index("Combatir")).include?("conectate"), "Combatir sin conexion: #{model.status}")
# Volver atras al elegir el nivel no reta: cancelar devuelve la ultima opcion,
# que es "No retar" (antes era "Todos a nivel 100" y mandaba el reto).
model = P2P::MenuModel.new(runtime, :choose => proc { |mensaje, opciones|
  opciones.equal?(P2P::MenuModel::LEVEL_OPTIONS) ? opciones.size - 1 : 0
})
status = model.choose(P2P::MenuModel::COMMANDS.index("Combatir"))
check(status.include?("No se envio"), "cancelar el nivel no debe retar: #{status}")
check(link.state != :challenging, "cancelar el nivel dejo un reto enviado")
# La eleccion de niveles se hace por nombre (nunca por posicion).
nivel_elegido = [P2P::MenuModel::LEVEL_OPTIONS.index("Todos a nivel 50")]
model = P2P::MenuModel.new(runtime, :choose => proc { |mensaje, opciones|
  opciones.equal?(P2P::MenuModel::LEVEL_OPTIONS) ? nivel_elegido.shift.to_i : 0
})
status = model.choose(P2P::MenuModel::COMMANDS.index("Combatir"))
check(status.include?("Reto enviado a Azul"), "Combatir conectado: #{status}")
check(status.include?("todos a nivel 50"), "el estado debe decir el nivel elegido: #{status}")
check(link.state == :challenging, "no quedo retando")
5.times { remote.update; $remote_link.update; $pump.call }
check($remote_link.incoming?, "el remoto no recibio el reto")
check($remote_link.incoming_info[:level] == 50,
      "la eleccion de nivel no viajo: #{$remote_link.incoming_info.inspect}")
check(P2P::BattleGame.incoming_text($remote_link.peer_name, $remote_link.incoming_info).include?("todos a nivel 50"),
      "el aviso del reto debe contar el nivel")
status = model.choose(P2P::MenuModel::COMMANDS.index("Combatir"))   # ya retando: pregunta y cancela
check(status == "Reto cancelado.", "no cancelo: #{status}")
5.times { remote.update; $remote_link.update; $pump.call }
check($remote_link.state == :over, "el remoto no se entero de la cancelacion")

# Reto rechazado por el otro: se avisa en el mapa una sola vez.
link.release!
$remote_link.release!
check(link.challenge!, "no pudo retar otra vez")
5.times { remote.update; $remote_link.update; $pump.call }
$remote_link.answer!(false)
5.times { remote.update; $remote_link.update; $pump.call }
$messages.clear
P2P::BattleGame.map_update($scene)
P2P::BattleGame.map_update($scene)
check($messages.size == 1 && $messages[0].include?("rechazado"), "aviso de rechazo: #{$messages.inspect}")

# --- Modo aleatorio -----------------------------------------------------------
# Las funciones del juego que usa random_team.rb, simuladas: la Fabrica de
# Batalla (157:1425) y su generador (158:318), con el doble de datos de
# test/fake_random.rb. El generador falso usa el rand global, como el del juego.
require File.join(ROOT, "test", "fake_random")
$random_data = FakeRandom::Data.new
P2P::RandomTeam.default_data = $random_data
$factory_args = nil
$switch409_while_generating = []
$fake_gen = FakeRandom.generator($random_data)
def pbBattleFactoryRules(double, openlevel)
  $factory_args = [double, openlevel]
  :reglas_fabrica
end
def pbRandomPokemonFromRule(rule, trainer)
  raise "regla inesperada #{rule.inspect}" unless rule == :reglas_fabrica
  raise "sin entrenador: el dueno lo pone normalize" unless trainer.nil?
  $switch409_while_generating << $game_switches[409]
  $fake_gen.call
end
def pbGetEvolvedFormData(species)
  $random_data.fully_evolved?(species) ? [] : [[4, 30, species + 1]]
end
module RandomizedChallenge; SWITCH = 409; end
$game_switches[409] = true
check(P2P::RandomTeam.available?, "con las funciones del juego el modo aleatorio debe estar disponible")

link.release!
$remote_link.release!

# Menu: "Aleatorio" reta sin generar nada todavia (se genera al aceptar).
model = P2P::MenuModel.new(runtime, :choose => proc { |mensaje, opciones|
  opciones.equal?(P2P::MenuModel::LEVEL_OPTIONS) ? opciones.index("Aleatorio") : 0
})
status = model.choose(P2P::MenuModel::COMMANDS.index("Combatir"))
check(status.include?("Reto aleatorio enviado a Azul"), "reto aleatorio desde el menu: #{status}")
check(link.random? && link.state == :challenging, "el reto del menu no es aleatorio (#{link.state})")
check($switch409_while_generating.empty?, "retar no debe generar equipos")
5.times { remote.update; $remote_link.update; $pump.call }
check($remote_link.incoming? && $remote_link.incoming_info[:random] == true,
      "el remoto no vio el reto aleatorio: #{$remote_link.incoming_info.inspect}")
check(P2P::BattleGame.incoming_text("Rojo", $remote_link.incoming_info).include?("combate aleatorio"),
      "el aviso debe decir que es aleatorio")
link.cancel!("cancelado")
5.times { remote.update; $remote_link.update; $pump.call }
link.release!
$remote_link.release!

# Reto aleatorio del remoto aceptado en el mapa: los DOS juegos generan los
# DOS equipos con la semilla del combate y comparan hashes; no viaja ningun
# equipo. Despues, pantalla de equipos y combate completo.
$switch409_while_generating = []
$switch409_in_battle = nil
$messages.clear
bulk_before = [local.stats[:bulk_sent].to_i, remote.stats[:bulk_sent].to_i]
check($remote_link.challenge!(0, :random => true), "el remoto no pudo retar en aleatorio")
remote_pair = nil
remote_result = nil
remote_thread = Thread.new do
  begin
    loop do
      remote.update
      $remote_link.update
      break if $remote_link.generating? || $remote_link.state == :over
      Thread.pass
    end
    # Un generador cada vez: el rand del juego es global en el proceso.
    loop do
      remote.update
      $remote_link.update
      break if [:exchanging, :ready, :battling, :over].include?(link.state)
      Thread.pass
    end
    if $remote_link.generating?
      info = $remote_link.random_setup
      remote_pair = P2P::RandomTeam.build_pair(:seed => info[:seed],
        :owners => [info[:host], info[:guest]], :codec => FakePokemonCodec)
      $remote_link.provide_random_teams!(remote_pair[:host_blob], remote_pair[:guest_blob])
    end
    loop do
      remote.update
      $remote_link.update
      break if $remote_link.ready? || $remote_link.state == :over
      Thread.pass
    end
    if $remote_link.ready?
      setup = $remote_link.setup
      hp = P2P::BattleTeam.decode(setup[:host_team], FakePokemonCodec)
      gp = P2P::BattleTeam.decode(setup[:guest_team], FakePokemonCodec)
      (hp + gp).each { |p| p.heal }
      P2P::BattleLink.scale_party(hp, setup[:level])
      P2P::BattleLink.scale_party(gp, setup[:level])
      pump = proc { remote.update; $remote_link.update; clock.advance(0.02); Thread.pass }
      scene = FakeBattleScene.new(AutoScript.new([[:fight, 0]] * 200), pump)
      remote_battle = FakeLinkBattle.new(scene, hp, gp, FakeTrainer.new("Rojo"), FakeTrainer.new("Azul"))
      scene.battle = remote_battle
      remote_battle.p2p_setup($remote_link, :seed => setup[:seed], :local_index => 1,
                              :names => { 0 => "Rojo", 1 => "Azul" }, :clock => clock)
      $remote_link.begin!
      remote_result = remote_battle.pbStartBattle(true)
    else
      remote_result = "el remoto no quedo listo: #{$remote_link.state} #{$remote_link.result.inspect}"
    end
  rescue Exception => e
    remote_result = "#{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(' | ')}"
  end
end
5.times { $pump.call }
check(link.incoming? && link.incoming_info[:random], "el reto aleatorio no llego (#{link.state})")
$confirms.clear
$local_battle = nil
P2P::BattleGame.map_update($scene)
check($confirms.size == 1 && $confirms[0].include?("combate aleatorio"), "aviso aleatorio: #{$confirms.inspect}")
check(remote_thread.join(60), "el combate aleatorio remoto se colgo")
check(remote_result.is_a?(Integer), "el remoto fallo en aleatorio: #{remote_result.inspect}")
battle = $local_battle
check(battle && battle.decision > 0 && battle.decision == remote_result,
      "finales distintos en aleatorio #{battle && battle.decision}/#{remote_result}")
link.local_hashes.each do |turn, value|
  check(value[0] == $remote_link.local_hashes[turn][0], "hash distinto en el turno #{turn} (aleatorio)")
end
check($factory_args == [false, true], "reglas de la Fabrica de nivel abierto: #{$factory_args.inspect}")
mio = battle.party1
check(mio.size == 6, "el equipo aleatorio debe tener 6: #{mio.size}")
check(mio.map { |p| p.species } == remote_pair[:host].map { |p| p.species },
      "los dos juegos no generaron el mismo equipo")
check(battle.party2.map { |p| p.species } == remote_pair[:guest].map { |p| p.species },
      "el equipo del rival no es el que genero su juego")
check(mio.all? { |p| $random_data.fully_evolved?(p.species) }, "solo ultimas evoluciones")
check(mio.map { |p| p.species }.uniq.size == 6, "especies repetidas")
check(mio.all? { |p| p.level == 50 }, "nivel 50: #{mio.map { |p| p.level }.inspect}")
check(mio.select { |p| $random_data.legendary?(p.species) }.size <= 1, "mas de un legendario")
check(battle.instance_variable_get(:@p2p_free_mega) == true, "en aleatorio se megaevoluciona sin Mega Aro")
check([local.stats[:bulk_sent].to_i, remote.stats[:bulk_sent].to_i] == bulk_before,
      "en aleatorio no debe viajar ningun equipo")
check(!$switch409_while_generating.empty? && $switch409_while_generating.all? { |v| v == false },
      "el 409 debe ir apagado al generar: #{$switch409_while_generating.inspect}")
check($switch409_in_battle == false, "el 409 debe ir apagado en el combate")
check($game_switches[409] == true, "el 409 no se restauro")
check($messages.any? { |m| m.include?("Tu equipo:") && m.include?("Equipo de Azul") },
      "falta la pantalla de equipos (sin graficos, un mensaje): #{$messages.inspect}")
after = $Trainer.party.map { |p| [p.hp, p.status, p.moves.map { |m| m.pp }] }
check(before == after, "el equipo del jugador cambio en aleatorio")
check(logs.any? { |l| l.include?("equipos aleatorios generados") }, "el log debe contar los equipos")

puts "PROBE OK"
