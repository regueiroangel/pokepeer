# Subproceso: instalacion del combate en un juego con la API de v21
# (Battle / Battle::Battler / Battle::Move / Battle::Scene).
require File.expand_path(File.join(File.dirname(__FILE__), "test_helper"))

module Essentials; VERSION = "21.1"; end
module GameData; end
module Settings; GAME_VERSION = "4.14"; end

class Battle
  def self.name; "Battle"; end
  class Battler; end
  class Move; end
  class Scene
    def pbShowWindow(_type); end
    def pbGraphicsUpdate; end
    def pbFrameUpdate(_cw = nil); end
  end
end

raise "Game no reconoce el combate v21" unless P2P::Game.battle_supported?
raise "BattleGame no se instalo" unless P2P::BattleGame.install
raise "BattleGame no quedo instalado" unless P2P::BattleGame.installed?
raise "P2PLinkBattle no hereda de Battle" unless P2PLinkBattle < ::Battle
raise "falta LinkBattle" unless P2PLinkBattle.include?(P2P::LinkBattle)
raise "falta AnilBattle" unless P2PLinkBattle.include?(P2P::AnilBattle)
raise "falta la espera de la escena v21" unless Battle::Scene.method_defined?(:p2p_wait_frame)

# Fondo: en v21 lo pone prepare_battle, que el combate link no usa.
$fondos = ["Playa", "indoor1", "water", "water_cueva", "Especial"]
def pbResolveBitmap(path)
  name = path[/\AGraphics\/Battlebacks\/(.+)_bg\z/, 1]
  $fondos.include?(name) ? path : nil
end
FakeMeta = Struct.new(:battle_background, :battle_environment)
FakeMap = Struct.new(:metadata)
FakeGlobal = Struct.new(:nextBattleBack, :surfing)
def fondo(meta, siguiente = nil, surf = false)
  $game_map = FakeMap.new(meta)
  $PokemonGlobal = FakeGlobal.new(siguiente, surf)
  battle = Object.new
  battle.instance_variable_set(:@backdrop, "")
  P2P::BattleGame.apply_v21_backdrop(battle)
  battle.instance_variable_get(:@backdrop)
end
[["Playa", fondo(FakeMeta.new("Playa", nil))],
 ["indoor1", fondo(FakeMeta.new(nil, nil))],
 ["indoor1", fondo(FakeMeta.new("NoExiste", nil))],
 ["indoor1", fondo(nil)],
 ["Especial", fondo(FakeMeta.new("Playa", nil), "Especial")],
 ["water", fondo(FakeMeta.new("Playa", nil), nil, true)],
 ["water_cueva", fondo(FakeMeta.new("Playa", :Cave), nil, true)]].each_with_index do |(espera, sale), i|
  raise "fondo #{i}: #{sale.inspect} en vez de #{espera.inspect}" unless espera == sale
end
$fondos = []
raise "sin archivos no debe tocar el fondo" unless fondo(FakeMeta.new("Playa", nil)) == ""

puts "PROBE OK"
