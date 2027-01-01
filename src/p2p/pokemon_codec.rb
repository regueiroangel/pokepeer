# PokePeer Online - Pokemon por la red (Ruby 1.8.7 compatible)
# Codec binario de un Pokemon del juego (PokeBattle_Pokemon) con LISTA BLANCA
# de campos. Base comun del intercambio y del combate.
#
#   blob = P2P::PokemonCodec.encode(pkmn)   # String binario
#   pkmn = P2P::PokemonCodec.decode(blob)   # PokeBattle_Pokemon nuevo
#   blob = P2P::PokemonCodec.check(pkmn)    # encode + decode + comparar
#
# Nunca se usa Marshal: cargar con Marshal datos de la red puede crear objetos
# de cualquier clase del juego. Aqui cada campo tiene un id fijo, un tipo y
# un rango; lo que no esta en la lista se rechaza con P2P::Error.
#
# Campos sacados de los scripts de Pokemon Z v2.18 (D:\Dev\PokePeer\analysis):
#   123 - PokeBattle_Pokemon.rb:6-56 (attr) y :888-976 (initialize)
#   124 - Pokemon_MultipleForms.rb:2-24 (@form, @forcedform, @formTime;
#         las megas de Z tambien son @form: 125 - Pokemon_MegaEvolution.rb)
#   126 - Pokemon_ShadowPokemon.rb:351-357 (Pokemon oscuros)
#   203 - RepExp.rb:18 (@expshare)
#   248 - RandomMain.rb:965 (@id del reto aleatorio)
#   065 - PBMove.rb:65-89 (@id, @pp, @ppup)
#   120 - PItem_Mail.rb:2-13 (PokemonMail)
# No viajan (se recalculan con calcStats al decodificar, 123:851-881):
#   @totalhp @attack @defense @speed @spatk @spdef
# No viaja: @chatter (128 - Pokemon_Chatter.rb:2), la grabacion de voz de
# Chatot (un WaveData de audio); se pierde y queda en el log.
module P2P
  module PokemonCodec
    MAGIC = "PZK"
    VERSION = 1
    # Un Pokemon normal ocupa unos 500 B; con carta y fusion, menos de 2 KB.
    MAX_BLOB = 8 * 1024
    MAX_U32 = 0xFFFFFFFF
    # Fechas (segundos desde 1970) hasta 2106. Sin potencias: en el Ruby del
    # juego (mkxp-z, 32 bits) "2 ** 40" dio 0 y el codec rechazaba la
    # @timeReceived de TODOS los Pokemon reales (visto en una prueba con
    # el juego de verdad). Literales, como MAX_U32.
    MAX_TIME = 0xFFFFFFFF

    # Etiquetas de valor dentro del blob.
    T_NIL     = 0
    T_TRUE    = 1
    T_FALSE   = 2
    T_INT     = 3
    T_STR     = 4
    T_ARRAY   = 5
    T_MOVE    = 6
    T_MAIL    = 7
    T_POKEMON = 8

    # [id en el blob, variable de instancia, tipo, opciones]
    #   :int   :min, :max          :str  :max (bytes)
    #   :bool                      :ints :min, :max, :count o :max_count
    #   :moves (0-4 PBMove)        :mail (PokemonMail)   :pokemon (fusion)
    #   :nil => true: puede ser nil. :req => true: obligatorio.
    # Los ids no se reutilizan nunca: un campo nuevo toma el siguiente.
    FIELDS = [
      [1,  "@species",       :int,  { :min => 1, :max => 65535, :req => true }],
      [2,  "@form",          :int,  { :min => 0, :max => 255, :nil => true }],
      [3,  "@forcedform",    :int,  { :min => 0, :max => 255, :nil => true }],
      [4,  "@formTime",      :int,  { :min => 0, :max => MAX_TIME, :nil => true }],
      [5,  "@personalID",    :int,  { :min => 0, :max => MAX_U32, :req => true }],
      [6,  "@trainerID",     :int,  { :min => 0, :max => MAX_U32, :req => true }],
      [7,  "@exp",           :int,  { :min => 0, :max => 2_000_000, :req => true }],
      [8,  "@iv",            :ints, { :min => 0, :max => 31, :count => 6, :req => true }],
      [9,  "@ev",            :ints, { :min => 0, :max => 255, :count => 6, :req => true }],
      [10, "@hp",            :int,  { :min => 0, :max => 9999, :req => true }],
      [11, "@status",        :int,  { :min => 0, :max => 5, :nil => true }],
      [12, "@statusCount",   :int,  { :min => 0, :max => 255, :nil => true }],
      [13, "@pokerus",       :int,  { :min => 0, :max => 255, :nil => true }],
      [14, "@item",          :int,  { :min => 0, :max => 65535, :nil => true }],
      [15, "@itemRecycle",   :int,  { :min => 0, :max => 65535, :nil => true }],
      [16, "@itemInitial",   :int,  { :min => 0, :max => 65535, :nil => true }],
      [17, "@belch",         :bool, { :nil => true }],
      [18, "@mail",          :mail, { :nil => true }],
      [19, "@fused",         :pokemon, { :nil => true }],
      [20, "@name",          :str,  { :max => 64, :req => true }],
      [21, "@happiness",     :int,  { :min => 0, :max => 255, :nil => true }],
      [22, "@eggsteps",      :int,  { :min => 0, :max => 1_000_000, :nil => true }],
      [23, "@moves",         :moves, { :req => true }],
      [24, "@firstmoves",    :ints, { :min => 0, :max => 65535, :max_count => 16, :nil => true }],
      [25, "@ballused",      :int,  { :min => 0, :max => 255, :nil => true }],
      [26, "@markings",      :int,  { :min => 0, :max => 255, :nil => true }],
      [27, "@obtainMode",    :int,  { :min => 0, :max => 9, :nil => true }],
      [28, "@obtainMap",     :int,  { :min => 0, :max => 99999, :nil => true }],
      [29, "@obtainText",    :str,  { :max => 128, :nil => true }],
      [30, "@obtainLevel",   :int,  { :min => 0, :max => 255, :nil => true }],
      [31, "@hatchedMap",    :int,  { :min => 0, :max => 99999, :nil => true }],
      [32, "@language",      :int,  { :min => 0, :max => 255, :nil => true }],
      [33, "@ot",            :str,  { :max => 64, :nil => true }],
      [34, "@otgender",      :int,  { :min => 0, :max => 3, :nil => true }],
      [35, "@abilityflag",   :int,  { :min => 0, :max => 5, :nil => true }],
      [36, "@genderflag",    :int,  { :min => 0, :max => 1, :nil => true }],
      [37, "@natureflag",    :int,  { :min => 0, :max => 24, :nil => true }],
      [38, "@shinyflag",     :bool, { :nil => true }],
      [39, "@ribbons",       :ints, { :min => 0, :max => 255, :max_count => 128, :nil => true }],
      [40, "@expshare",      :bool, { :nil => true }],
      [41, "@cool",          :int,  { :min => 0, :max => 255, :nil => true }],
      [42, "@beauty",        :int,  { :min => 0, :max => 255, :nil => true }],
      [43, "@cute",          :int,  { :min => 0, :max => 255, :nil => true }],
      [44, "@smart",         :int,  { :min => 0, :max => 255, :nil => true }],
      [45, "@tough",         :int,  { :min => 0, :max => 255, :nil => true }],
      [46, "@sheen",         :int,  { :min => 0, :max => 255, :nil => true }],
      [47, "@timeReceived",  :int,  { :min => 0, :max => MAX_TIME, :nil => true }],
      [48, "@timeEggHatched", :int, { :min => 0, :max => MAX_TIME, :nil => true }],
      [49, "@heartgauge",    :int,  { :min => 0, :max => 1_000_000, :nil => true }],
      [50, "@shadow",        :bool, { :nil => true }],
      [51, "@hypermode",     :bool, { :nil => true }],
      [52, "@savedev",       :ints, { :min => 0, :max => 65535, :count => 6, :nil => true }],
      [53, "@savedexp",      :int,  { :min => 0, :max => 2_000_000, :nil => true }],
      [54, "@shadowmoves",   :ints, { :min => 0, :max => 65535, :max_count => 8, :nil => true }],
      [55, "@shadowmovenum", :int,  { :min => 0, :max => 8, :nil => true }],
      # Reto aleatorio de Z: attr_accessor :id (248 - RandomMain.rb:965), clave
      # de $PokemonGlobal.random_abs_pokes (:1160). Nadie lo asigna en los
      # scripts, pero si una partida lo tiene no debe bloquear el envio.
      [56, "@id",            :int,  { :min => 0, :max => MAX_U32, :nil => true }]
    ] unless const_defined?(:FIELDS)

    # Se recalculan al decodificar (calcStats).
    DERIVED = ["@totalhp", "@attack", "@defense", "@speed", "@spatk", "@spdef"]
    # Se omiten a sabiendas (ver cabecera).
    DROPPED = ["@chatter", "@evolving", "@corrosiveGasAffected", "@PicadaAbrasadora", "@PicadaAbrasadaora"]

    BY_ID = {}
    BY_IVAR = {}
    FIELDS.each do |field|
      BY_ID[field[0]] = field
      BY_IVAR[field[1]] = field
    end

    EV_TOTAL_MAX = 510
    MOVE_PPUP_MAX = 3

    class << self
      # proc { |linea| } para avisos (campos omitidos). Opcional.
      attr_accessor :log
    end

    # --- API publica ----------------------------------------------------------

    # Pokemon del juego -> String binario. Lanza P2P::Error si tiene un
    # campo fuera de la lista blanca o con un tipo/rango no valido: mejor
    # no mandar nada que mandar un Pokemon a medias.
    def self.encode(pkmn, depth = 0)
      raise Error, "no es un Pokemon (#{pkmn.class})" if pkmn.nil? || !pkmn.respond_to?(:species)
      raise Error, "fusion anidada demasiado profunda" if depth > 1
      ivars = pkmn.instance_variables.map { |name| name.to_s }
      ivars.each do |name|
        next if BY_IVAR[name] || DERIVED.include?(name)
        if DROPPED.include?(name)
          note("campo #{name} no se transfiere (#{species_label(pkmn)})") unless pkmn.instance_variable_get(name).nil?
          next
        end
        raise Error, "campo #{name} no soportado (#{species_label(pkmn)})"
      end
      w = Writer.new
      w.raw(MAGIC)
      w.u8(VERSION)
      present = FIELDS.select { |field| ivars.include?(field[1]) }
      FIELDS.each do |field|
        if field[3][:req] && !present.include?(field)
          raise Error, "falta el campo obligatorio #{field[1]}"
        end
      end
      w.u8(present.size)
      present.each do |id, ivar, kind, opts|
        value = pkmn.instance_variable_get(ivar)
        w.u8(id)
        begin
          write_field(w, kind, opts, value, depth)
        rescue Error => error
          raise Error, "#{ivar}: #{error.message}"
        end
      end
      blob = w.data
      raise Error, "Pokemon codificado de #{blob.size} B (maximo #{MAX_BLOB})" if blob.size > MAX_BLOB
      blob
    end

    # String binario -> PokeBattle_Pokemon nuevo, validado contra los datos
    # de ESTE juego (especie, movimientos y objetos existen, nivel 1-100,
    # PS, EVs...). Cualquier fallo lanza P2P::Error con el motivo.
    def self.decode(blob, depth = 0)
      blob = Protocol.binary(blob)
      raise Error, "Pokemon codificado de #{blob.size} B (maximo #{MAX_BLOB})" if blob.size > MAX_BLOB
      raise Error, "fusion anidada demasiado profunda" if depth > 1
      r = Reader.new(blob)
      raise Error, "no es un Pokemon codificado por PokePeer" if r.raw(3) != MAGIC
      version = r.u8
      raise Error, "Pokemon codificado con la version #{version} (esta es #{VERSION})" if version != VERSION
      count = r.u8
      raise Error, "demasiados campos (#{count})" if count > FIELDS.size
      values = {}
      count.times do
        id = r.u8
        field = BY_ID[id]
        raise Error, "campo #{id} fuera de la lista blanca" unless field
        raise Error, "campo #{field[1]} repetido" if values.has_key?(field[1])
        begin
          values[field[1]] = read_field(r, field[2], field[3], depth)
        rescue Error => error
          raise Error, "#{field[1]}: #{error.message}"
        end
      end
      raise Error, "datos sobrantes tras el Pokemon (#{r.left} B)" unless r.eof?
      FIELDS.each do |field|
        raise Error, "falta el campo obligatorio #{field[1]}" if field[3][:req] && !values.has_key?(field[1])
      end
      build(values)
    end

    # Codifica, decodifica y compara campo a campo: si algo se perderia por
    # el camino lanza P2P::Error en vez de mandarlo. Devuelve el blob.
    def self.check(pkmn)
      blob = encode(pkmn)
      copy = decode(blob)
      mine = snapshot(pkmn)
      theirs = snapshot(copy)
      mine.keys.sort.each do |ivar|
        next if mine[ivar] == theirs[ivar]
        raise Error, "el campo #{ivar} no llega igual (#{mine[ivar].inspect} -> #{theirs[ivar].inspect})"
      end
      extra = theirs.keys - mine.keys
      raise Error, "aparecen campos que no estaban: #{extra.sort.join(', ')}" unless extra.empty?
      again = encode(copy)
      raise Error, "codificar la copia no da el mismo resultado" if again != blob
      blob
    end

    # Valores comparables de los campos de la lista blanca (PBMove, carta y
    # fusion convertidos en arrays). Sirve para check y para los tests.
    def self.snapshot(pkmn)
      out = {}
      names = pkmn.instance_variables.map { |n| n.to_s }
      FIELDS.each do |id, ivar, kind, opts|
        next unless names.include?(ivar)
        out[ivar] = plain(pkmn.instance_variable_get(ivar))
      end
      out
    end

    # Identidad estable de un Pokemon concreto: no cambia al evolucionar,
    # al cambiar de mote ni de dueno. La usa el intercambio para encontrarlo
    # en el equipo o en el PC.
    def self.identity(pkmn)
      ot = pkmn.instance_variable_get("@ot").to_s
      "#{pkmn.instance_variable_get('@personalID').to_i.to_s(16)}-" +
        "#{pkmn.instance_variable_get('@trainerID').to_i.to_s(16)}-" +
        "#{hex(ot)}"
    end

    # Especie para el log: "Pikachu (#25)".
    def self.species_label(pkmn)
      species = pkmn.instance_variable_get("@species")
      name = species_name(species)
      name ? "#{name} (##{species})" : "##{species}"
    rescue Exception
      "?"
    end

    def self.species_name(species)
      return nil unless defined?(::PBSpecies) && ::PBSpecies.respond_to?(:getName)
      ::PBSpecies.getName(species.to_i).to_s
    rescue Exception
      nil
    end

    # --- codificar ------------------------------------------------------------

    def self.write_field(w, kind, opts, value, depth)
      if value.nil?
        raise Error, "no puede estar vacio" unless opts[:nil]
        w.u8(T_NIL)
        return
      end
      case kind
      when :int
        check_int(value, opts)
        w.int(value)
      when :str
        check_str(value, opts)
        w.str(value)
      when :bool
        raise Error, "se esperaba true/false (#{value.class})" unless value == true || value == false
        w.u8(value ? T_TRUE : T_FALSE)
      when :ints
        check_ints(value, opts)
        w.u8(T_ARRAY)
        w.u16(value.size)
        value.each { |item| w.int(item) }
      when :moves
        raise Error, "se esperaba una lista de movimientos (#{value.class})" unless value.is_a?(Array)
        raise Error, "#{value.size} movimientos (maximo 4)" if value.size > 4
        w.u8(T_ARRAY)
        w.u16(value.size)
        value.each do |move|
          raise Error, "movimiento vacio" if move.nil?
          w.u8(T_MOVE)
          id = move.instance_variable_get("@id")
          pp = move.instance_variable_get("@pp")
          ppup = move.instance_variable_get("@ppup")
          check_int(id, :min => 0, :max => 65535)
          check_int(pp, :min => 0, :max => 255)
          check_int(ppup, :min => 0, :max => MOVE_PPUP_MAX)
          w.int(id)
          w.int(pp)
          w.int(ppup)
        end
      when :mail
        w.u8(T_MAIL)
        item = value.instance_variable_get("@item")
        check_int(item, :min => 0, :max => 65535)
        w.int(item)
        message = value.instance_variable_get("@message").to_s
        check_str(message, :max => 1024)
        w.str(message)
        sender = value.instance_variable_get("@sender").to_s
        check_str(sender, :max => 64)
        w.str(sender)
        ["@poke1", "@poke2", "@poke3"].each do |ivar|
          write_small_array(w, value.instance_variable_get(ivar))
        end
      when :pokemon
        raise Error, "fusion dentro de una fusion" if depth >= 1
        nested = encode(value, depth + 1)
        w.u8(T_POKEMON)
        w.u16(nested.size)
        w.raw(nested)
      else
        raise Error, "tipo de campo desconocido #{kind}"
      end
    end

    # Datos de un Pokemon dentro de una carta: [especie, genero, shiny,
    # forma, oscuro, huevo] (120 - PItem_Mail.rb:10). Solo escalares.
    def self.write_small_array(w, list)
      if list.nil?
        w.u8(T_NIL)
        return
      end
      raise Error, "se esperaba una lista (#{list.class})" unless list.is_a?(Array)
      raise Error, "lista demasiado larga (#{list.size})" if list.size > 8
      w.u8(T_ARRAY)
      w.u16(list.size)
      list.each do |item|
        if item.nil? then w.u8(T_NIL)
        elsif item == true then w.u8(T_TRUE)
        elsif item == false then w.u8(T_FALSE)
        elsif item.is_a?(Integer)
          check_int(item, :min => -65535, :max => 65535)
          w.int(item)
        else
          raise Error, "valor no soportado en la carta (#{item.class})"
        end
      end
    end

    # --- decodificar ----------------------------------------------------------

    def self.read_field(r, kind, opts, depth)
      tag = r.u8
      if tag == T_NIL
        raise Error, "no puede estar vacio" unless opts[:nil]
        return nil
      end
      case kind
      when :int
        value = r.int_after(tag)
        check_int(value, opts)
        value
      when :str
        value = text(r.str_after(tag))
        check_str(value, opts)
        value
      when :bool
        return true if tag == T_TRUE
        return false if tag == T_FALSE
        raise Error, "se esperaba true/false"
      when :ints
        raise Error, "se esperaba una lista" unless tag == T_ARRAY
        count = r.u16
        raise Error, "lista demasiado larga (#{count})" if count > 1024
        list = []
        count.times { list << r.int }
        check_ints(list, opts)
        list
      when :moves
        raise Error, "se esperaba una lista de movimientos" unless tag == T_ARRAY
        count = r.u16
        raise Error, "#{count} movimientos (maximo 4)" if count > 4
        list = []
        count.times do
          raise Error, "se esperaba un movimiento" unless r.u8 == T_MOVE
          id = r.int
          pp = r.int
          ppup = r.int
          check_int(id, :min => 0, :max => 65535)
          check_int(pp, :min => 0, :max => 255)
          check_int(ppup, :min => 0, :max => MOVE_PPUP_MAX)
          list << [id, pp, ppup]
        end
        list
      when :mail
        raise Error, "se esperaba una carta" unless tag == T_MAIL
        item = r.int
        check_int(item, :min => 0, :max => 65535)
        message = text(r.str)
        check_str(message, :max => 1024)
        sender = text(r.str)
        check_str(sender, :max => 64)
        pokes = []
        3.times { pokes << read_small_array(r) }
        [item, message, sender] + pokes
      when :pokemon
        raise Error, "se esperaba un Pokemon" unless tag == T_POKEMON
        raise Error, "fusion dentro de una fusion" if depth >= 1
        size = r.u16
        decode(r.raw(size), depth + 1)
      else
        raise Error, "tipo de campo desconocido #{kind}"
      end
    end

    def self.read_small_array(r)
      tag = r.u8
      return nil if tag == T_NIL
      raise Error, "se esperaba una lista" unless tag == T_ARRAY
      count = r.u16
      raise Error, "lista demasiado larga (#{count})" if count > 8
      list = []
      count.times do
        item_tag = r.u8
        case item_tag
        when T_NIL then list << nil
        when T_TRUE then list << true
        when T_FALSE then list << false
        when T_INT
          value = r.int_after(item_tag)
          check_int(value, :min => -65535, :max => 65535)
          list << value
        else
          raise Error, "valor no soportado en la carta"
        end
      end
      list
    end

    # Crea el Pokemon sin pasar por initialize (que tira dados y lee la
    # Pokedex): allocate + variables de la lista blanca + calcStats.
    def self.build(values)
      klass = game_class("PokeBattle_Pokemon")
      pkmn = klass.allocate
      values.each do |ivar, value|
        field = BY_IVAR[ivar]
        case field[2]
        when :moves then value = value.map { |id, pp, ppup| build_move(id, pp, ppup) }
        when :mail then value = value.nil? ? nil : build_mail(value)
        end
        pkmn.instance_variable_set(ivar, value)
      end
      validate(pkmn, values)
      pkmn
    end

    def self.build_move(id, pp, ppup)
      move = game_class("PBMove").allocate
      move.instance_variable_set("@id", id)
      move.instance_variable_set("@pp", pp)
      move.instance_variable_set("@ppup", ppup)
      move
    end

    def self.build_mail(list)
      item, message, sender, poke1, poke2, poke3 = list
      mail = game_class("PokemonMail").allocate
      mail.instance_variable_set("@item", item)
      mail.instance_variable_set("@message", message)
      mail.instance_variable_set("@sender", sender)
      mail.instance_variable_set("@poke1", poke1)
      mail.instance_variable_set("@poke2", poke2)
      mail.instance_variable_set("@poke3", poke3)
      mail
    end

    # Comprobaciones contra los datos del juego. Las dos partidas tienen la
    # misma version y el mismo hash de datos (handshake), pero el otro
    # podria ser un cliente modificado: no se fia de nada.
    def self.validate(pkmn, values)
      species = values["@species"]
      raise Error, "la especie #{species} no existe en este juego" unless GameData.species?(species)
      ev = values["@ev"]
      total = ev.inject(0) { |sum, x| sum + x }
      raise Error, "EVs: #{total} en total (maximo #{EV_TOTAL_MAX})" if total > EV_TOTAL_MAX
      ["@item", "@itemRecycle", "@itemInitial"].each do |ivar|
        item = values[ivar]
        next if item.nil? || item == 0
        raise Error, "el objeto #{item} no existe en este juego" unless GameData.item?(item)
      end
      if values["@mail"]
        item = values["@mail"][0]
        raise Error, "la carta #{item} no existe en este juego" unless item == 0 || GameData.item?(item)
      end
      (values["@moves"] || []).each do |id, pp, ppup|
        next if id == 0
        raise Error, "el movimiento #{id} no existe en este juego" unless GameData.move?(id)
      end
      (values["@firstmoves"] || []).each do |id|
        next if id == 0
        raise Error, "el movimiento #{id} no existe en este juego" unless GameData.move?(id)
      end
      (values["@shadowmoves"] || []).each do |id|
        next if id == 0
        raise Error, "el movimiento #{id} no existe en este juego" unless GameData.move?(id)
      end
      # PP de cada movimiento: no mas que su maximo con los Mas PP.
      (pkmn.instance_variable_get("@moves") || []).each do |move|
        next if move.instance_variable_get("@id") == 0
        max = GameData.total_pp(move)
        next if max.nil?
        pp = move.instance_variable_get("@pp")
        raise Error, "PP #{pp} por encima del maximo #{max}" if pp > max
      end
      ["@name", "@ot", "@obtainText"].each do |ivar|
        text = values[ivar]
        next if text.nil?
        raise Error, "#{ivar} con caracteres de control" if text =~ /[\x00-\x1f\x7f]/
      end
      # Nivel 1-100 por la experiencia y la tabla de crecimiento.
      level = GameData.level(pkmn)
      max_level = GameData.max_level
      if level.nil? || level < 1 || level > max_level
        raise Error, "nivel #{level.inspect} fuera de 1-#{max_level}"
      end
      max_exp = GameData.max_exp(pkmn)
      if max_exp && values["@exp"] > max_exp
        raise Error, "experiencia #{values['@exp']} por encima del maximo #{max_exp}"
      end
      # Estadisticas: con PS totales iguales a los actuales calcStats deja
      # los PS llenos (diff 0, 123:871-875); despues se ponen los de verdad.
      hp = values["@hp"]
      pkmn.instance_variable_set("@totalhp", hp)
      pkmn.calcStats if pkmn.respond_to?(:calcStats)
      total_hp = pkmn.instance_variable_get("@totalhp").to_i
      raise Error, "PS #{hp} por encima del maximo #{total_hp}" if hp > total_hp
      pkmn.instance_variable_set("@hp", hp)
      true
    end

    # --- comprobaciones de tipo y rango -----------------------------------------

    def self.check_int(value, opts)
      raise Error, "se esperaba un entero (#{value.class})" unless value.is_a?(Integer)
      if (opts[:min] && value < opts[:min]) || (opts[:max] && value > opts[:max])
        raise Error, "#{value} fuera de #{opts[:min]}-#{opts[:max]}"
      end
    end

    def self.check_str(value, opts)
      raise Error, "se esperaba un texto (#{value.class})" unless value.is_a?(String)
      size = Protocol.bytesize(value)
      raise Error, "texto de #{size} B (maximo #{opts[:max]})" if opts[:max] && size > opts[:max]
    end

    def self.check_ints(list, opts)
      raise Error, "se esperaba una lista (#{list.class})" unless list.is_a?(Array)
      if opts[:count] && list.size != opts[:count]
        raise Error, "#{list.size} valores (se esperaban #{opts[:count]})"
      end
      if opts[:max_count] && list.size > opts[:max_count]
        raise Error, "#{list.size} valores (maximo #{opts[:max_count]})"
      end
      list.each { |item| check_int(item, opts) }
    end

    # Convierte a arrays/escalares para comparar.
    def self.plain(value)
      if value.is_a?(Array)
        value.map { |item| plain(item) }
      elsif value.nil? || value == true || value == false ||
            value.is_a?(Integer) || value.is_a?(String)
        value
      elsif value.instance_variables.map { |n| n.to_s }.include?("@ppup")
        [:move, value.instance_variable_get("@id"), value.instance_variable_get("@pp"),
         value.instance_variable_get("@ppup")]
      elsif value.respond_to?(:species)
        [:pokemon, snapshot(value)]
      else
        [:mail] + ["@item", "@message", "@sender", "@poke1", "@poke2", "@poke3"].map do |ivar|
          plain(value.instance_variable_get(ivar))
        end
      end
    end

    def self.game_class(name)
      unless Object.const_defined?(name)
        raise Error, "el juego no tiene la clase #{name}"
      end
      Object.const_get(name)
    end

    # Los textos del juego son UTF-8 (Ruby 3 de mkxp-z): un String binario
    # con tildes daria Encoding::CompatibilityError al juntarlo con los del
    # juego ("Cuida bien de " + mote). En Ruby 1.8.7 no hay encodings.
    def self.text(bytes)
      value = bytes.to_s.dup
      if value.respond_to?(:force_encoding)
        value.force_encoding("UTF-8")
        raise Error, "texto que no es UTF-8 valido" unless value.valid_encoding?
      end
      value
    end

    def self.hex(text)
      Protocol.binary(text).unpack("H*")[0]
    end

    def self.note(message)
      @log.call("PokemonCodec: " + message) if @log
    rescue Exception
    end

    # --- datos del juego ------------------------------------------------------
    # Consultas a los datos compilados de Essentials. Fuera del juego (tests)
    # se usan clases falsas con la misma forma.
    module GameData
      @ids = {}

      # Conjunto de valores de las constantes de un modulo (PBSpecies,
      # PBMoves): asi lo comprueba el propio juego (getConstantName,
      # 178 - Compiler.rb:727), pero una sola vez.
      def self.ids(name)
        return @ids[name] if @ids[name]
        raise Error, "faltan los datos del juego (#{name})" unless Object.const_defined?(name)
        mod = Object.const_get(name)
        set = {}
        mod.constants.each do |c|
          value = mod.const_get(c) rescue nil
          set[value] = true if value.is_a?(Integer)
        end
        @ids[name] = set
      end

      def self.reset
        @ids = {}
      end

      def self.species?(id)
        return false unless id.is_a?(Integer) && id >= 1
        mod = Object.const_defined?("PBSpecies") ? Object.const_get("PBSpecies") : nil
        return false if mod && mod.respond_to?(:maxValue) && id > mod.maxValue
        !!ids("PBSpecies")[id]
      end

      def self.move?(id)
        return false unless id.is_a?(Integer) && id >= 1
        mod = Object.const_defined?("PBMoves") ? Object.const_get("PBMoves") : nil
        return false if mod && mod.respond_to?(:maxValue) && id > mod.maxValue
        !!ids("PBMoves")[id]
      end

      # Objetos: $ItemData como el juego (116 - PItem_Items.rb:19-48).
      def self.item?(id)
        return false unless id.is_a?(Integer) && id >= 1
        data = defined?($ItemData) ? $ItemData : nil
        return !data[id].nil? if data
        !!ids("PBItems")[id]
      end

      # PP maximos (PBMove#totalpp, 065 - PBMove.rb:77); nil si no se puede.
      def self.total_pp(move)
        move.respond_to?(:totalpp) ? move.totalpp.to_i : nil
      rescue Exception
        nil
      end

      def self.max_level
        return ::PBExperience::MAXLEVEL if defined?(::PBExperience) &&
                                           ::PBExperience.const_defined?(:MAXLEVEL)
        100
      end

      def self.level(pkmn)
        value = pkmn.level
        value.is_a?(Integer) ? value : nil
      rescue Exception
        nil
      end

      # 069 - PBExperience.rb:125-130.
      def self.max_exp(pkmn)
        return nil unless defined?(::PBExperience) &&
                          ::PBExperience.respond_to?(:pbGetMaxExperience)
        value = ::PBExperience.pbGetMaxExperience(pkmn.growthrate)
        value.is_a?(Integer) ? value : nil
      rescue Exception
        nil
      end
    end

    # --- lectura y escritura de bytes -------------------------------------------

    class Writer
      def initialize
        @data = Protocol.binary("")
      end

      def data
        @data
      end

      def raw(bytes)
        @data << Protocol.binary(bytes)
      end

      def u8(value)
        @data << [value].pack("C")
      end

      def u16(value)
        raise Error, "longitud #{value} demasiado grande" if value > 65535
        @data << [value].pack("n")
      end

      # Entero como texto decimal: vale para negativos y para los de mas de
      # 32 bits sin depender de pack con 64 bits en Ruby 1.8.7.
      def int(value)
        text = value.to_i.to_s
        u8(PokemonCodec::T_INT)
        u8(text.size)
        raw(text)
      end

      def str(value)
        bytes = Protocol.binary(value)
        u8(PokemonCodec::T_STR)
        u16(bytes.size)
        raw(bytes)
      end
    end

    class Reader
      def initialize(data)
        @data = data
        @pos = 0
      end

      def eof?
        @pos == @data.size
      end

      def left
        @data.size - @pos
      end

      def raw(count)
        raise Error, "Pokemon codificado incompleto" if count < 0 || @pos + count > @data.size
        piece = @data[@pos, count]
        @pos += count
        piece
      end

      def u8
        raw(1).unpack("C")[0]
      end

      def u16
        raw(2).unpack("n")[0]
      end

      def int
        int_after(u8)
      end

      def int_after(tag)
        raise Error, "se esperaba un entero" unless tag == PokemonCodec::T_INT
        size = u8
        raise Error, "entero demasiado largo" if size < 1 || size > 20
        text = raw(size)
        raise Error, "entero no valido" unless text =~ /\A-?[0-9]+\z/
        text.to_i
      end

      def str
        str_after(u8)
      end

      def str_after(tag)
        raise Error, "se esperaba un texto" unless tag == PokemonCodec::T_STR
        raw(u16)
      end
    end
  end
end
