# Prueba de humo del HUD del combate (src/p2p/battle_hud.rb) con clases
# graficas FALSAS de RGSS. Se ejecuta en un subproceso (test_battle_hud.rb)
# para que Sprite/Bitmap no existan en el resto de la suite. Imprime
# "HUD-OK <paso>" por cada paso superado y "HUD TODO OK" al final.
# Uso: ruby test/hud_fake_game.rb   (desde cualquier carpeta)
$stdout.sync = true
$LOAD_PATH.unshift(File.dirname(__FILE__))
require "test_helper"
require "fake_gfx"
require "test_battle"

def hud_step(name)
  puts "HUD-OK #{name}"
end

def hud_fail(message)
  puts "HUD-FALLO #{message}"
  exit 1
end

def check(condition, message = nil)
  hud_fail(message || "comprobacion fallida en #{caller.first}") unless condition
end

# Mas estricto que el fake comun: nada se toca despues de liberarlo.
class Sprite
  alias_method :hud_fake_opacity=, :opacity=
  def opacity=(value)
    raise "Sprite#opacity= despues de dispose" if disposed?
    self.hud_fake_opacity = value
  end
end

# El log del HUD (P2P::Loader.boot_log en el juego).
$hud_logs = []
module P2P
  module Loader
    def self.boot_log(message)
      $hud_logs << message.to_s
    end
  end
end

# Escena con sprites y viewport, como PokeBattle_Scene (088:1331-1334), que
# al terminar libera sus sprites como pbEndBattle/pbDisposeSprites (088:2104,
# 051:1138).
class FakeBattleScene
  def sprites
    @sprites ||= {}
  end

  def viewport
    @viewport ||= Viewport.new(0, 0, 512, 384)
  end

  def dispose_scene
    sprites.each_value { |s| s.dispose if s && !s.disposed? }
    sprites.clear
    @viewport.dispose if @viewport
  end

  alias_method :hud_fake_pbEndBattle, :pbEndBattle
  def pbEndBattle(result)
    dispose_scene
    hud_fake_pbEndBattle(result)
  end
end

class HudRig
  include BattleRig
  attr_reader :clock, :link_a, :link_b, :host, :guest, :logs

  def assert(condition, message = "assertion fallida")
    hud_fail(message) unless condition
  end
end

def alive_gfx
  [FakeGfx.alive(FakeGfx.sprites), FakeGfx.alive(FakeGfx.bitmaps), FakeGfx.alive(FakeGfx.viewports)]
end

def battle_for(rig, link, opts = {})
  battle = rig.make_battle(link, [], proc {}, { :turn_sync => 0 }.merge(opts))
  battle.battlers[0].pbInitialize(battle.party1[0], 0)
  battle.battlers[1].pbInitialize(battle.party2[0], 0)
  battle
end

check(P2P::BattleHud.available?, "con clases graficas el HUD debe estar disponible")
check(P2P::Runtime.extensions.include?(P2P::BattleHud::Hook), "el HUD no esta en el bombeo del runtime")

rig = HudRig.new
rig.make_links
rig.make_ready
clock = rig.clock
battle = battle_for(rig, rig.link_a)
scene = battle.scene

# --- Se monta en la primera eleccion -----------------------------------------
check(P2P::BattleHud.current.nil?, "no debe haber HUD antes de la primera eleccion")
battle.p2p_turn_begin(0)
hud = P2P::BattleHud.current
check(hud && hud.battle.equal?(battle), "no se monto el HUD en la primera eleccion")
check(scene.sprites[P2P::BattleHud::RIVAL_KEY].equal?(hud.rival_sprite),
      "las Poke Balls deben ir en el hash de sprites de la escena")
