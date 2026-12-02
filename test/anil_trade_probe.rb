# Subproceso: adaptadores de intercambio de Pokemon Anil (Essentials v21).
# Comprueba que el guardado usa Game.save (no pbSave) y la ranura de Multi Save.
require File.expand_path(File.join(File.dirname(__FILE__), "test_helper"))

module Essentials; VERSION = "21.1"; end
module GameData; end
module Settings; GAME_VERSION = "4.14"; end

Player = Struct.new(:save_slot, :party, :id, :name, :gender, :pokedex) unless defined?(Player)
$player = Player.new("Partida 1", [], 12345, "Luis", 0, nil)

module Game
  class << self
    attr_accessor :calls
    def save(*args)
      self.calls ||= []
      self.calls << args
      true
    end
  end
end

module SaveData
  def self.get_full_path(slot)
    "SAVES/#{slot}.rxdata"
  end
end

P2P::Anil.install_adapters
adapter = P2P::Trade::GameAdapter.new(:backup_dir => "P2P/copias")

raise "save_slot no usa la ranura" if adapter.save_slot == 0
raise "save_file no usa Multi Save" unless adapter.save_file == "SAVES/Partida 1.rxdata"
raise "save! fallo" unless adapter.save! == true
raise "Game.save no se llamo sin argumentos: #{Game.calls.inspect}" unless Game.calls == [[]]
raise "el menu de Anil debe ofrecer Combatir" unless P2P::MenuModel::COMMANDS.include?("Combatir")
raise "el menu de Anil debe ofrecer Aleatorio" unless P2P::MenuModel::LEVEL_OPTIONS.include?("Aleatorio")

class FakeRandomPkmn
  attr_accessor :level, :stats, :healed
  def initialize; @level = 100; @stats = false; @healed = false; end
  def calcStats; @stats = true; end
  def heal; @healed = true; end
end
module RandomTeamGenerator
  def self.generate_team
    (1..6).map { FakeRandomPkmn.new }
  end
end
raise "AnilRandom no disponible" unless P2P::AnilRandom.available?
raise "AnilRandom no genero el equipo" unless P2P::AnilRandom.prepare
raise "AnilRandom no devuelve 6" unless P2P::AnilRandom.team.length == 6
raise "AnilRandom no ajusta el nivel" unless P2P::AnilRandom.team.all? { |p| p.level == 50 }
raise "AnilRandom no calcula estadisticas" unless P2P::AnilRandom.team.all? { |p| p.stats }
raise "AnilRandom no cura" unless P2P::AnilRandom.team.all? { |p| p.healed }
P2P::AnilRandom.clear
raise "AnilRandom no limpia" unless P2P::AnilRandom.team.nil?

# La revision usa P2P::Game.call(:pbMessage, ...), no Kernel.pbMessage.
module P2P::Trade
  def self.describe(_pkmn); "Pokemon de prueba"; end
end
def pbMessage(message, commands = nil, cmd = 0)
  $review = [message, commands, cmd]
  2
end
ui = P2P::Trade::GameUi.new
local = Struct.new(:name).new("Luis")
raise "la revision no devolvio :change" unless ui.review(nil, local, "Ana") == :change
raise "la revision no uso P2P::Game.call" unless $review && $review[1] == P2P::Trade::GameUi::REVIEW
raise "la revision no pidio las opciones" unless $review[2] == P2P::Trade::GameUi::REVIEW.length

puts "PROBE OK"
