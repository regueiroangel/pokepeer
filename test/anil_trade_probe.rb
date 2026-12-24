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
raise "con ranura se puede intercambiar" unless adapter.ready_problem.nil?
$player.save_slot = nil
raise "sin guardar nunca hay que avisar antes" unless adapter.ready_problem.to_s.include?("Guarda")
$player.save_slot = "Partida 1"
raise "save! fallo" unless adapter.save! == true
raise "Game.save no se llamo sin argumentos: #{Game.calls.inspect}" unless Game.calls == [[]]
raise "el menu de Anil debe ofrecer Combatir" unless P2P::MenuModel::COMMANDS.include?("Combatir")
raise "el menu de Anil debe ofrecer Aleatorio" unless P2P::MenuModel::LEVEL_OPTIONS.include?("Aleatorio")

class FakeRandomPkmn
  attr_accessor :level, :stats, :healed
  def initialize; @level = 100; @stats = false; @healed = false; end
  def calc_stats; @stats = true; end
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

# Reto aleatorio en Anil: los dos llevan equipo al azar (antes solo el que
# retaba, y el otro no se enteraba), y un equipo al azar que sobre de un reto
# rechazado no sale en el siguiente combate normal.
module FakeCodec
  def self.encode(pkmn); pkmn.is_a?(FakeRandomPkmn) ? "azar" : "propio"; end
  def self.decode(blob); blob; end
end
P2P::BattleTeam.singleton_class.send(:define_method, :codec) { FakeCodec }
class PipeSession
  attr_accessor :other, :role, :inbox
  def initialize(role); @role = role; @inbox = []; end
  def connected?; true; end
  def paused?; false; end
  def peer; { "name" => "Otro" }; end
  def identity; { "name" => "Yo" }; end
  def send_message(type, values); @other.inbox << [type, values]; true; end
  def send_bulk(type, data); @other.inbox << [type, data]; 1; end
  def take(_types); list = @inbox; @inbox = []; list; end
end
$player.party = [Object.new]
def reto(random)
  a, b = PipeSession.new(:host), PipeSession.new(:guest)
  a.other, b.other = b, a
  links = [a, b].map do |s|
    link = nil
    provider = proc { P2P::BattleNet.instance_variable_set(:@link, link); P2P::BattleNet.local_team_blob }
    link = P2P::BattleLink.new(s, :codec => FakeCodec, :team_provider => provider)
  end
  links[0].challenge!(50, :random => random)
  links[1].update
  avisado = links[1].incoming_info[:random]
  links[1].answer!(true)
  4.times { links.each { |l| l.update } }
  [links, avisado]
end
links, avisado = reto(true)
raise "el rival no sabe que es aleatorio" unless avisado
raise "no llega a listo: #{links.map { |l| l.state }.inspect}" unless links.all? { |l| l.ready? }
equipos = links[0].setup.values_at(:host_team, :guest_team).map { |t| P2P::BattleTeam.decode(t, FakeCodec) }
raise "no llevan los dos equipo al azar: #{equipos.inspect}" unless equipos == [["azar"] * 6] * 2
raise "queda sin equipo al azar que comprobar" if P2P::AnilRandom.team.nil?
links, = reto(false)
equipos = links[0].setup.values_at(:host_team, :guest_team).map { |t| P2P::BattleTeam.decode(t, FakeCodec) }
raise "sale el equipo al azar en un combate normal: #{equipos.inspect}" unless equipos == [["propio"]] * 2

# La revision usa P2P::Game.call(:pbMessage, ...), no Kernel.pbMessage, y los
# datos de v21: especie, movimientos y objeto son simbolos (antes, NoMethodError
# de Symbol#to_i y el intercambio se cancelaba siempre).
class FakeTradePkmn
  Owner = Struct.new(:id, :name)
  Move = Struct.new(:id)
  def species; :PIKACHU; end
  def name; "Chispas"; end
  def level; 25; end
  def shiny?; false; end
  def owner; Owner.new(123, "Luis"); end
  def item; :ORANBERRY; end
  def nature; :MODEST; end
  def ability; :STATIC; end
  def moves; [Move.new(:TACKLE)]; end
end
def pbMessage(message, commands = nil, cmd = 0)
  $review = [message, commands, cmd]
  2
end
ui = P2P::Trade::GameUi.new
local = Struct.new(:name).new("Luis")
raise "la revision no devolvio :change" unless ui.review(FakeTradePkmn.new, local, "Ana") == :change
raise "la revision no uso P2P::Game.call" unless $review && $review[1] == P2P::Trade::GameUi::REVIEW
raise "la revision no ensena los datos" unless $review[0].include?("ORANBERRY")
raise "la revision no pidio las opciones" unless $review[2] == P2P::Trade::GameUi::REVIEW.length

puts "PROBE OK"