check(hud.rival_sprite.viewport.equal?(scene.viewport), "y en su viewport")
check(hud.rival_sprite.visible, "las Poke Balls se ven desde el principio")
check(hud.rival_states == [:ok, :ok, :ok], "equipo del rival: #{hud.rival_states.inspect}")
check(hud.rival_sprite.bitmap.fills > 10, "sin los graficos del juego se dibujan las Balls")
check(hud.rival_sprite.bitmap.blts == 0, "sin graficos del juego no se copia nada")
check(hud.rival_sprite.x == 0 && hud.rival_sprite.y == 98,
      "justo debajo de la caja del rival (y #{hud.rival_sprite.y})")
check(hud.rival_sprite.bitmap.width == 248, "la barra llega a FOEPARTYBAR_X (#{hud.rival_sprite.bitmap.width})")
check(hud.rival_sprite.bitmap.height == 33, "Balls y barra 30 px por debajo (#{hud.rival_sprite.bitmap.height})")
check(hud.rival_sprite.z == 41, "la z de las Balls de la fila del juego")
hud_step("montado")

# --- Temporizador: aparece, avisa, parpadea y se acaba ------------------------
8.times { P2P::BattleHud.frame }
check(hud.timer_alpha == 255 && hud.timer_sprite.visible, "el temporizador no aparece (#{hud.timer_alpha})")
check(hud.timer_sprite.viewport.z > 99999, "debe ir por encima de la pantalla de equipo")
check(hud.timer_key[0] == 120 && hud.timer_key[1] == :normal, "al empezar: #{hud.timer_key.inspect}")
check(hud.timer_sprite.bitmap.texts.include?("2:00"), "texto: #{hud.timer_sprite.bitmap.texts.inspect}")
clock.advance(61)
P2P::BattleHud.frame
check(hud.timer_key[1] == :warn && hud.timer_key[0] == 59, "aviso: #{hud.timer_key.inspect}")
clock.advance(50)
P2P::BattleHud.frame
check(hud.timer_key[1] == :critical && hud.timer_key[0] == 9, "final: #{hud.timer_key.inspect}")
clock.advance(10)
P2P::BattleHud::Hook.update(nil)
check(hud.timer_key[1] == :expired && hud.timer_key[0] == 0, "acabado: #{hud.timer_key.inspect}")
check(hud.timer_sprite.bitmap.texts.include?("0:00"))
check(battle.p2p_turn.expired?, "el HUD avanza el reloj de la batalla en cada frame")
hud_step("fases")

# --- Pausa: congelado y en gris ------------------------------------------------
link = rig.link_a
$hud_paused = true
class << link
  alias_method :hud_real_connection, :connection
  def connection
    $hud_paused ? :paused : hud_real_connection
  end
end
battle.p2p_turn.restart(clock.call)
clock.advance(5)
P2P::BattleHud.frame
elapsed = battle.p2p_turn.elapsed
clock.advance(30)
P2P::BattleHud.frame
check(hud.timer_key[1] == :paused, "en pausa: #{hud.timer_key.inspect}")
check(battle.p2p_turn.elapsed == elapsed, "en pausa el reloj no corre")
$hud_paused = false
clock.advance(1)
P2P::BattleHud.frame
check(hud.timer_key[1] == :normal && battle.p2p_turn.elapsed == elapsed + 1, "tras la pausa sigue")
hud_step("pausa")

# --- Entre elecciones se funde ---------------------------------------------------
battle.p2p_turn_end
10.times { P2P::BattleHud.frame }
check(hud.timer_alpha == 0 && !hud.timer_sprite.visible, "entre elecciones no se ve")
hud_step("oculto entre elecciones")

# --- Esperando a que el otro llegue al turno: atenuado ----------------------------
battle.instance_variable_set(:@p2p_turn_sync, 30.0)
battle.p2p_turn_begin(7)
10.times { P2P::BattleHud.frame }
check(battle.p2p_turn.held?, "sin el hash del otro el reloj espera")
check(hud.timer_alpha == P2P::BattleHud::HELD_ALPHA, "atenuado mientras espera: #{hud.timer_alpha}")
check(hud.timer_key[1] == :held && hud.timer_key[0] == 120)
battle.p2p_turn_end
battle.instance_variable_set(:@p2p_turn_sync, 0.0)
hud_step("esperando al otro")

