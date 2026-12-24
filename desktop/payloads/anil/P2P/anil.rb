# PokePeer Online - adaptadores de Pokemon Anil (Essentials v21)
# Ruby 1.8.7 compatible. Todo lo especifico de v21 vive aqui: el resto del
# codigo (trade, pokemon_codec, ui, random_team, battle) viene de main y sigue
# siendo el de Essentials v16. install_adapters se llama desde p2p_loader.rb
# cuando el juego ya ha cargado sus clases.
module P2P
  module Anil
    STATS = [:HP, :ATTACK, :DEFENSE, :SPEED, :SPECIAL_ATTACK, :SPECIAL_DEFENSE] unless const_defined?(:STATS)
    # PAK2 = PAK1 + campos extra (EXTRA_FIELDS). Se siguen leyendo los PAK1:
    # puede haber diarios de intercambio pendientes de una version anterior.
    MAGIC = "PAK2" unless const_defined?(:MAGIC)
    MAGIC_OLD = "PAK1" unless const_defined?(:MAGIC_OLD)
    MAX_MOVES = 4 unless const_defined?(:MAX_MOVES)
    MAX_STR = 256 unless const_defined?(:MAX_STR)

    class Error < RuntimeError; end unless const_defined?(:Error)

    def self.active?
      defined?(P2P::Game) && P2P::Game.modern?
    end

    # Reglas de la partida de cada uno (plugins de Anil) que cambian los datos
    # de un Pokemon al crearlo, leerlo o combatir. En un blob mandan los datos
    # del blob, y en un combate online los dos juegos tienen que calcular lo
    # mismo, asi que se apagan mientras dura el bloque:
    #   random_enabled     Modo Random: especie, habilidad y tipos al azar.
    #   level_cap_enabled  Level Caps EX: level= y level recortan el nivel al
    #                      tope de las medallas de ESTA partida.
    #   challenge_started  Nuzlocke EX: PS a 0 = muerto para siempre, y cada
    #                      debilitado resta una vida de la partida.
    NEUTRAL_FLAGS = [:random_enabled, :level_cap_enabled,
                     :challenge_started] unless const_defined?(:NEUTRAL_FLAGS)

    def self.neutral
      global = defined?($PokemonGlobal) ? $PokemonGlobal : nil
      saved = []
      begin
        NEUTRAL_FLAGS.each do |name|
          next unless global && global.respond_to?(name) && global.respond_to?("#{name}=")
          saved << [name, global.send(name)]
          global.send("#{name}=", false)
        end
        yield
      ensure
        saved.each { |name, value| global.send("#{name}=", value) }
      end
    end

    def self.game_class(name)
      Object.const_defined?(name) ? Object.const_get(name) : nil
    end

    # En v21 Owner y Move viven dentro de Pokemon, no en Object.
    def self.pokemon_nested(name)
      klass = game_class("Pokemon")
      return nil unless klass && klass.const_defined?(name)
      klass.const_get(name)
    end

    # ---------------------------------------------------------------------
    # Codec v21. Especies, movimientos y objetos son SIMBOLOS; IV/EV son hashes
    # indexados por estadistica, y los movimientos son Pokemon::Move.
    # ---------------------------------------------------------------------
    def self.w_str(text)
      value = P2P::Protocol.binary(text.to_s)
      raise Error, "texto demasiado largo" if value.bytesize > MAX_STR
      [value.bytesize].pack("n") + value
    end

    def self.r_str(data, pos)
      raise Error, "cadena cortada" if pos.to_i + 2 > data.size
      length = data[pos, 2].unpack("n")[0]
      raise Error, "cadena demasiado larga" if length > MAX_STR
      raise Error, "cadena cortada" if pos + 2 + length > data.size
      value = data[pos + 2, length]
      if value.respond_to?(:force_encoding)
        value = value.dup
        value.force_encoding("UTF-8")
        raise Error, "texto que no es UTF-8 valido" unless value.valid_encoding?
      end
      [value, pos + 2 + length]
    end

    def self.w_num(value, bytes)
      case bytes
      when 1 then [value.to_i & 0xFF].pack("C")
      when 2 then [value.to_i & 0xFFFF].pack("n")
      when 4 then [value.to_i & 0xFFFFFFFF].pack("N")
      else raise Error, "tamano de numero no soportado"
      end
    end

    def self.r_num(data, pos, bytes)
      fmt = bytes == 1 ? "C" : (bytes == 2 ? "n" : "N")
      raise Error, "numero cortado" if pos.to_i + bytes > data.size
      [data[pos, bytes].unpack(fmt)[0], pos + bytes]
    end

    def self.sym(str)
      str.to_s.empty? ? nil : str.to_s.to_sym
    end

    # En v21 item/ability/nature son objetos GameData; el blob guarda su ID.
    def self.id_of(value)
      return "" if value.nil?
      return value.id.to_s if value.respond_to?(:id)
      value.to_s
    end

    def self.exists?(kind, id)
      data = game_class("GameData")
      return false unless data && data.const_defined?(kind)
      mod = data.const_get(kind)
      return false unless mod.respond_to?(:exists?)
      mod.exists?(id)
    rescue Exception
      false
    end

    def self.name_of(kind, id)
      data = game_class("GameData")
      return id.to_s unless data && data.const_defined?(kind)
      value = data.const_get(kind).get(id)
      return id.to_s unless value && value.respond_to?(:name)
      value.name.to_s
    rescue Exception
      id.to_s
    end

    # ---------------------------------------------------------------------
    # Campos extra (PAK2): lo que un intercambio perdia. Misma lista que
    # write_pkmn/parse_pkmn del Cable Club del juego, mas los contadores de
    # evolucion. Cada valor se valida al codificar y al decodificar: el otro
    # lado puede mandar cualquier cosa.
    # ---------------------------------------------------------------------
    EXTRA_FIELDS = [
      [:nature_for_stats, :id, "Nature"], [:ability_index, :int],
      [:forced_ability, :id, "Ability"], [:super_shiny, :bool],
      [:cached_super_shiny_hue, :int], [:forced_form, :int],
      [:ivMaxed, :flags], [:statusCount, :int], [:first_moves, :ids, "Move"],
      [:ribbons, :ids, "Ribbon"], [:markings, :ints],
      [:cool, :int], [:beauty, :int], [:cute, :int], [:smart, :int],
      [:tough, :int], [:sheen, :int], [:obtain_text, :text],
      [:hatched_map, :int], [:timeEggHatched, :int], [:shiny_leaf, :int],
      [:evo_move_count, :counts, "Move"], [:evo_crest_count, :counts, "Item"],
      [:evo_recoil_count, :int], [:evo_step_count, :int], [:traded, :bool],
      [:mail, :mail], [:fused, :blob]
    ] unless const_defined?(:EXTRA_FIELDS)
    MAX_LIST = 255 unless const_defined?(:MAX_LIST)
    MAX_TEXT = 1024 unless const_defined?(:MAX_TEXT)
    MAX_FUSED = 4096 unless const_defined?(:MAX_FUSED)

    # Deja el valor en su forma valida, o nil si no vale (no se manda/aplica).
    def self.clean(kind, data_kind, value)
      return nil if value.nil?
      case kind
      when :int then value.is_a?(Numeric) || value.is_a?(Time) ? value.to_i : nil
      when :bool then value ? true : false
      when :text, :blob then value.is_a?(String) ? value : nil
      when :id
        id = sym(id_of(value))
        id && exists?(data_kind, id) ? id : nil
      when :ids
        return nil unless value.is_a?(Array)
        value.map { |v| clean(:id, data_kind, v) }.compact[0, MAX_LIST]
      when :ints
        value.is_a?(Array) ? value.map { |v| v.to_i }[0, MAX_LIST] : nil
      when :flags
        # Hash en el Pokemon; en el blob, la lista de las que valen true.
        value = value.keys.select { |stat| value[stat] } if value.is_a?(Hash)
        value.is_a?(Array) ? STATS.select { |stat| value.include?(stat) } : nil
      when :counts
        # Hash en el Pokemon; en el blob, una lista de parejas.
        return nil unless value.is_a?(Hash) || value.is_a?(Array)
        pairs = []
        value.each do |k, v|
          id = clean(:id, data_kind, k)
          pairs << [id, v.to_i] if id
        end
        pairs[0, MAX_LIST]
      when :mail
        return nil unless value.is_a?(Array) && value.length == 6
        item = clean(:id, "Item", value[0])
        return nil unless item && value[1].is_a?(String) && value[2].is_a?(String)
        [item, value[1], value[2]] + value[3, 3].map { |poke| clean_mail_poke(poke) }
      end
    rescue Exception
      nil
    end

    # Pokemon dibujado en una carta: [especie, genero, shiny, forma, oscuro, huevo].
    def self.clean_mail_poke(poke)
      return nil unless poke.is_a?(Array) && poke.length >= 6
      species = clean(:id, "Species", poke[0])
      return nil unless species
      [species, poke[1].to_i, poke[2] ? true : false, poke[3].to_i,
       poke[4] ? true : false, poke[5] ? true : false]
    end

    def self.w_value(value)
      case value
      when nil then "n"
      when true then "t"
      when false then "f"
      when Integer then "i" + w_str(value.to_s)
      when Symbol then "y" + w_str(value.to_s)
      when String
        text = P2P::Protocol.binary(value)
        "s" + [text.bytesize].pack("n") + text
      when Array
        raise Error, "lista demasiado larga" if value.length > MAX_LIST
        out = P2P::Protocol.binary("a") + [value.length].pack("C")
        value.each { |v| out << w_value(v) }
        out
      else raise Error, "dato no soportado: #{value.class}"
      end
    end

    def self.r_value(data, pos, depth = 0)
      raise Error, "datos extra cortados" if pos >= data.size || depth > 4
      kind = data[pos, 1]
      pos += 1
      case kind
      when "n" then [nil, pos]
      when "t" then [true, pos]
      when "f" then [false, pos]
      when "i", "y"
        text, pos = r_str(data, pos)
        return [sym(text), pos] if kind == "y"
        raise Error, "numero no valido" unless text =~ /\A-?\d{1,18}\z/
        [text.to_i, pos]
      when "s"
        length, pos = r_num(data, pos, 2)
        raise Error, "texto cortado" if pos + length > data.size
        [data[pos, length], pos + length]
      when "a"
        count, pos = r_num(data, pos, 1)
        list = []
        count.times do
          value, pos = r_value(data, pos, depth + 1)
          list << value
        end
        [list, pos]
      else raise Error, "dato extra desconocido"
      end
    end

    def self.utf8(text)
      value = text.dup
      value.force_encoding("UTF-8") if value.respond_to?(:force_encoding)
      raise Error, "texto que no es UTF-8 valido" if value.respond_to?(:valid_encoding?) &&
                                                     !value.valid_encoding?
      value
    end

    # Bytes de los campos extra: numero de campos y [nombre, valor] de cada uno.
    def self.encode_extras(pkmn, depth)
      list = []
      EXTRA_FIELDS.each do |name, kind, data_kind|
        value = pkmn.instance_variable_get("@#{name}")
        next if value.nil?
        if kind == :mail
          next unless value.respond_to?(:message)
          value = [value.item, value.message.to_s, value.sender.to_s,
                   value.poke1, value.poke2, value.poke3]
        elsif kind == :blob
          next if depth > 0
          value = encode(value, depth + 1)
          raise Error, "el Pokemon fusionado ocupa demasiado" if value.bytesize > MAX_FUSED
        end
        value = clean(kind, data_kind, value)
        next if value.nil? || value == []
        raise Error, "texto demasiado largo" if kind == :text && value.bytesize > MAX_TEXT
        list << [name, value]
      end
      out = P2P::Protocol.binary("") + [list.length].pack("C")
      list.each { |name, value| out << w_str(name) << w_value(value) }
      out
    end

    def self.decode_extras(data, pos)
      extras = {}
      count, pos = r_num(data, pos, 1)
      count.times do
        name, pos = r_str(data, pos)
        value, pos = r_value(data, pos)
        # Un campo que esta version no conoce se ignora.
        field = EXTRA_FIELDS.find { |f| f[0].to_s == name }
        next unless field
        value = clean(field[1], field[2], value)
        extras[field[0]] = value unless value.nil?
      end
      extras
    end

    def self.apply_extras(pkmn, extras, depth)
      EXTRA_FIELDS.each do |name, kind, _data_kind|
        next unless extras.has_key?(name)
        value = extras[name]
        case kind
        when :text then value = utf8(value)
        when :flags
          flags = {}
          value.each { |stat| flags[stat] = true }
          value = flags
        when :counts
          counts = {}
          value.each { |k, v| counts[k] = v }
          value = counts
        when :mail
          klass = game_class("Mail")
          next unless klass
          value = klass.new(value[0], utf8(value[1]), utf8(value[2]),
                            value[3], value[4], value[5])
        when :blob
          next if depth > 0
          value = decode(value, depth + 1)
        end
        pkmn.instance_variable_set("@#{name}", value)
      end
    end

    def self.encode(pkmn, depth = 0)
      raise Error, "Pokemon no valido" unless pkmn
      species = pkmn.species
      raise Error, "el Pokemon no tiene especie" unless exists?("Species", species)
      owner = pkmn.owner
      body = P2P::Protocol.binary("")
      body << w_str(species)
      body << w_num(pkmn.form_simple.to_i, 2)
      body << w_num(pkmn.level.to_i, 2)
      body << w_num(pkmn.exp.to_i, 4)
      body << w_num(pkmn.personalID.to_i, 4)
      body << w_num(owner ? owner.id.to_i : 0, 4)
      body << w_str(owner ? owner.name.to_s : "")
      body << w_num(owner ? owner.gender.to_i : 2, 1)
      body << w_num(owner ? owner.language.to_i : 2, 1)
      body << w_num(pkmn.hp.to_i, 2)
      STATS.each { |s| body << w_num(pkmn.iv[s].to_i, 1) }
      STATS.each { |s| body << w_num(pkmn.ev[s].to_i, 1) }
      body << w_num(pkmn.pokerus.to_i, 1)
      body << w_str(P2P::Anil.id_of(pkmn.item))
      body << w_str(pkmn.status ? pkmn.status.to_s : "")
      moves = pkmn.moves || []
      raise Error, "demasiados movimientos" if moves.length > MAX_MOVES
      body << w_num(moves.length, 1)
      moves.each do |move|
        body << w_str(move.id.to_s)
        body << w_num(move.pp.to_i, 2)
        body << w_num(move.ppup.to_i, 1)
      end
      body << w_str(pkmn.name ? pkmn.name.to_s : "")
      body << w_num(pkmn.happiness.to_i, 1)
      body << w_str(P2P::Anil.id_of(pkmn.poke_ball))
      body << w_num(pkmn.gender.to_i, 1)
      body << w_str(P2P::Anil.id_of(pkmn.nature))
      body << w_str(P2P::Anil.id_of(pkmn.ability))
      body << w_num(pkmn.shiny? ? 1 : 0, 1)
      body << w_num(pkmn.obtain_method.to_i, 1)
      body << w_num(pkmn.obtain_map.to_i, 4)
      body << w_num(pkmn.obtain_level.to_i, 1)
      body << w_num(pkmn.timeReceived.to_i, 4)
      body << encode_extras(pkmn, depth)
      MAGIC + body + w_num(hash(body), 4)
    rescue Error
      raise
    rescue Exception => error
      raise Error, "no se pudo codificar el Pokemon: #{error.class}: #{error.message}"
    end

    def self.decode(blob, depth = 0)
      data = blob.to_s
      raise Error, "blob demasiado corto" if data.size < 8
      raise Error, "formato de otro juego" unless [MAGIC, MAGIC_OLD].include?(data[0, 4])
      body = data[4, data.size - 8]
      sum = data[data.size - 4, 4].unpack("N")[0]
      raise Error, "checksum incorrecto" unless sum == hash(body)
      pos = 0
      species_s, pos = r_str(body, pos)
      species = sym(species_s)
      raise Error, "especie desconocida: #{species_s}" unless exists?("Species", species)
      form, pos = r_num(body, pos,2)
      level, pos = r_num(body, pos,2)
      exp, pos = r_num(body, pos,4)
      pid, pos = r_num(body, pos,4)
      tid, pos = r_num(body, pos,4)
      ot, pos = r_str(body, pos)
      otgender, pos = r_num(body, pos,1)
      otlang, pos = r_num(body, pos,1)
      hp, pos = r_num(body, pos,2)
      iv = {}
      STATS.each { |s| iv[s], pos = r_num(body, pos,1) }
      ev = {}
      STATS.each { |s| ev[s], pos = r_num(body, pos,1) }
      pokerus, pos = r_num(body, pos,1)
      item_s, pos = r_str(body, pos)
      status_s, pos = r_str(body, pos)
      count, pos = r_num(body, pos,1)
      raise Error, "demasiados movimientos" if count > MAX_MOVES
      moves = []
      count.times do
        move_s, pos = r_str(body, pos)
        pp, pos = r_num(body, pos,2)
        ppup, pos = r_num(body, pos,1)
        move_id = sym(move_s)
        raise Error, "movimiento desconocido: #{move_s}" unless exists?("Move", move_id)
        moves << [move_id, pp, ppup]
      end
      nickname, pos = r_str(body, pos)
      happiness, pos = r_num(body, pos,1)
      ball_s, pos = r_str(body, pos)
      gender, pos = r_num(body, pos,1)
      nature_s, pos = r_str(body, pos)
      ability_s, pos = r_str(body, pos)
      shiny, pos = r_num(body, pos,1)
      obtain_method, pos = r_num(body, pos,1)
      obtain_map, pos = r_num(body, pos,4)
      obtain_level, pos = r_num(body, pos,1)
      time_received, pos = r_num(body, pos,4)
      extras = data[0, 4] == MAGIC ? decode_extras(body, pos) : {}

      klass = game_class("Pokemon")
      raise Error, "la clase Pokemon del juego no existe" unless klass
      owner_class = game_class("Owner") || pokemon_nested("Owner")
      owner = owner_class ? owner_class.new(tid, ot, otgender, otlang) : nil
      pkmn = klass.new(species, level, owner, false, false)
      pkmn.instance_variable_set(:@form, form)
      pkmn.instance_variable_set(:@exp, exp)
      pkmn.instance_variable_set(:@personalID, pid)
      pkmn.instance_variable_set(:@iv, iv)
      pkmn.instance_variable_set(:@ev, ev)
      pkmn.pokerus = pokerus if pokerus > 0
      pkmn.item = sym(item_s) if !item_s.empty? && exists?("Item", sym(item_s))
      pkmn.moves = []
      moves.each do |move_id, pp, ppup|
        move = game_class("Move") || pokemon_nested("Move")
        obj = move ? move.new(move_id) : nil
        next unless obj
        obj.ppup = ppup if obj.respond_to?(:ppup=)
        obj.pp = pp if obj.respond_to?(:pp=)
        pkmn.moves.push(obj)
      end
      pkmn.name = nickname if !nickname.empty? && pkmn.respond_to?(:name=)
      pkmn.happiness = happiness if pkmn.respond_to?(:happiness=)
      pkmn.poke_ball = sym(ball_s) if !ball_s.empty? && pkmn.respond_to?(:poke_ball=)
      pkmn.gender = gender if pkmn.respond_to?(:gender=)
      pkmn.nature = sym(nature_s) if !nature_s.empty? && pkmn.respond_to?(:nature=)
      pkmn.ability = sym(ability_s) if !ability_s.empty? && pkmn.respond_to?(:ability=)
      pkmn.instance_variable_set(:@shiny, shiny == 1)
      pkmn.obtain_method = obtain_method if pkmn.respond_to?(:obtain_method=)
      pkmn.obtain_map = obtain_map if pkmn.respond_to?(:obtain_map=)
      pkmn.obtain_level = obtain_level if pkmn.respond_to?(:obtain_level=)
      pkmn.instance_variable_set(:@timeReceived, time_received)
      apply_extras(pkmn, extras, depth)
      # Primero las estadisticas (IV, EV y naturaleza ya son los del blob) y
      # despues los PS: hp= los recorta al maximo y calc_stats los mueve con
      # el. El estado al final: el juego lo ignora en un debilitado.
      pkmn.calc_stats if pkmn.respond_to?(:calc_stats)
      pkmn.hp = hp
      pkmn.status = sym(status_s) if !status_s.empty?
      if extras.has_key?(:statusCount)
        pkmn.instance_variable_set(:@statusCount, extras[:statusCount])
      end
      pkmn
    rescue Error
      raise
    rescue Exception => error
      if defined?(P2P::Loader)
        P2P::Loader.boot_log("decode: #{error.class}: #{error.message} | " +
                             (error.backtrace || []).first(6).join(" | "))
      end
      raise Error, "no se pudo decodificar el Pokemon: #{error.class}: #{error.message}"
    end

    def self.hash(text)
      value = 2166136261
      text.to_s.each_byte { |byte| value = ((value ^ byte) * 16777619) & 0xFFFFFFFF }
      value
    end

    def self.identity(pkmn)
      owner = pkmn.owner
      "#{pkmn.personalID.to_i.to_s(16)}-#{owner ? owner.id.to_i.to_s(16) : '0'}-" +
        hash(owner ? owner.name.to_s : "").to_s(16)
    end

    def self.species_name(species)
      name_of("Species", species)
    end

    def self.species_label(pkmn)
      species = pkmn.species
      "#{name_of('Species', species)} (##{species})"
    rescue Exception
      "?"
    end

    def self.level(pkmn)
      neutral { pkmn.level.to_i }
    end

    # Tope de nivel de esta partida (Level Caps EX) o nil si no hay.
    def self.level_cap
      growth = pokemon_growth_rate
      growth ? growth.max_level.to_i : nil
    rescue Exception
      nil
    end

    def self.pokemon_growth_rate
      data = game_class("GameData")
      return nil unless data && data.const_defined?("GrowthRate")
      growth = data.const_get("GrowthRate")
      growth.respond_to?(:max_level) ? growth : nil
    end

    # Un Pokemon por encima del tope pierde niveles para siempre en cuanto el
    # juego le lee el nivel: mejor no recibirlo y decir por que.
    def self.receive_problem(pkmn)
      cap = level_cap
      nivel = level(pkmn)
      return nil if cap.nil? || cap <= 0 || nivel <= cap
      "es de nivel #{nivel} y el tope de nivel de esa partida es #{cap}: perderia niveles"
    end

    # Reglas del juego para el Pokemon propio, o nil.
    def self.offer_problem(pkmn)
      if pkmn.respond_to?(:cannot_trade) && pkmn.cannot_trade
        return "el juego no deja intercambiarlo"
      end
      if pkmn.respond_to?(:perma_faint) && pkmn.perma_faint
        return "ha caido en tu Nuzlocke"
      end
      nil
    end

    # Texto de la oferta (P2P::Trade.describe lee variables de v16).
    def self.describe(pkmn)
      name = species_name(pkmn.species)
      nick = P2P::Trade.safe(pkmn.name)
      first = "#{name} Nv. #{level(pkmn)}"
      first += " \"#{nick}\"" if !nick.empty? && nick != name
      first += " (shiny)" if pkmn.shiny?
      lines = [first]
      owner = pkmn.owner
      second = "EO #{P2P::Trade.safe(owner ? owner.name : '')} " +
               "(ID #{sprintf('%05d', (owner ? owner.id.to_i : 0) & 0xFFFF)})"
      item = id_of(pkmn.item)
      second += ", lleva #{name_of('Item', sym(item))}" unless item.empty?
      lines << second
      extra = []
      nature = id_of(pkmn.nature)
      extra << "naturaleza #{name_of('Nature', sym(nature))}" unless nature.empty?
      ability = id_of(pkmn.ability)
      extra << "habilidad #{name_of('Ability', sym(ability))}" unless ability.empty?
      lines << extra.join(", ") unless extra.empty?
      moves = (pkmn.moves || []).compact.map { |move| name_of("Move", move.id) }
      lines << "Mov.: " + moves.join(", ") unless moves.empty?
      P2P::Trade.utf8(lines.join("\n")).gsub("\\", "/")
    end

    def self.check(pkmn)
      blob = encode(pkmn)
      decode(blob)
      blob
    end

    # ---------------------------------------------------------------------
    # Instalacion de adaptadores. Se hace una sola vez, en loader.install.
    # ---------------------------------------------------------------------
    def self.override(mod, name, &block)
      singleton = (class << mod; self; end)
      singleton.send(:define_method, name, &block)
    end

    def self.install_adapters
      return false unless active?
      # El modo aleatorio de Anil usa el generador local del juego
      # (random_anil.rb) y luego el intercambio normal de equipos.
      codec = defined?(P2P::PokemonCodec) ? P2P::PokemonCodec : nil
      if codec
        override(codec, :encode) { |pkmn, *| P2P::Anil.neutral { P2P::Anil.encode(pkmn) } }
        override(codec, :decode) { |blob, *| P2P::Anil.neutral { P2P::Anil.decode(blob) } }
        override(codec, :check) { |pkmn| P2P::Anil.neutral { P2P::Anil.check(pkmn) } }
        override(codec, :identity) { |pkmn| P2P::Anil.identity(pkmn) }
        override(codec, :species_name) { |species| P2P::Anil.species_name(species) }
        override(codec, :species_label) { |pkmn| P2P::Anil.species_label(pkmn) }
        gd = codec.const_defined?(:GameData) ? codec.const_get(:GameData) : nil
        override(gd, :level) { |pkmn| P2P::Anil.level(pkmn) } if gd
      end

      if defined?(P2P::Trade)
        override(P2P::Trade, :describe) { |pkmn| P2P::Anil.describe(pkmn) }
      end

      if defined?(P2P::Trade::GameAdapter)
        P2P::Trade::GameAdapter.class_eval do
          def trainer_id
            trainer = P2P::Game.trainer
            trainer ? trainer.id.to_i : 0
          end

          def trainer_name
            trainer = P2P::Game.trainer
            trainer ? trainer.name.to_s : "Entrenador"
          end

          def party
            P2P::Game.party(P2P::Game.trainer) || []
          end

          # En v21 la partida no se guarda con pbSave: Game.save usa la ranura
          # activa (Multi Save) o SaveData::FILE_PATH. El diario usa un entero
          # estable para distinguir partidas; el nombre de la ranura no lo es.
          def save_slot
            player = P2P::Game.trainer
            return 0 unless player && player.respond_to?(:save_slot)
            value = player.save_slot
            return 0 if value.nil?
            return value if value.is_a?(Integer)
            n = 2166136261
            value.to_s.each_byte { |byte| n = ((n ^ byte) * 16777619) & 0xFFFFFFFF }
            n & 0x7FFFFFFF
          end

          # Sin ranura (partida nueva que no se ha guardado nunca) Game.save
          # devuelve false y el intercambio se anulaba al final.
          def ready_problem
            player = P2P::Game.trainer
            return nil unless player && player.respond_to?(:save_slot)
            return nil unless player.save_slot.nil?
            "Guarda la partida una vez antes de intercambiar."
          end

          def save_file
            player = P2P::Game.trainer
            slot = player && player.respond_to?(:save_slot) ? player.save_slot : nil
            if defined?(::SaveData) && ::SaveData.respond_to?(:get_full_path) && slot
              return ::SaveData.get_full_path(slot)
            end
            name = slot && slot.to_s != "" ? "#{slot}.rxdata" : "Game.rxdata"
            if defined?(::RTP) && ::RTP.respond_to?(:getSaveFileName)
              return ::RTP.getSaveFileName(name)
            end
            name
          end

          def save!
            backup!
            ok = defined?(::Game) && ::Game.respond_to?(:save) ? ::Game.save : false
            log("Game.save: #{ok ? 'ok' : 'FALLO'}")
            !!ok
          rescue Exception => error
            log("Game.save lanzo #{error.class}: #{error.message}")
            false
          end

          def register(pkmn)
            player = P2P::Game.trainer
            return unless player && player.respond_to?(:pokedex)
            player.pokedex.register(pkmn)
            species = pkmn.species
            player.pokedex.set_owned(species) if player.pokedex.respond_to?(:set_owned)
            P2P::Game.call(:pbSeenForm, pkmn)
          rescue Exception
          end
        end
      end

      if defined?(P2P::Trade::GameUi)
        P2P::Trade::GameUi.class_eval do
          def message(text)
            P2P::Game.call(:pbMessage, text.to_s)
          end

          def choose_pokemon(party, problem)
            chosen = -1
            P2P::Game.call(:pbFadeOutIn, 99999) do
              scene_class = P2P::Anil.game_class("PokemonParty_Scene")
              screen_class = P2P::Anil.game_class("PokemonPartyScreen")
              next unless scene_class && screen_class
              screen = screen_class.new(scene_class.new, party)
              able = proc do |pkmn|
                index = nil
                party.each_with_index { |other, i| index = i if other.equal?(pkmn) }
                index && problem.call(index).nil?
              end
              chosen = screen.pbChooseAblePokemon(able, true)
            end
            chosen.to_i >= 0 ? chosen.to_i : nil
          rescue Exception
            nil
          end

          def summary(pkmn)
            P2P::Game.call(:pbFadeOutIn, 99999) do
              scene_class = P2P::Anil.game_class("PokemonSummary_Scene")
              screen_class = P2P::Anil.game_class("PokemonSummaryScreen")
              next unless scene_class && screen_class
              screen_class.new(scene_class.new).pbStartScreen([pkmn], 0)
            end
          rescue Exception
          end

          def animation(given, received, peer_name)
            scene_class = P2P::Anil.game_class("PokemonTrade_Scene")
            return unless scene_class
            P2P::Game.call(:pbFadeOutInWithMusic, 99999) do
              scene = scene_class.new
              name = P2P::Game.trainer
              scene.pbStartScreen(given, received, name ? name.name.to_s : "", peer_name)
              scene.pbTrade
              scene.pbEndScreen
            end
          rescue Exception => error
            P2P::Loader.boot_log("animacion de intercambio: #{error.class}: #{error.message}") if defined?(P2P::Loader)
          end
        end
      end
      true
    end
  end
end
