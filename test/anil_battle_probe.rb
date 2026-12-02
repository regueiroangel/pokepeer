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

puts "PROBE OK"