# --- Poke Balls: se leen al empezar cada eleccion ---------------------------------
battle.party2[0].hp = 0
battle.party2[2].status = 1
P2P::BattleHud.frame
check(hud.rival_states == [:ok, :ok, :ok], "entre elecciones no se vuelven a leer")
battle.p2p_turn_begin
check(hud.rival_states == [:ok, :status, :fainted], "al empezar la eleccion: #{hud.rival_states.inspect}")
check(P2P::BattleHud.remaining(hud.rival_states) == 2)
battle.p2p_turn_end
# La escena las oculta con la pantalla de equipo (pbFadeOutAndHide): el HUD
# no les vuelve a poner visible.
hud.rival_sprite.visible = false
battle.party2[1].hp = 0
battle.p2p_turn_begin
battle.p2p_turn_end
check(hud.rival_states == [:status, :fainted, :fainted])
check(!hud.rival_sprite.visible, "la visibilidad de las Balls la lleva la escena")
hud.rival_sprite.visible = true
hud_step("poke balls")

# --- Liberar: la escena primero (pbEndBattle) y despues el HUD -------------------
check(!P2P::BattleHud.close(Object.new), "no cierra el HUD de otra batalla")
check(P2P::BattleHud.current.equal?(hud))
scene.dispose_scene
P2P::BattleHud.frame
check(P2P::BattleHud.current.equal?(hud), "un frame con la escena ya cerrada no rompe nada")
check(P2P::BattleHud.close(battle), "no se cerro")
check(hud.disposed? && P2P::BattleHud.current.nil?)
check(alive_gfx == [0, 0, 0], "quedan sprites/bitmaps/viewports vivos: #{alive_gfx.inspect}")
P2P::BattleHud.frame
hud_step("liberado")

# --- Con los graficos del juego (pbResolveBitmap) --------------------------------
$resolved = []
def pbResolveBitmap(name)
  $resolved << name
  File.join($P2P_ROOT, "dist", "P2P", "gfx", "sparkle.png")
end
battle = battle_for(rig, rig.link_a)
# La caja del rival de la escena ("battlebox1") decide cuanto baja la fila.
box = Sprite.new(battle.scene.viewport)
box.bitmap = Bitmap.new(260, 70)
battle.scene.sprites["battlebox1"] = box
battle.p2p_turn_begin
hud = P2P::BattleHud.current
pedidos = (P2P::BattleHud::BALL_PICTURES.values + [P2P::BattleHud::LINEUP_PICTURE]).sort
check($resolved.sort == pedidos, "graficos de la fila del juego pedidos: #{$resolved.inspect}")
check(pedidos.include?("Graphics/Pictures/ballempty"), "tambien ballempty")
check(hud.rival_sprite.bitmap.blts == 7,
      "se copian la barra, las 3 Balls y los 3 huecos vacios del juego (#{hud.rival_sprite.bitmap.blts})")
check(hud.rival_sprite.y == 36 + 70, "debajo de la caja de la escena (y #{hud.rival_sprite.y})")
box.bitmap.dispose
battle.p2p_turn_end
# Esta vez el HUD primero (p. ej. un error antes de cerrar la escena).
P2P::BattleHud.close(battle)
check(!battle.scene.sprites.has_key?(P2P::BattleHud::RIVAL_KEY), "las Balls salen del hash de la escena")
battle.scene.dispose_scene
check(alive_gfx == [0, 0, 0], "con graficos del juego quedan vivos: #{alive_gfx.inspect}")
hud_step("graficos del juego")

# --- Un fallo cierra el HUD sin parar el combate -----------------------------------
battle = battle_for(rig, rig.link_a)
battle.p2p_turn_begin
hud = P2P::BattleHud.current
def battle.p2p_turn_tick
  raise "reloj roto"
