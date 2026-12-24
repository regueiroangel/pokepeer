# Codec de Pokemon Anil (Essentials v21) con un Pokemon simulado: especies y
# movimientos como simbolos, IV/EV como hashes y Pokemon::Move con PP.
class TestAnilCodec < TinyTest::Case
  STATS = [:HP, :ATTACK, :DEFENSE, :SPEED, :SPATK, :SPDEF]

  def setup
    [:GameData, :Pokemon, :Owner, :Mail, :Essentials, :Settings].each do |name|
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
          def self.exists?(id); [:ORANBERRY, :AIRMAIL].include?(id); end
          def self.get(id); new(id); end
          attr_reader :id, :name
          def initialize(id); @id = id; @name = id.to_s.capitalize; end
        end
        class Nature
          def self.exists?(id); [:MODEST, :JOLLY].include?(id); end
          def self.get(id); Item.new(id); end
        end
        class Ribbon
          def self.exists?(id); id == :CHAMPION; end
        end
        class GrowthRate
          class << self; attr_accessor :max_level; end
          self.max_level = 100
        end
      end
      class Mail
        attr_accessor :item, :message, :sender, :poke1, :poke2, :poke3
        def initialize(*args)
          @item, @message, @sender, @poke1, @poke2, @poke3 = args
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
          STATS_V21.each { |s| @iv[s] = rand(32); @ev[s] = 4 }
          calc_stats
          @pokerus = 0; @item = nil; @status = nil; @moves = []
          @name = nil; @happiness = 70; @poke_ball = :POKEBALL; @gender = 0
          @nature = :MODEST; @ability = :STATIC; @shiny = false
          @obtain_method = 0; @obtain_map = 12; @obtain_level = level
          @timeReceived = 1700000000
        end
        STATS_V21 = [:HP, :ATTACK, :DEFENSE, :SPEED, :SPATK, :SPDEF]
        def shiny?; !!@shiny; end
        # Como el juego: hp= recorta al maximo y calc_stats mueve los PS.
        def hp=(value); @hp = value.clamp(0, @totalhp || 1); end
        def status=(value); @status = value if @hp.to_i > 0; end
        def calc_stats
          antes = @totalhp || 1
          @totalhp = 20 + @iv[:HP]
          self.hp = @hp + @totalhp - antes if @hp > 0
        end
      end
      module Essentials; VERSION = "21.1"; end
      module Settings; GAME_VERSION = "4.14"; end
    RUBY
  end

  def teardown
    [:GameData, :Pokemon, :Owner, :Mail, :Essentials, :Settings].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
  end

  def pokemon
    owner = Owner.new(0xABCDE, "Luis", 0, 2)
    pkmn = Pokemon.new(:PIKACHU, 25, owner)
    pkmn.iv = {}
    Pokemon::STATS_V21.each { |s| pkmn.iv[s] = 15 }
    pkmn.calc_stats
    pkmn.hp = 20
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
    assert(blob[0, 4] == "PAK2", "el blob no lleva el magic de Anil")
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

  # Todo esto se perdia (o cambiaba) al intercambiar en Anil.
  def test_no_se_pierde_nada_al_intercambiar
    original = pokemon
    original.hp = 7
    original.status = :POISON
    extras = {
      :nature_for_stats => :JOLLY, :ability_index => 2, :super_shiny => true,
      :ivMaxed => { :HP => true }, :statusCount => 3, :first_moves => [:TACKLE],
      :ribbons => [:CHAMPION], :markings => [0, 1, 2], :cool => 40,
      :obtain_text => "Pueblo A\303\261il".dup.force_encoding("UTF-8"),
      :hatched_map => 9, :timeEggHatched => 4_000_000_000,
      :evo_move_count => { :TACKLE => 12 }, :evo_recoil_count => 200,
      :shiny_leaf => 2
    }
    extras.each { |name, value| original.instance_variable_set("@#{name}", value) }
    original.instance_variable_set(:@mail, Mail.new(:AIRMAIL, "hola", "Luis",
                                                    [:EEVEE, 0, true, 0, false, false], nil, nil))
    original.instance_variable_set(:@fused, Pokemon.new(:EEVEE, 10, original.owner))
    copy = P2P::Anil.decode(P2P::Anil.encode(original))
    assert_equal(7, copy.hp, "llega con otros PS")
    assert_equal(:POISON, copy.status)
    extras.each do |name, value|
      assert_equal(value, copy.instance_variable_get("@#{name}"), "se pierde #{name}")
    end
    mail = copy.instance_variable_get(:@mail)
    assert_equal(["hola", "Luis", [:EEVEE, 0, true, 0, false, false]],
                 [mail.message, mail.sender, mail.poke1])
    assert_equal(:EEVEE, copy.instance_variable_get(:@fused).species)
  end

  def test_debilitado_llega_debilitado
    original = pokemon
    original.hp = 0
    assert_equal(0, P2P::Anil.decode(P2P::Anil.encode(original)).hp)
  end

  def test_datos_extra_que_no_existen_se_ignoran
    original = pokemon
    original.instance_variable_set(:@ribbons, [:CHAMPION, :INVENTADA])
    original.instance_variable_set(:@nature_for_stats, :INVENTADA)
    copy = P2P::Anil.decode(P2P::Anil.encode(original))
    assert_equal([:CHAMPION], copy.instance_variable_get(:@ribbons))
    assert_equal(nil, copy.instance_variable_get(:@nature_for_stats))
  end

  # Un diario de intercambio pendiente puede llevar un blob de la beta.8.
  def test_lee_los_blobs_de_la_version_anterior
    original = pokemon
    blob = P2P::Anil.encode(original)
    extras = P2P::Anil.encode_extras(original, 0)
    body = blob[4, blob.bytesize - 8 - extras.bytesize]
    viejo = "PAK1".dup.force_encoding("BINARY") + body + [P2P::Anil.hash(body)].pack("N")
    assert_equal("Chispas", P2P::Anil.decode(viejo).name)
  end

  def test_revision_y_reglas_del_intercambio
    original = pokemon
    texto = P2P::Anil.describe(original)
    ["Pikachu Nv. 25 \"Chispas\" (shiny)", "EO Luis", "Oranberry",
     "Thundershock, Tackle"].each { |parte| assert_include(texto, parte) }
    assert_equal(nil, P2P::Trade.receive_problem(original))
    GameData::GrowthRate.max_level = 14
    assert_include(P2P::Trade.receive_problem(original).to_s, "tope de nivel")
    GameData::GrowthRate.max_level = 100
    original.instance_variable_set(:@steps_to_hatch, 500)
    assert_include(P2P::Trade.receive_problem(original).to_s, "huevo")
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
