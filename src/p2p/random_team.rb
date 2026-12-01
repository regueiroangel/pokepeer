# PokePeer Online - equipos aleatorios del combate (Ruby 1.8.7 compatible)
#
# Modo "Aleatorio" del combate link (docs/combate.md, «Modo aleatorio»): cada
# jugador lleva 6 Pokemon al azar, todos a nivel 50 y en su ultima evolucion
# (si la especie evoluciona); fuera de eso puede salir cualquier especie del
# juego, con objeto, naturaleza, EVs, habilidad y movimientos al azar.
#
# GENERADOR: el de la Fabrica de Batalla del propio juego (Essentials v16):
#   pbBattleFactoryRules(false, true)  157 - PBattle_OrgBattleRules.rb:1425
#     nivel abierto (100; ver game_generator), sin Unown, clausulas de
#     especie y de objeto. Despues se baja a nivel 50.
#   pbRandomPokemonFromRule(rule, nil)  158 - PBattle_OrgBattleGenerator.rb:318
#     especie (prefiere las de estadisticas altas), naturaleza, EVs, objeto y
#     4 movimientos de los que puede aprender (pbGetLegalMoves2 :72), con
#     PBPokemon#createPokemon (156 - PBattle_OrgBattle.rb:193, IVs 31).
#
# ENCIMA, lo propio (cada paso con datos del juego, ver GameData):
#   1. Movimientos con sentido (moveset_ok?): al menos 2 ataques, uno de su
#      tipo, nada inutil (Salpicadura, Grunido, Placaje...) ni dos ataques
#      del mismo tipo y categoria. Si el set del generador no vale se rehace
#      con su lista de movimientos legales (pbGetLegalMoves2).
#   2. Objeto coherente con el set (item_fits?): Eleccion solo con 4 ataques
#      (Cinta o Gafas segun la categoria), Toxisfera/Llamasfera solo con Agallas
#      y compania, Roca Calor con Dia Soleado... Si no encaja, uno de reserva.
#   3. Equilibrio: como mucho 1 legendario y 1 mega por equipo, y los dos
#      equipos se generan a la vez, hueco a hueco, con estadisticas base
#      parecidas (BST_MARGIN). Habilidad al azar entre las suyas (oculta
#      incluida) sin las que estorban (Ausente, Inicio Lento...).
#   4. Lo deciden los dos juegos a la vez: generate_pair usa un PRNG propio
#      (P2P::BattleRng) sembrado con la semilla del combate, y mientras genera
#      el `rand` del juego sale de ese PRNG (with_rng). Cada juego genera LOS
#      DOS equipos y se comparan los hashes (BATTLE_SEED): nadie elige ni
#      repite tirada. Lo que dependia del PC (hora, mapa, entrenador) se fija
#      en normalize.
#   7. Megas y formas: con una especie que tiene megapiedra
#      (RandomizedChallenge::POKEMON_MEGA_STONES, 248 - RandomMain.rb:222) se
#      le da la piedra 2 de cada 3 veces; las formas salen de
#      POKEMON_WITH_FORMS (:362) y EXTRA_FORMS.
#
# Reto aleatorio de Z (248 - RandomMain.rb): con su interruptor (409)
# encendido PokeBattle_Pokemon.new cambia la especie (:1010-1014); mientras se
# genera se apaga y luego se deja como estaba.
#
# OJO: dentro de Pokemon Z `Array#+` MODIFICA el array de la izquierda
# (comprobado en el juego). Aqui no se suma ningun array: dup/push/concat.
module P2P
  module RandomTeam
    SIZE = 6 unless const_defined?(:SIZE)
    LEVEL = 50 unless const_defined?(:LEVEL)
    # Pokemon pedidos al generador para UN hueco, y para todo (los dos equipos).
    PICK_LIMIT = 200 unless const_defined?(:PICK_LIMIT)
    MAX_ATTEMPTS = 1500 unless const_defined?(:MAX_ATTEMPTS)
    # Relajaciones por intentos en el mismo hueco.
    RELAX_BST_AFTER = 30 unless const_defined?(:RELAX_BST_AFTER)
    DROP_BST_AFTER = 70 unless const_defined?(:DROP_BST_AFTER)
    RELAX_ITEMS_AFTER = 80 unless const_defined?(:RELAX_ITEMS_AFTER)
    RELAX_MOVES_AFTER = 120 unless const_defined?(:RELAX_MOVES_AFTER)
    # Diferencia maxima de estadisticas base entre los dos Pokemon de un hueco.
    BST_MARGIN = 50 unless const_defined?(:BST_MARGIN)
    BST_MARGIN_WIDE = 100 unless const_defined?(:BST_MARGIN_WIDE)
    MAX_LEGENDARIES = 1 unless const_defined?(:MAX_LEGENDARIES)
    MAX_MEGAS = 1 unless const_defined?(:MAX_MEGAS)
    # Megapiedra: MEGA_CHANCE[0] de cada MEGA_CHANCE[1] veces.
    MEGA_CHANCE = [2, 3] unless const_defined?(:MEGA_CHANCE)
    # Legendario con genero (Latios, Landorus...): grupo huevo Desconocido y
    # al menos este total (las crias tambien son Desconocido, pero no son
    # ultimas evoluciones; Nidoqueen tiene 505).
    LEGEND_BST = 570 unless const_defined?(:LEGEND_BST)
    # Ataque "de relleno": menos potencia que esto, sin efecto y sin prioridad.
    WEAK_POWER = 50 unless const_defined?(:WEAK_POWER)
    REBUILD_TRIES = 12 unless const_defined?(:REBUILD_TRIES)
    # PokeBattle_Pokemon::EVSTATLIMIT (123 - PokeBattle_Pokemon.rb:59).
    EV_STAT_LIMIT = 252 unless const_defined?(:EV_STAT_LIMIT)

    # Inutiles en un combate individual a nivel 50 (los que no existan en el
    # juego se ignoran).
    JUNK_MOVES = [:SPLASH, :GROWL, :TAILWHIP, :LEER, :SANDATTACK, :SMOKESCREEN,
                  :KINESIS, :FLASH, :HARDEN, :WITHDRAW, :DEFENSECURL, :CELEBRATE,
                  :HOLDHANDS, :HAPPYHOUR, :CONFIDE, :PLAYNICE, :BABYDOLLEYES,
                  :FOCUSENERGY, :LOCKON, :MINDREADER, :ODORSLEUTH, :FORESIGHT,
                  :MIRACLEEYE, :SWEETSCENT, :STRINGSHOT, :TICKLE, :LUCKYCHANT,
                  :MUDSPORT, :WATERSPORT, :CAMOUFLAGE, :FLOWERSHIELD,
                  :AROMATICMIST, :MAGNETICFLUX, :GEARUP, :ROTOTILLER, :SPOTLIGHT,
                  :ELECTRIFY, :IONDELUGE, :TEETERDANCE, :FOLLOWME, :RAGEPOWDER,
                  :ALLYSWITCH, :HELPINGHAND, :AFTERYOU, :QUASH, :INSTRUCT,
                  :BESTOW, :DECORATE, :COACHING, :MIMIC, :LASERFOCUS, :STRUGGLE,
                  :SKETCH] unless const_defined?(:JUNK_MOVES)
    BAD_ABILITIES = [:TRUANT, :SLOWSTART, :DEFEATIST, :KLUTZ, :STALL,
                     :NORMALIZE] unless const_defined?(:BAD_ABILITIES)
    ORB_ABILITIES = {
      :FLAMEORB => [:GUTS, :QUICKFEET, :MARVELSCALE, :FLAREBOOST, :MAGICGUARD],
      :TOXICORB => [:GUTS, :QUICKFEET, :MARVELSCALE, :TOXICBOOST, :POISONHEAL, :MAGICGUARD]
    } unless const_defined?(:ORB_ABILITIES)
    ORB_MOVES = [:FACADE, :PSYCHOSHIFT, :FLING] unless const_defined?(:ORB_MOVES)
    # Objetos de reserva cuando el del generador no encaja o esta repetido.
    FALLBACK_ITEMS = [:LEFTOVERS, :LIFEORB, :SITRUSBERRY, :LUMBERRY, :FOCUSSASH,
                      :EXPERTBELT, :CHOICESCARF, :CHOICEBAND, :CHOICESPECS,
                      :ASSAULTVEST, :WEAKNESSPOLICY, :ROCKYHELMET, :SHELLBELL,
                      :SCOPELENS, :WIDELENS, :QUICKCLAW, :BRIGHTPOWDER,
                      :KINGSROCK] unless const_defined?(:FALLBACK_ITEMS)
    # Formas que el juego decide al crear el Pokemon por el mapa o por el
    # jugador (124 - Pokemon_MultipleForms.rb: Wormadam :325, Vivillon
    # :1711). Con la lista se eligen con el PRNG y salen igual en los dos.
    EXTRA_FORMS = { :WORMADAM => [0, 1, 2],
                    :VIVILLON => (0..17).to_a } unless const_defined?(:EXTRA_FORMS)
    # getForm por el mapa o la hora (Giratina :713, Shaymin :750, Hoopa
    # :1820): cada juego veria otra forma. Se fija con @forcedform.
    FROZEN_FORMS = [:GIRATINA, :SHAYMIN, :HOOPA] unless const_defined?(:FROZEN_FORMS)

    @rand_hooked = false
    @active_rng = nil

    class << self
      # proc { |linea| } para el log (opcional).
      attr_accessor :log
      # GameData (u otro con la misma interfaz) por defecto; solo pruebas.
      attr_accessor :default_data
      # PRNG que usa el rand del juego mientras se genera (with_rng).
      attr_reader :active_rng
    end

    # Datos del juego que necesita el generador. Los tests usan un doble.
    class GameData
      MoveInfo = Struct.new(:id, :power, :type, :category, :function, :priority)

      def initialize
        @ids = {}
        @moves = {}
        @final = {}
        @bst = {}
        @legend = {}
        @pools = {}
      end

      def const_id(mod_name, sym)
        key = "#{mod_name}:#{sym}"
        return @ids[key] if @ids.has_key?(key)
        mod = Object.const_defined?(mod_name) ? Object.const_get(mod_name) : nil
        value = 0
        if mod && mod.const_defined?(sym)
          value = mod.const_get(sym).to_i
        end
        @ids[key] = value
      end

      def item(sym); const_id(:PBItems, sym); end
      def move_id(sym); const_id(:PBMoves, sym); end
      def ability(sym); const_id(:PBAbilities, sym); end
      def type(sym); const_id(:PBTypes, sym); end
      def species_id(sym); const_id(:PBSpecies, sym); end

      # 065 - PBMove.rb:41 (PBMoveData): category 0 fisico, 1 especial, 2 estado.
      def move(id)
        id = id.to_i
        return @moves[id] if @moves.has_key?(id)
        data = PBMoveData.new(id)
        @moves[id] = MoveInfo.new(id, data.basedamage.to_i, data.type.to_i,
                                  data.category.to_i, data.function.to_i,
                                  data.priority.to_i)
      end

      def fully_evolved?(species)
        return @final[species] if @final.has_key?(species)
        @final[species] = pbGetEvolvedFormData(species).empty?
      end

      # 158 - PBattle_OrgBattleGenerator.rb:153 (con cache del juego).
      def bst(species)
        @bst[species] ||= baseStatTotal(species).to_i
      end

      # NonlegendaryRestriction del juego (158:218: grupo huevo Desconocido y
      # sin genero) y, para los legendarios con genero, Desconocido con
      # LEGEND_BST o mas.
      def legendary?(species)
        return @legend[species] if @legend.has_key?(species)
        probe = Struct.new(:species).new(species)
        legend = !NonlegendaryRestriction.new.isValid?(probe)
        unless legend
          dexdata = pbOpenDexData
          pbDexDataOffset(dexdata, species, 31)
          compat1 = dexdata.fgetb
          compat2 = dexdata.fgetb
          dexdata.close
          undiscovered = PBEggGroups::Undiscovered
          legend = (compat1 == undiscovered || compat2 == undiscovered) &&
                   bst(species) >= P2P::RandomTeam::LEGEND_BST
        end
        @legend[species] = legend
      end

      # Movimientos que puede aprender (158:72), sin repetir, en su orden.
      def legal_moves(species)
        @pools[species] ||= pbGetLegalMoves2(species, PBExperience::MAXLEVEL).uniq
      end

      def mega_stones(species)
        table = randomizer_const(:POKEMON_MEGA_STONES)
        stones = table ? table[species] : nil
        return [] unless stones
        stones.is_a?(Array) ? stones.dup : [stones]
      end

      def forms(species)
        table = randomizer_const(:POKEMON_WITH_FORMS)
        list = table ? table[species] : nil
        return list.dup if list
        P2P::RandomTeam::EXTRA_FORMS.each do |sym, extra|
          return extra.dup if species_id(sym) == species && species > 0
        end
        nil
      end

      def frozen_form?(species)
        P2P::RandomTeam::FROZEN_FORMS.any? { |sym| species_id(sym) == species && species > 0 }
      end

      def new_move(id)
        PBMove.new(id.to_i)
      end

      def randomizer_const(name)
        return nil unless defined?(::RandomizedChallenge)
        return nil unless ::RandomizedChallenge.const_defined?(name)
        ::RandomizedChallenge.const_get(name)
      end
    end

    # ¿Estan en este juego las funciones de la Fabrica de Batalla?
    def self.available?
      !!(defined?(pbRandomPokemonFromRule) && defined?(pbBattleFactoryRules) &&
         defined?(pbGetEvolvedFormData))
    end

    def self.data_for(opts)
      opts[:data] || @default_data || GameData.new
    end

    # --- API --------------------------------------------------------------------

    # Los DOS equipos de un combate aleatorio, iguales en los dos juegos con
    # la misma semilla. opts:
    #   :seed     entero (la de BattleLink#random_setup)
    #   :owners   [{:name, :id} del anfitrion, {:name, :id} del invitado]
    #   :tick     proc { |hechos, total| } antes de cada intento
    #   :size, :level, :generator, :data, :codec
    # Devuelve { :host, :guest (Pokemon), :host_blob, :guest_blob,
    #            :host_names, :guest_names }.
    def self.build_pair(opts = {})
      rng = P2P::BattleRng.new(opts[:seed].to_i == 0 ? 1 : opts[:seed].to_i)
      teams = without_randomizer { with_rng(rng) { generate_pair(opts.merge(:rng => rng)) } }
      codec = opts[:codec]
      { :host => teams[0], :guest => teams[1],
        :host_blob => P2P::BattleTeam.encode(teams[0], codec),
        :guest_blob => P2P::BattleTeam.encode(teams[1], codec),
        :host_names => teams[0].map { |p| name_of(p) },
        :guest_names => teams[1].map { |p| name_of(p) } }
    end

    # Un equipo suelto (sin rival que emparejar). Mismas opciones; sin :seed
    # usa el rand normal.
    def self.build(opts = {})
      rng = opts[:seed] ? P2P::BattleRng.new(opts[:seed].to_i) : nil
      team = without_randomizer { with_rng(rng) { generate(opts.merge(:rng => rng)) } }
      { :team => team, :blob => P2P::BattleTeam.encode(team, opts[:codec]),
        :names => team.map { |p| name_of(p) } }
    end

    def self.generate(opts = {})
      ctx = context(opts)
      ctx[:total] = ctx[:size] unless opts[:total]
      team = []
      team << pick(team, ctx, ctx[:owners][0], nil) while team.size < ctx[:size]
      note("equipo aleatorio generado en #{ctx[:attempts]} intentos: " +
           team.map { |p| describe(p) }.join(", "))
      team
    end

    # Los dos equipos, hueco a hueco: primero el del anfitrion y despues uno
    # para el invitado con estadisticas base parecidas.
    def self.generate_pair(opts = {})
      ctx = context(opts)
      host = []
      guest = []
      while host.size < ctx[:size]
        a = pick(host, ctx, ctx[:owners][0], nil)
        b = pick(guest, ctx, ctx[:owners][1], ctx[:data].bst(a.species))
        host << a
        guest << b
      end
      note("equipos aleatorios generados en #{ctx[:attempts]} intentos: anfitrion " +
           host.map { |p| describe(p) }.join(", ") + " | invitado " +
           guest.map { |p| describe(p) }.join(", "))
      [host, guest]
    end

    def self.context(opts)
      size = (opts[:size] || SIZE).to_i
      owners = opts[:owners] || [nil, nil]
      { :size => size, :level => (opts[:level] || LEVEL).to_i,
        :generator => opts[:generator] || game_generator,
        :data => data_for(opts), :rng => opts[:rng], :tick => opts[:tick],
        :owners => owners, :attempts => 0,
        :total => opts[:total] || size * 2, :done => 0 }
    end

    # Pide Pokemon al generador hasta que uno vale para este equipo.
    def self.pick(team, ctx, owner, near)
      tries = 0
      loop do
        tries += 1
        ctx[:attempts] += 1
        if tries > PICK_LIMIT || ctx[:attempts] > MAX_ATTEMPTS
          raise P2P::Error, "no se pudo generar el equipo aleatorio " +
                            "(#{team.size} de #{ctx[:size]} tras #{ctx[:attempts]} intentos)"
        end
        # El tick dibuja (Graphics.update) y cuantos fotogramas hay depende
        # de cada PC: lo que use rand ahi no debe tocar el PRNG compartido.
        outside_rng { ctx[:tick].call(ctx[:done], ctx[:total]) } if ctx[:tick]
        begin
          pkmn = candidate(team, ctx, owner, near, tries)
        rescue StandardError => error
          # Una especie que falla al crearse (p. ej. una forma que mira el
          # mapa sin mapa cargado) cuenta como intento descartado. Si solo
          # fallara en un juego, los hashes de los equipos no coincidirian.
          note("intento descartado: #{error.class}: #{error.message}")
          pkmn = nil
        end
        if pkmn
          ctx[:done] += 1
          return pkmn
        end
      end
    end

    def self.candidate(team, ctx, owner, near, tries)
      data = ctx[:data]
      rng = ctx[:rng]
      pkmn = ctx[:generator].call
      return nil unless pkmn && pkmn.respond_to?(:species)
      return nil unless data.fully_evolved?(pkmn.species)
      return nil if team.any? { |p| p.species == pkmn.species }
      if data.legendary?(pkmn.species)
        return nil if team.select { |p| data.legendary?(p.species) }.size >= MAX_LEGENDARIES
      end
      if near && tries <= DROP_BST_AFTER
        margin = tries > RELAX_BST_AFTER ? BST_MARGIN_WIDE : BST_MARGIN
        return nil if (data.bst(pkmn.species) - near).abs > margin
      end
      set_form(pkmn, data, rng)
      return nil unless fix_moves(pkmn, data, rng, tries > RELAX_MOVES_AFTER)
      choose_ability(pkmn, data, rng)
      fix_item(pkmn, team, data, rng) unless give_mega(pkmn, team, data, rng)
      finish(pkmn, ctx[:level])
      normalize(pkmn, owner, ctx[:level], data)
      return nil unless team_ok?(team, pkmn, tries > RELAX_ITEMS_AFTER)
      pkmn
    end

    # --- 1. Movimientos ---------------------------------------------------------

    def self.move_ids(pkmn)
      (pkmn.moves || []).map { |m| m ? m.id.to_i : 0 }.select { |id| id > 0 }
    end

    def self.types_of(pkmn)
      [pkmn.type1, pkmn.type2].uniq
    end

    def self.damaging?(info)
      info.category != 2 && info.power > 0
    end

    def self.junk?(id, data)
      return true if JUNK_MOVES.any? { |sym| data.move_id(sym) == id }
      info = data.move(id)
      # Relleno: ataque flojo sin efecto ni prioridad (Placaje, Aranazo...).
      damaging?(info) && info.power > 1 && info.power < WEAK_POWER &&
        info.function == 0 && info.priority <= 0
    end

    def self.redundant?(id, set, data)
      info = data.move(id)
      return false unless damaging?(info)
      set.any? do |other|
        o = data.move(other)
        damaging?(o) && o.type == info.type && o.category == info.category
      end
    end

    def self.moveset_ok?(ids, types, data, relaxed = false)
      ids = ids.select { |id| id.to_i > 0 }
      return false if ids.empty? || ids.uniq.size != ids.size
      return false if ids.any? { |id| junk?(id, data) }
      dmg = ids.select { |id| damaging?(data.move(id)) }
      return !dmg.empty? if relaxed
      return false if dmg.size < 2
      return false unless dmg.any? { |id| types.include?(data.move(id).type) }
      seen = {}
      dmg.each do |id|
        info = data.move(id)
        key = "#{info.type}:#{info.category}"
        return false if seen[key]
        seen[key] = true
      end
      true
    end

    # Set nuevo con su lista legal: un ataque de su tipo (fuerte si hay), 2-3
    # ataques sin repetir tipo y categoria y el resto lo que quede.
    def self.build_moveset(types, pool, data, rng)
      usable = pool.select { |id| id.to_i > 0 && !junk?(id, data) }
      dmg = usable.select { |id| damaging?(data.move(id)) }
      return nil if dmg.size < 2
      status = usable.reject { |id| damaging?(data.move(id)) }
      set = []
      stab = dmg.select { |id| types.include?(data.move(id).type) }
      strong = stab.select { |id| data.move(id).power >= 60 }
      first = sample(strong.empty? ? stab : strong, rng)
      set << first if first
      want = status.empty? ? 4 : 2 + rnd(rng, 2)
      while set.select { |id| damaging?(data.move(id)) }.size < want
        options = dmg.reject { |id| set.include?(id) || redundant?(id, set, data) }
        break if options.empty?
        set << sample(options, rng)
      end
      while set.size < 4
        options = usable.reject { |id| set.include?(id) || redundant?(id, set, data) }
        break if options.empty?
        set << sample(options, rng)
      end
      set
    end

    # true si el Pokemon se queda con un set valido (el suyo o uno nuevo).
    def self.fix_moves(pkmn, data, rng, relaxed = false)
      types = types_of(pkmn)
      return true if moveset_ok?(move_ids(pkmn), types, data, relaxed)
      pool = data.legal_moves(pkmn.species)
      # Especies sin ningun ataque (Ditto): se quedan con lo suyo.
      return true unless pool.any? { |id| id.to_i > 0 && damaging?(data.move(id)) }
      REBUILD_TRIES.times do
        set = build_moveset(types, pool, data, rng)
        next unless set && moveset_ok?(set, types, data, relaxed)
        set_moves(pkmn, set, data)
        return true
      end
      false
    end

    def self.set_moves(pkmn, ids, data)
      moves = pkmn.moves
      4.times { |i| moves[i] = data.new_move(ids[i] || 0) }
      pkmn
    end

    # --- 2. Objeto --------------------------------------------------------------

    def self.item_fits?(item, pkmn, data)
      ids = move_ids(pkmn)
      infos = ids.map { |id| data.move(id) }
      dmg = infos.select { |i| damaging?(i) }
      all = !ids.empty? && dmg.size == ids.size && ids.size >= 4
      phys = dmg.select { |i| i.category == 0 }.size
      spec = dmg.select { |i| i.category == 1 }.size
      has = proc { |sym| ids.include?(data.move_id(sym)) }
      return all && phys >= spec if item == data.item(:CHOICEBAND)
      return all && spec > phys if item == data.item(:CHOICESPECS)
      return all if item == data.item(:CHOICESCARF) || item == data.item(:ASSAULTVEST)
      return dmg.any? { |i| i.type == data.type(:NORMAL) } if item == data.item(:SILKSCARF)
      return dmg.map { |i| i.type }.uniq.size >= 2 if item == data.item(:EXPERTBELT)
      return dmg.size >= 2 if item == data.item(:LIFEORB)
      return has.call(:REFLECT) || has.call(:LIGHTSCREEN) if item == data.item(:LIGHTCLAY)
      return has.call(:SUNNYDAY) if item == data.item(:HEATROCK)
      return has.call(:RAINDANCE) if item == data.item(:DAMPROCK)
      return has.call(:SANDSTORM) if item == data.item(:SMOOTHROCK)
      return has.call(:HAIL) if item == data.item(:ICYROCK)
      return types_of(pkmn).include?(data.type(:POISON)) if item == data.item(:BLACKSLUDGE)
      ORB_ABILITIES.each do |orb, abilities|
        next unless item == data.item(orb)
        ability = pkmn.respond_to?(:ability) ? pkmn.ability.to_i : 0
        return true if abilities.any? { |sym| data.ability(sym) == ability && ability > 0 }
        return ORB_MOVES.any? { |sym| has.call(sym) }
      end
      true
    end

    def self.fix_item(pkmn, team, data, rng)
      item = pkmn.item.to_i
      used = proc { |id| team.any? { |p| p.item.to_i == id } }
      return if item > 0 && !used.call(item) && item_fits?(item, pkmn, data)
      # Cinta <-> Gafas Eleccion segun la categoria, si no esta repetida.
      band = data.item(:CHOICEBAND)
      specs = data.item(:CHOICESPECS)
      if item > 0 && (item == band || item == specs)
        other = item == band ? specs : band
        if other > 0 && !used.call(other) && item_fits?(other, pkmn, data)
          pkmn.setItem(other)
          return
        end
      end
      options = FALLBACK_ITEMS.map { |sym| data.item(sym) }.select do |id|
        id > 0 && !used.call(id) && item_fits?(id, pkmn, data)
      end
      pkmn.setItem(options.empty? ? 0 : sample(options, rng))
    end

    # --- 3. Equilibrio y habilidad ----------------------------------------------

    def self.choose_ability(pkmn, data, rng)
      return unless pkmn.respond_to?(:getAbilityList) && pkmn.respond_to?(:setAbility)
      list = pkmn.getAbilityList
      return if !list || list.empty?
      bad = BAD_ABILITIES.map { |sym| data.ability(sym) }.select { |id| id > 0 }
      good = list.reject { |entry| bad.include?(entry[0]) }
      good = list if good.empty?
      pkmn.setAbility(good[rnd(rng, good.size)][1])
    end

    def self.team_ok?(team, pkmn, relaxed = false)
      return false if team.any? { |p| p.species == pkmn.species }
      return true if relaxed
      item = item_of(pkmn)
      !(item > 0 && team.any? { |p| item_of(p) == item })
    end

    # --- 7. Megas y formas ------------------------------------------------------

    def self.mega?(pkmn, data)
      item = item_of(pkmn)
      item > 0 && data.mega_stones(pkmn.species).include?(item)
    end

    def self.give_mega(pkmn, team, data, rng)
      stones = data.mega_stones(pkmn.species)
      return false if stones.empty?
      return false if team.select { |p| mega?(p, data) }.size >= MAX_MEGAS
      return false unless rnd(rng, MEGA_CHANCE[1]) < MEGA_CHANCE[0]
      pkmn.setItem(sample(stones, rng))
      true
    end

    def self.set_form(pkmn, data, rng)
      forms = data.forms(pkmn.species)
      pkmn.form = sample(forms, rng) if forms && !forms.empty?
    end

    # --- Retoques finales -------------------------------------------------------

    # EVs dentro del limite del juego, nivel pedido, estadisticas y PS llenos.
    def self.finish(pkmn, level)
      ev = pkmn.respond_to?(:ev) ? pkmn.ev : nil
      if ev.is_a?(Array)
        limit = ev_stat_limit
        ev.each_index { |i| ev[i] = limit if ev[i].to_i > limit }
      end
      pkmn.level = level if pkmn.respond_to?(:level=) && pkmn.level != level
      pkmn.calcStats if pkmn.respond_to?(:calcStats)
      pkmn.heal if pkmn.respond_to?(:heal)
      pkmn
    end

    # Lo que PokeBattle_Pokemon.new toma del PC (123:898-950: hora, mapa) y
    # del entrenador, igual en los dos juegos: el dueno es el jugador de ese
    # lado (nombre e ID del saludo). Formas por mapa/hora, congeladas.
    def self.normalize(pkmn, owner, level, data)
      set = proc { |ivar, value| pkmn.instance_variable_set(ivar, value) }
      if owner
        set.call("@trainerID", owner[:id].to_i & 0xFFFFFFFF)
        set.call("@ot", owner[:name].to_s)
      end
      set.call("@timeReceived", nil)
      set.call("@obtainMap", 0)
      set.call("@obtainText", nil)
      set.call("@obtainLevel", level)
      set.call("@obtainMode", 0)
      set.call("@hatchedMap", 0)
      set.call("@formTime", nil)
      if data.frozen_form?(pkmn.species)
        form = pkmn.instance_variable_get("@forcedform") || pkmn.instance_variable_get("@form") || 0
        set.call("@form", form)
        set.call("@forcedform", form)
      end
      pkmn
    end

    # --- PRNG del juego mientras se genera ----------------------------------

    # Mientras dura el bloque, el rand del juego (Object#rand, que 207 - Menu
    # Mejorado.rb:1104 redefine) sale de `rng`. Lo usan el generador, la
    # creacion del Pokemon (personalID, IVs) y las formas al crear.
    def self.with_rng(rng)
      return yield unless rng
      install_rand_hook
      previous = @active_rng
      @active_rng = rng
      begin
        yield
      ensure
        @active_rng = previous
      end
    end

    def self.outside_rng
      previous = @active_rng
      @active_rng = nil
      begin
        yield
      ensure
        @active_rng = previous
      end
    end

    def self.install_rand_hook
      return if @rand_hooked
      Object.class_eval do
        alias_method :p2p_random_team_rand, :rand
        def rand(*args)
          rng = P2P::RandomTeam.active_rng
          return rng.rand(*args) if rng
          p2p_random_team_rand(*args)
        end
        private :rand
        private :p2p_random_team_rand
      end
      @rand_hooked = true
    end

    def self.rnd(rng, limit)
      return 0 if limit <= 0
      rng ? rng.rand(limit) : Kernel.rand(limit)
    end

    def self.sample(list, rng)
      return nil if list.nil? || list.empty?
      list[rnd(rng, list.size)]
    end

    # --- Juego ------------------------------------------------------------------

    # El generador del juego con las reglas de la Fabrica de nivel abierto
    # (100). Con las de nivel 50 descarta las especies que no se pueden tener
    # a ese nivel (`level < minimumLevel`, 158:335): Dragonite, Tyranitar o
    # Hydreigon (55), Dragapult (60)... Sin entrenador: el dueno lo pone
    # normalize, igual en los dos juegos.
    def self.game_generator
      raise P2P::Error, "este juego no tiene el generador de la Fabrica de Batalla" unless available?
      rule = pbBattleFactoryRules(false, true)
      proc { pbRandomPokemonFromRule(rule, nil) }
    end

    # Interruptor del reto aleatorio de Z (248 - RandomMain.rb:6), o nil.
    def self.randomizer_switch
      return nil unless defined?(::RandomizedChallenge)
      return nil unless ::RandomizedChallenge.const_defined?(:SWITCH)
      ::RandomizedChallenge::SWITCH
    rescue Exception
      nil
    end

    def self.without_randomizer
      switches = defined?($game_switches) ? $game_switches : nil
      id = randomizer_switch
      was_on = false
      if switches && id
        was_on = switches[id] ? true : false
        switches[id] = false if was_on
      end
      yield
    ensure
      switches[id] = true if switches && id && was_on
    end

    def self.ev_stat_limit
      if defined?(::PokeBattle_Pokemon) && ::PokeBattle_Pokemon.const_defined?(:EVSTATLIMIT)
        return ::PokeBattle_Pokemon::EVSTATLIMIT
      end
      EV_STAT_LIMIT
    rescue Exception
      EV_STAT_LIMIT
    end

    def self.item_of(pkmn)
      pkmn.respond_to?(:item) ? pkmn.item.to_i : 0
    end

    def self.name_of(pkmn)
      if defined?(::PBSpecies) && ::PBSpecies.respond_to?(:getName)
        name = ::PBSpecies.getName(pkmn.species) rescue nil
        return name.to_s if name && !name.to_s.empty?
      end
      pkmn.respond_to?(:name) ? pkmn.name.to_s : "##{pkmn.species}"
    end

    def self.describe(pkmn)
      "#{name_of(pkmn)} (especie #{pkmn.species}, objeto #{item_of(pkmn)})"
    end

    def self.note(message)
      return unless @log
      @log.call("P2P Combate " + message.to_s)
    rescue Exception
    end
  end
end
