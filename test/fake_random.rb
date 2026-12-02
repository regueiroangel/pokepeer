# Doble de los datos del juego para el modo aleatorio (interfaz de
# P2P::RandomTeam::GameData) y un generador falso que usa el rand global, como
# pbRandomPokemonFromRule. Los Pokemon son FakePkmn (test_battle.rb), asi que
# sirven tambien para la batalla falsa y FakePokemonCodec.
require File.join(File.dirname(__FILE__), "test_battle") unless defined?(FakePkmn)

module FakeRandom
  T = { :NORMAL => 0, :FIRE => 1, :WATER => 2, :GRASS => 3, :POISON => 4,
        :FIGHTING => 5, :ELECTRIC => 6 }
  ITEMS = { :LEFTOVERS => 1, :LIFEORB => 2, :SITRUSBERRY => 3, :LUMBERRY => 4,
            :FOCUSSASH => 5, :EXPERTBELT => 6, :CHOICESCARF => 7, :CHOICEBAND => 8,
            :CHOICESPECS => 9, :ASSAULTVEST => 10, :SILKSCARF => 11, :FLAMEORB => 12,
            :TOXICORB => 13, :LIGHTCLAY => 14, :HEATROCK => 15, :BLACKSLUDGE => 16,
            :WEAKNESSPOLICY => 17, :ROCKYHELMET => 18, :SHELLBELL => 19,
            :SCOPELENS => 20, :WIDELENS => 21, :QUICKCLAW => 22, :BRIGHTPOWDER => 23,
            :KINGSROCK => 24 }
  ABILITIES = { :TRUANT => 90, :SLOWSTART => 91, :GUTS => 92, :BLAZE => 93,
                :TORRENT => 94, :OVERGROW => 95, :LEVITATE => 96, :INTIMIDATE => 97,
                :POISONHEAL => 98 }
  # id => [potencia, tipo, categoria (0 fis, 1 esp, 2 estado), funcion, prioridad]
  MOVES = {
    1 => [90, 1, 1, 10, 0],   2 => [75, 1, 0, 10, 0],  3 => [90, 2, 1, 0, 0],
    4 => [80, 2, 0, 0, 0],    5 => [120, 3, 0, 0, 0],  6 => [75, 3, 1, 221, 0],
    7 => [90, 4, 1, 5, 0],    8 => [40, 0, 0, 0, 0],   9 => [40, 0, 0, 0, 1],
    10 => [85, 0, 0, 7, 0],   11 => [120, 5, 0, 0, 0], 12 => [90, 6, 1, 7, 0],
    13 => [75, 6, 0, 7, 0],   14 => [110, 1, 1, 10, 0],
    20 => [0, 0, 2, 46, 0],   21 => [0, 0, 2, 170, 4], 22 => [0, 4, 2, 6, 0],
    100 => [0, 0, 2, 1, 0],   101 => [0, 0, 2, 2, 0],  102 => [70, 0, 0, 126, 0],
    103 => [0, 0, 2, 162, 0], 104 => [0, 1, 2, 255, 0], 105 => [0, 0, 2, 163, 0]
  }
  MOVE_SYMS = { :SPLASH => 100, :GROWL => 101, :FACADE => 102, :REFLECT => 103,
                :SUNNYDAY => 104, :LIGHTSCREEN => 105 }
  # id => [nombre, tipos, bst, final, legendario, habilidades, movimientos,
  #        megapiedras, formas, forma congelada]
  SPECIES = {
    1 => ["Fuegon", [1, 1], 534, true, false, [[93, 0], [97, 2]], [1, 2, 14, 10, 11, 20, 21, 104, 8], [60], nil, false],
    2 => ["Aguon", [2, 2], 530, true, false, [[94, 0], [96, 2]], [3, 4, 6, 21, 22, 8, 100], [61], nil, false],
    3 => ["Hojon", [3, 4], 525, true, false, [[95, 0], [98, 2]], [5, 6, 7, 20, 22, 21, 8], [], nil, false],
    4 => ["Rayon", [6, 6], 490, true, false, [[96, 0], [97, 1]], [12, 13, 9, 10, 21, 103, 105], [62], nil, false],
    5 => ["Punon", [5, 5], 505, true, false, [[92, 0], [97, 1]], [11, 10, 9, 2, 13, 20, 102], [], nil, false],
    6 => ["Vagon", [0, 0], 540, true, false, [[90, 0]], [10, 9, 11, 13, 8, 20], [], nil, false],
    7 => ["Lenton", [0, 0], 670, true, true, [[91, 0]], [10, 11, 2, 13, 20], [], nil, false],
    8 => ["Ignis", [1, 1], 680, true, true, [[93, 0]], [1, 14, 11, 12, 21], [], nil, false],
    9 => ["Abyss", [2, 2], 680, true, true, [[94, 0]], [3, 6, 12, 21], [], nil, false],
    10 => ["Cria", [1, 1], 300, false, false, [[93, 0]], [1, 2], [], nil, false],
    11 => ["Medio", [2, 2], 400, false, false, [[94, 0]], [3, 4], [], nil, false],
    12 => ["Formon", [3, 3], 500, true, false, [[95, 0]], [5, 6, 11, 20], [], [0, 1], false],
    13 => ["Helon", [4, 4], 560, true, false, [[98, 0]], [7, 22, 10, 11, 21], [], [0, 1], true],
    14 => ["Copion", [0, 0], 288, true, false, [[96, 0]], [20], [], nil, false],
    15 => ["Salton", [2, 2], 520, true, false, [[94, 0]], [3, 4, 9, 22, 21], [], nil, false],
    16 => ["Pinchon", [4, 5], 510, true, false, [[98, 0]], [7, 11, 13, 22, 20], [], nil, false],
    17 => ["Volton", [6, 0], 515, true, false, [[96, 0]], [12, 10, 21, 22], [], nil, false],
    18 => ["Marejon", [2, 6], 535, true, false, [[94, 0]], [3, 12, 21, 20], [63], nil, false]
  }
  # Forma 1 de Formon: Planta/Lucha.
  FORM_TYPES = { [12, 1] => [3, 5] }
  # Objetos que da el generador falso (como la lista de 158:380).
  GEN_ITEMS = [1, 2, 3, 4, 5, 8, 9, 7, 11, 12, 14, 15, 16, 19, 20]

  class Data
    MoveInfo = P2P::RandomTeam::GameData::MoveInfo
    attr_accessor :species_list

    def initialize(species = nil)
      @species_list = species || SPECIES.keys.sort
    end

    def item(sym); ITEMS[sym] || 0; end
    def move_id(sym); MOVE_SYMS[sym] || 0; end
    def ability(sym); ABILITIES[sym] || 0; end
    def type(sym); T[sym] || -1; end
    def species_id(sym); 0; end

    def move(id)
      d = MOVES[id.to_i] || [0, 0, 2, 0, 0]
      MoveInfo.new(id.to_i, d[0], d[1], d[2], d[3], d[4])
    end

    def row(species); SPECIES[species]; end
    def fully_evolved?(s); row(s)[3]; end
    def bst(s); row(s)[2]; end
    def legendary?(s); row(s)[4]; end
    def legal_moves(s); row(s)[6].dup; end
    def mega_stones(s); row(s)[7].dup; end
    def forms(s); row(s)[8] ? row(s)[8].dup : nil; end
    def frozen_form?(s); row(s)[9]; end
    def abilities(s); row(s)[5]; end

    def types(species, form)
      FORM_TYPES[[species, form.to_i]] || row(species)[1]
    end

    def new_move(id)
      FakeBattleMoveData.new(id.to_i, 10, 10, move(id).power, 100)
    end
  end

  # Pokemon del generador falso: un FakePkmn (sirve para la batalla falsa)
  # con lo que usa random_team.rb.
  class Pkmn < FakePkmn
    attr_accessor :ev, :calcs
    attr_reader :abilityflag

    def initialize(data, species, move_ids, item)
      @data = data
      moves = move_ids.map { |id| data.new_move(id) }
      super(data.row(species)[0], species, 60, 50 + species, moves, :item => item, :level => 100)
      @ev = [0, 0, 0, 0, 0, 0]
      @calcs = 0
    end

    def type1; @data.types(@species, @form)[0]; end
    def type2; @data.types(@species, @form)[1]; end
    def getAbilityList; @data.abilities(@species).map { |a| a.dup }; end

    def setAbility(index)
      @abilityflag = index
      entry = getAbilityList.find { |a| a[1] == index }
      @ability = entry ? entry[0] : 0
    end

    def setItem(id); @item = id; end
    def calcStats; @calcs += 1; end
  end

  # Como pbRandomPokemonFromRule: todo sale del rand global (para comprobar
  # que with_rng lo desvia al PRNG compartido).
  def self.generator(data)
    proc do
      species = data.species_list[rand(data.species_list.size)]
      pool = data.legal_moves(species)
      ids = []
      4.times { ids << pool[rand(pool.size)] }
      pkmn = Pkmn.new(data, species, ids.uniq, GEN_ITEMS[rand(GEN_ITEMS.size)])
      pkmn.ev = [rand(253), rand(253), 0, 0, 0, 510]
      pkmn
    end
  end

  OWNERS = [{ :name => "Rojo", :id => 11 }, { :name => "Azul", :id => 22 }]

  def self.pair(seed, opts = {})
    data = opts[:data] || Data.new
    P2P::RandomTeam.build_pair({ :seed => seed, :owners => OWNERS, :data => data,
                                 :generator => generator(data),
                                 :codec => FakePokemonCodec }.merge(opts))
  end
end