end
P2P::BattleHud.frame
P2P::BattleHud.frame
check(P2P::BattleHud.current.nil? && hud.disposed?, "un fallo debe cerrar el HUD")
check($hud_logs.select { |l| l.include?("reloj roto") }.size == 1, "una sola linea en el log: #{$hud_logs.last(3).inspect}")
check($hud_logs.any? { |l| l.include?("HUD cerrado") })
battle.p2p_turn_end
battle.scene.dispose_scene
check(alive_gfx == [0, 0, 0], "tras el fallo quedan vivos: #{alive_gfx.inspect}")
hud_step("fallo al refrescar")

battle = battle_for(rig, rig.link_a)
rara = battle.scene
def rara.sprites
  raise "escena rara"
end
battle.p2p_turn_begin
check(P2P::BattleHud.current.nil?, "si no se puede montar, sin HUD")
check($hud_logs.any? { |l| l.include?("no se pudo montar") && l.include?("escena rara") })
check(battle.p2p_turn, "el combate sigue con su reloj")
battle.p2p_turn_end
battle.p2p_turn_begin
check(P2P::BattleHud.current.nil?, "no se reintenta en cada eleccion")
battle.p2p_turn_end
check(alive_gfx == [0, 0, 0], "lo montado a medias se libera: #{alive_gfx.inspect}")
hud_step("fallo al montar")

# --- Combate completo: HUD en el invitado (escena espejada) -----------------------
# Ultimas Balls dibujadas (tambien la lectura final de pbEndOfBattle).
class P2P::BattleHud::View
  alias_method :hud_fake_refresh_rival, :refresh_rival
  def refresh_rival
    hud_fake_refresh_rival
    $last_states = rival_states
  end
end
rig2 = HudRig.new
rig2.make_links
rig2.make_ready
$max_alpha = 0
$last_states = nil
$frames = 0
pump_a = proc { rig2.host.update; rig2.link_a.update; rig2.clock.advance(0.02); Thread.pass }
pump_b = proc do
  rig2.guest.update
  rig2.link_b.update
  P2P::BattleHud.frame
  view = P2P::BattleHud.current
  if view
    $frames += 1
    $max_alpha = [$max_alpha, view.timer_alpha].max
  end
  rig2.clock.advance(0.02)
  Thread.pass
end
script = AutoScript.new([[:fight, 0]] * 80)
battle_a = rig2.make_battle(rig2.link_a, script, pump_a, :hud => false)
battle_b = rig2.make_battle(rig2.link_b, script.dup, pump_b, :mirror => true)
results = {}
errors = []
threads = [[:a, battle_a], [:b, battle_b]].map do |name, b|
  Thread.new do
    begin
      results[name] = b.pbStartBattle(true)
    rescue Exception => e
      errors << "#{name}: #{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(' | ')}"
    end
  end
end
threads.each do |t|
  unless t.join(60)
    threads.each { |x| x.kill }
    hud_fail("el combate con HUD se colgo: #{rig2.logs.last(5).inspect}")
  end
end
check(errors.empty?, errors.join(" ; "))
check(results[:a] > 0 && results[:a] == results[:b], "finales: #{results.inspect}")
ha = rig2.link_a.local_hashes
hb = rig2.link_b.local_hashes
check(ha.size >= 2 && ha.keys.sort == hb.keys.sort, "turnos: #{ha.keys.inspect} / #{hb.keys.inspect}")
ha.keys.each { |t| check(ha[t][0] == hb[t][0], "hash distinto en el turno #{t} con el HUD") }
check(rig2.link_a.desync.nil? && rig2.link_b.desync.nil?, "desincronizacion con el HUD")
check($frames > 0 && $max_alpha == 255, "el temporizador no se vio en el combate (#{$max_alpha})")
check($last_states == P2P::BattleHud.ball_states(battle_b.party1),
      "el invitado ve las Balls del anfitrion: #{$last_states.inspect}")
check(P2P::BattleHud.current.nil?, "el HUD se libera al terminar la batalla")
check(alive_gfx == [0, 0, 0], "tras el combate quedan vivos: #{alive_gfx.inspect}")
hud_step("combate espejado")

puts "HUD TODO OK"
