# Codec de Pokemon Anil (Essentials v21) con un Pokemon simulado: especies y
# movimientos como simbolos, IV/EV como hashes y Pokemon::Move con PP.
class TestAnilCodec < TinyTest::Case
  STATS = [:HP, :ATTACK, :DEFENSE, :SPEED, :SPATK, :SPDEF]

  def setup
    [:GameData, :Pokemon, :Owner, :Essentials, :Settings].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
    eval <<-RUBY, TOPLEVEL_BINDING
      module GameData
        class Species
          def self.exists?(id); [:PIKACHU, :EEVEE].include?(id); end
          def self.get(id); new(id); end
          attr_reader :id, :name
          def initialize(id); @id = id; @name = id.to_s.capitalize; end
        end
        class Move
          def self.exists?(id); [:THUNDERSHOCK, :TACKLE].include?(id); end
          def self.get(id); new(id); end
          attr_reader :id, :name
          def initialize(id); @id = id; @name = id.to_s.capitalize; end
        end
        class Item
          def self.exists?(id); id == :ORANBERRY; end
          def self.get(id); new(id); end
          attr_reader :id, :name
          def initialize(id); @id = id; @name = id.to_s.capitalize; end
        end
      end
      class Owner
        attr_reader :id, :name, :gender, :language
        def initialize(id, name, gender, language)
          @id = id; @name = name; @gender = gender; @language = language
        end
      end
      class Pokemon
        class Move
          attr_reader :id, :pp, :ppup
          def initialize(id); @id = id; @ppup = 0; @pp = 30; end
          def ppup=(value); @ppup = value; end
          def pp=(value); @pp = value; end
        end
        attr_accessor :species, :form_simple, :level, :exp, :personalID, :owner,
                      :hp, :iv, :ev, :pokerus, :item, :status, :moves, :name,
                      :happiness, :poke_ball, :gender, :nature, :ability,
                      :obtain_method, :obtain_map, :obtain_level, :timeReceived,
                      :totalhp, :attack, :defense, :spatk, :spdef, :speed
        attr_writer :shiny
        def initialize(species, level, owner = nil, withMoves = true, recheck_form = true)
          @species = species; @level = level; @owner = owner; @form_simple = 0
          @exp = 100; @personalID = 0x1234; @hp = 20; @iv = {}; @ev = {}
          STATS_V21.each { |s| @iv[s] = 15; @ev[s] = 4 }
          @pokerus = 0; @item = nil; @status = nil; @moves = []
          @name = nil; @happiness = 70; @poke_ball = :POKEBALL; @gender = 0
          @nature = :MODEST; @ability = :STATIC; @shiny = false
          @obtain_method = 0; @obtain_map = 12; @obtain_level = level
          @timeReceived = 1700000000
        end
        STATS_V21 = [:HP, :ATTACK, :DEFENSE, :SPEED, :SPATK, :SPDEF]
        def shiny?; !!@shiny; end
        def calc_stats; self.totalhp = 20; end
      end
      module Essentials; VERSION = "21.1"; end
      module Settings; GAME_VERSION = "4.14"; end
    RUBY
  end

  def teardown
    [:GameData, :Pokemon, :Owner, :Essentials, :Settings].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
  end

  def pokemon
    owner = Owner.new(0xABCDE, "Luis", 0, 2)
    pkmn = Pokemon.new(:PIKACHU, 25, owner)
    pkmn.moves = [Pokemon::Move.new(:THUNDERSHOCK), Pokemon::Move.new(:TACKLE)]
    pkmn.moves[0].pp = 12
    pkmn.moves[0].ppup = 2
    pkmn.item = :ORANBERRY
    pkmn.shiny = true
    pkmn.name = "Chispas"
    pkmn
  end

  def test_roundtrip_de_un_pokemon_v21
    original = pokemon
    blob = P2P::Anil.encode(original)
    assert(blob[0, 4] == "PAK1", "el blob no lleva el magic de Anil")
    copy = P2P::Anil.decode(blob)
    assert_equal(:PIKACHU, copy.species)
    assert_equal(25, copy.level)
    assert_equal("Chispas", copy.name)
    assert_equal(2, copy.moves.length)
    assert_equal(:THUNDERSHOCK, copy.moves[0].id)
    assert_equal(12, copy.moves[0].pp)
    assert_equal(2, copy.moves[0].ppup)
    assert_equal(:ORANBERRY, copy.item)
    assert_equal(true, copy.shiny?)
    assert_equal(15, copy.iv[:HP])
    assert_equal(4, copy.ev[:HP])
    assert_equal(0x1234, copy.personalID)
    assert_equal(0xABCDE, copy.owner.id)
    assert_equal("Luis", copy.owner.name)
    assert_equal(P2P::Anil.encode(original), P2P::Anil.encode(copy),
                 "codificar la copia no da los mismos bytes")
  end

  def test_check_pasa_y_la_identidad_es_stable
    original = pokemon
    assert(P2P::Anil.check(original).is_a?(String))
    assert_equal(P2P::Anil.identity(original), P2P::Anil.identity(pokemon))
    assert_include(P2P::Anil.species_label(original), "Pikachu")
  end

  def test_rechaza_blob_de_otro_juego_y_checksum_roto
    original = pokemon
    blob = P2P::Anil.encode(original)
    begin
      P2P::Anil.decode("PZK" + blob)
      raise "acepto un blob de otro juego"
    rescue P2P::Anil::Error
    end
    roto = blob.dup
    roto[10] = (roto[10, 1].unpack("C")[0] ^ 1).chr
    begin
      P2P::Anil.decode(roto)
      raise "acepto un checksum incorrecto"
    rescue P2P::Anil::Error
    end
  end
end
