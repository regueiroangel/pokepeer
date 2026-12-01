# -*- coding: utf-8 -*-
# Clases FALSAS del juego para probar el codec de Pokemon, el intercambio y
# el combate fuera del juego. Imitan la forma de las de Pokemon Z v2.18:
#   PokeBattle_Pokemon -> 123 - PokeBattle_Pokemon.rb (variables de 6-56 y
#                         initialize de 888-976; formas 124, oscuros 126)
#   PBMove             -> 065 - PBMove.rb:65-89
#   PokemonMail        -> 120 - PItem_Mail.rb:2-13
#   PBSpecies/PBMoves/PBItems/$ItemData/PBExperience -> datos compilados
# Solo se definen si no existen (varios tests pueden cargar este archivo).
# Uso: require File.join(File.dirname(__FILE__), "fake_game")

unless defined?(PokeBattle_Pokemon)
  module PBSpecies
    BULBASAUR = 1
    PIKACHU = 25
    RAICHU = 26
    MACHOKE = 67
    MACHAMP = 68
    KADABRA = 64
    ALAKAZAM = 65
    RESHIRAM = 643
    KYUREM = 646
    NAMES = { 1 => "Bulbasaur", 25 => "Pikachu", 26 => "Raichu", 64 => "Kadabra",
              65 => "Alakazam", 67 => "Machoke", 68 => "Machamp",
              643 => "Reshiram", 646 => "Kyurem" }

    def self.maxValue
      721
    end

    def self.getName(id)
      NAMES[id] || "Especie#{id}"
    end
  end

  module PBMoves
    POUND = 1
    TACKLE = 33
    THUNDERSHOCK = 84
    THUNDERBOLT = 85
    PSYCHIC = 94
    SURF = 57

    def self.maxValue
      621
    end

    def self.getName(id)
      "Movimiento#{id}"
    end
  end

  module PBItems
    POTION = 17
    LEFTOVERS = 234
    GRASSMAIL = 137

    def self.maxValue
      700
    end

    def self.getName(id)
      "Objeto#{id}"
    end
  end

  # $ItemData[id] es un array de datos por objeto (116 - PItem_Items.rb:7).
  $ItemData = []
  [PBItems::POTION, PBItems::LEFTOVERS, PBItems::GRASSMAIL].each do |id|
    $ItemData[id] = [id, "OBJ#{id}"]
  end

  # Curva sencilla: exp = nivel^3 (la "media rapida" del juego).
  module PBExperience
    MAXLEVEL = 100

    def self.pbGetMaxExperience(growth)
      MAXLEVEL ** 3
    end

    def self.pbGetStartExperience(level, growth)
      level ** 3
    end

    def self.pbGetLevelFromExperience(exp, growth)
      exp = MAXLEVEL ** 3 if exp > MAXLEVEL ** 3
      level = 0
      level += 1 while (level + 1) ** 3 <= exp
      level
    end
  end

  class PBMove
    attr_reader :id
    attr_accessor :pp, :ppup

    BASE_PP = { 1 => 35, 33 => 35, 84 => 30, 85 => 15, 94 => 10, 57 => 15 }

    def initialize(id)
      @id = id
      @pp = (BASE_PP[id] || 0)
      @ppup = 0
    end

    def totalpp
      base = BASE_PP[@id] || 0
      base + (base * @ppup / 5)
    end
  end

  class PokemonMail
    attr_accessor :item, :message, :sender, :poke1, :poke2, :poke3

    def initialize(item, message, sender, poke1 = nil, poke2 = nil, poke3 = nil)
      @item = item
      @message = message
      @sender = sender
      @poke1 = poke1
      @poke2 = poke2
      @poke3 = poke3
    end
  end

  class PokeBattle_Pokemon
    attr_reader :totalhp, :attack, :defense, :speed, :spatk, :spdef
    attr_accessor :iv, :ev, :species, :personalID, :trainerID, :hp, :pokerus,
                  :item, :itemRecycle, :itemInitial, :belch, :mail, :fused,
                  :name, :exp, :happiness, :status, :statusCount, :eggsteps,
                  :moves, :firstmoves, :ballused, :markings, :obtainMode,
                  :obtainMap, :obtainText, :obtainLevel, :hatchedMap, :language,
                  :ot, :otgender, :abilityflag, :genderflag, :natureflag,
                  :shinyflag, :ribbons, :expshare, :cool, :beauty, :cute,
                  :smart, :tough, :sheen, :formTime, :heartgauge, :shadow,
                  :hypermode, :savedev, :savedexp, :shadowmoves, :shadowmovenum,
                  :chatter, :timeReceived, :timeEggHatched

    # Como 123 - PokeBattle_Pokemon.rb:888-976, sin leer archivos.
    def initialize(species, level, ot = "Ana", trainer_id = 0x12345678)
      @timeReceived = 1_700_000_000
      @species = species
      @personalID = (species * 7919 + level * 104729) & 0xFFFFFFFF
      @hp = 1
      @totalhp = 1
      @ev = [0, 0, 0, 0, 0, 0]
      @iv = [31, 20, 10, 5, 0, 15]
      @trainerID = trainer_id
      @ot = ot
      @otgender = 1
      @language = 7
      @happiness = 70
      @name = PBSpecies.getName(species)
      @eggsteps = 0
      @status = 0
      @statusCount = 0
      @item = 0
      @mail = nil
      @fused = nil
      @ribbons = []
      @moves = []
      @ballused = 0
      self.level = level
      calcStats
      @hp = @totalhp
      @obtainMap = 23
      @obtainText = nil
      @obtainLevel = level
      @obtainMode = 0
      @hatchedMap = 0
      @moves = [PBMove.new(PBMoves::TACKLE), PBMove.new(PBMoves::THUNDERSHOCK),
                PBMove.new(0), PBMove.new(0)]
    end

    def form
      @form || 0
    end

    def form=(value)
      @form = value
      calcStats
    end

    def level
      PBExperience.pbGetLevelFromExperience(@exp, growthrate)
    end

    def level=(value)
      raise ArgumentError, "nivel no valido" if value < 1 || value > PBExperience::MAXLEVEL
      @exp = PBExperience.pbGetStartExperience(value, growthrate)
    end

    def growthrate
      2
    end

    def isEgg?
      @eggsteps.to_i > 0
    end

    def egg?
      isEgg?
    end

    def isShadow?
      !!(@shadow && @heartgauge && @heartgauge >= 0)
    end

    def publicID
      @trainerID & 0xFFFF
    end

    def isForeign?(trainer)
      @trainerID != trainer.id || @ot != trainer.name
    end

    def gender
      @genderflag || 0
    end

    # Formula de 123:840-881 con base 50 en todo (la forma suma 10).
    def calcStats
      level = self.level
      base = 50 + form * 10
      stats = []
      6.times do |i|
        if i == 0
          stats << ((base * 2 + @iv[i] + (@ev[i] >> 2)) * level / 100) + level + 10
        else
          stats << ((base * 2 + @iv[i] + (@ev[i] >> 2)) * level / 100) + 5
        end
      end
      diff = @totalhp - @hp
      @totalhp = stats[0]
      @hp = @totalhp - diff
      @hp = 0 if @hp <= 0
      @hp = @totalhp if @hp > @totalhp
      @attack, @defense, @speed, @spatk, @spdef = stats[1, 5]
    end

    def heal
      @hp = @totalhp
      @status = 0
    end
  end

  # Pokemon "completo": todos los campos de la lista blanca con valores no
  # triviales, para comprobar que no se pierde ninguno por el camino.
  def fake_full_pokemon
    p = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 42, "Ana", 0xDEADBEEF)
    p.name = "Chispa"
    p.form = 1
    p.instance_variable_set("@forcedform", nil)
    p.formTime = 1_700_000_123
    p.ev = [252, 4, 0, 0, 252, 0]
    p.iv = [31, 31, 31, 0, 31, 30]
    p.calcStats
    p.hp = p.totalhp - 3
    p.status = 3
    p.statusCount = 2
    p.pokerus = 0x13
    p.item = PBItems::LEFTOVERS
    p.itemRecycle = 0
    p.itemInitial = PBItems::LEFTOVERS
    p.belch = false
    p.mail = PokemonMail.new(PBItems::GRASSMAIL, "Hola, ¿qué tal?", "Ana",
                             [25, 0, true, 1, false, false], nil, [1, 1, false, 0, false, true])
    p.happiness = 220
    p.moves[2] = PBMove.new(PBMoves::THUNDERBOLT)
    p.moves[2].ppup = 3
    p.moves[2].pp = 20
    p.moves[0].pp = 7
    p.firstmoves = [PBMoves::TACKLE, PBMoves::THUNDERSHOCK]
    p.ballused = 4
    p.markings = 5
    p.obtainMode = 2
    p.obtainText = "Ciudad Luminalia"
    p.hatchedMap = 12
    p.otgender = 1
    p.abilityflag = 2
    p.genderflag = 1
    p.natureflag = 13
    p.shinyflag = true
    p.ribbons = [1, 5, 9]
    p.expshare = true
    p.cool = 10
    p.beauty = 20
    p.cute = 30
    p.smart = 40
    p.tough = 50
    p.sheen = 60
    p.timeEggHatched = 1_600_000_000
    p.heartgauge = 0
    p.shadow = false
    p.hypermode = false
    p.savedev = [0, 0, 0, 0, 0, 0]
    p.savedexp = 0
    p.shadowmoves = nil
    p.shadowmovenum = 0
    p
  end
end
