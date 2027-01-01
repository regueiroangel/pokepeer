# PokePeer Online - perfil del juego anfitrion (Ruby 1.8.7 compatible).
#
# El mod se adapta al juego en el que corre:
#   * Pokemon Z (Essentials v16): menu Online hablando con la recepcionista;
#     F7 solo con $DEBUG.
#   * Juegos con Essentials v20/v21 (interfaz Battle/GameData): F7 abre el
#     menu siempre y los adaptadores v21 (anil.rb) traducen codec, intercambio
#     y combate.
#   * Juegos clasicos v16-v18 (y v19): se usa el codec y el combate de
#     PokeBattle_Battle; el menu se abre con F7 salvo en Pokemon Z.
#
# Este archivo se carga en preload, cuando los scripts del juego todavia no se
# han ejecutado. Por eso la deteccion se hace dentro de metodos: se evalua mas
# tarde, en install/identity, cuando Essentials y los datos ya existen.
module P2P
  module Game
    LEGACY_VERSION = "2.18" unless const_defined?(:LEGACY_VERSION)
    MODERN_VERSION = "4.14" unless const_defined?(:MODERN_VERSION)
    PlayerMetadata = Struct.new(:trainer_type, :walk_charset) unless const_defined?(:PlayerMetadata)

    # Title= de Game.ini (el mismo en las dos copias del juego). nil si no
    # existe o no se puede leer (tests o preload sin carpeta de juego).
    def self.ini_title
      return @ini_title if defined?(@ini_title)
      @ini_title = nil
      begin
        if File.exist?("Game.ini")
          File.open("Game.ini", "rb") do |file|
            file.each_line do |line|
              line = line.sub(/\r?\n\z/, "")
              if line =~ /^\s*Title\s*=\s*(.*)$/i
                value = $1.strip
                @ini_title = value if value && !value.empty?
                break
              end
            end
          end
        end
      rescue Exception
      end
      @ini_title
    end

    # Normaliza el titulo a ASCII (minusculas, sin tildes ni dieresis) para
    # compararlo e identificarlo en el handshake. Trabaja byte a byte para
    # funcionar igual en Ruby 1.8.7 y en Ruby 3 con UTF-8 o Latin-1.
    def self.fold(text)
      bytes = text.to_s.unpack("C*")
      out = []
      i = 0
      while i < bytes.length
        b = bytes[i]
        if b == 0xC3 && i + 1 < bytes.length
          n = bytes[i + 1]
          # Mayusculas (0x80-0x9F) y minusculas (0xA0-0xBF) de Latin-1.
          mapped = case n
            when 0x80, 0x81, 0x82, 0x83, 0x84, 0x85,
                 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5 then "a"
            when 0x88, 0x89, 0x8A, 0x8B,
                 0xA8, 0xA9, 0xAA, 0xAB then "e"
            when 0x8C, 0x8D, 0x8E, 0x8F,
                 0xAC, 0xAD, 0xAE, 0xAF then "i"
            when 0x92, 0x93, 0x94, 0x95, 0x96,
                 0xB2, 0xB3, 0xB4, 0xB5, 0xB6 then "o"
            when 0x99, 0x9A, 0x9B, 0x9C,
                 0xB9, 0xBA, 0xBB, 0xBC then "u"
            when 0x91, 0xB1 then "n"
            when 0x87, 0xA7 then "c"
          end
          if mapped
            out << mapped
            i += 2
            next
          end
        end
        unit = case b
          when 0xC1, 0xE1, 0xC0, 0xE0, 0xC4, 0xE4, 0xC2, 0xE2, 0xC3, 0xE3, 0xC5, 0xE5 then "a"
          when 0xC9, 0xE9, 0xC8, 0xE8, 0xCB, 0xEB, 0xCA, 0xEA then "e"
          when 0xCD, 0xED, 0xCC, 0xEC, 0xCF, 0xEF, 0xCE, 0xEE then "i"
          when 0xD3, 0xF3, 0xD2, 0xF2, 0xD6, 0xF6, 0xD4, 0xF4, 0xD5, 0xF5 then "o"
          when 0xDA, 0xFA, 0xD9, 0xF9, 0xDC, 0xFC, 0xDB, 0xFB then "u"
          when 0xD1, 0xF1 then "n"
          when 0xC7, 0xE7 then "c"
          else b < 128 ? b.chr : nil
        end
        out << unit if unit
        i += 1
      end
      out.join.downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    # Familias conocidas: el Title= de una copia puede llevar un sufijo
    # (p. ej. "Pokemon Z CombateA") y aun asi debe conectar con la original.
    FAMILIES = {
      "pokemon z" => "pokemon z",
      "pokemon anil" => "pokemon anil",
      "pokemon opalo" => "pokemon opalo",
      "pokemon unbreakable ties" => "pokemon unbreakable ties",
      "pokemon awakening" => "pokemon awakening",
      "pokemon panteon" => "pokemon panteon",
      "reminiscencia" => "reminiscencia",
      "pokemon reminiscencia" => "reminiscencia",
      "pokemon iliada" => "pokemon iliada",
      "pokemon consonancia" => "pokemon consonancia",
      "pokemon compact" => "pokemon compact",
      "pokemon atlas" => "pokemon atlas",
      "pokemon azabache" => "pokemon azabache"
    } unless const_defined?(:FAMILIES)

    # Familias conocidas: el Title= de una copia puede llevar un sufijo
    # (p. ej. "Pokemon Z CombateA") y aun asi debe conectar con la original.
    def self.known_family_id(title)
      folded = fold(title)
      FAMILIES.each do |prefix, id|
        next unless folded == prefix ||
                    (folded.start_with?(prefix) &&
                     !(folded[prefix.length, 1].to_s =~ /[a-z0-9]/))
        return id
      end
      nil
    end

    def self.family(title)
      known_family_id(title) || fold(title)
    end

    # True cuando corremos sobre Essentials v20/v21 (GameData). Se comprueba
    # GameData, que no existia en v16, y el numero de Essentials si esta definido.
    def self.modern?
      if defined?(Essentials) && Essentials.respond_to?(:const_defined?) &&
         Essentials.const_defined?(:VERSION) &&
         Essentials::VERSION.to_s =~ /^2[01]/
        return true
      end
      return true if defined?(GameData) && defined?(Settings)
      false
    end

    # Interfaz de combate Battle/Battle::Battler (Essentials v21).
    def self.v21?
      defined?(::Battle) && defined?(::Battle::Battler)
    end

    # Interfaz PokeBattle_Battle de Essentials v19 (GameData + PokeBattle_Battle).
    def self.v19?
      modern? && !v21? && defined?(::PokeBattle_Battle)
    end

    # Version base del juego (la que va en el handshake si no hay Game.ini).
    def self.base_version
      if modern? && defined?(Settings) && Settings.respond_to?(:const_defined?) &&
         Settings.const_defined?(:GAME_VERSION)
        return Settings::GAME_VERSION.to_s
      end
      return MODERN_VERSION if modern?
      return VERSION_JUEGO.to_s if defined?(VERSION_JUEGO)
      if defined?(Essentials) && Essentials.respond_to?(:const_defined?) &&
         Essentials.const_defined?(:VERSION)
        version = Essentials::VERSION.to_s
        return version unless version.empty?
      end
      LEGACY_VERSION
    end

    # Version que va en el handshake. Con Game.ini incluye el titulo: dos
    # juegos distintos que declaren GAME_VERSION = "1.0.0" no deben conectar.
    def self.version
      base = base_version
      title = ini_title
      return base if title.nil? || title.empty?
      id = known_family_id(title)
      return base if id.nil?
      "#{id} #{base}".strip
    end

    def self.name
      title = ini_title
      return title if title && !title.empty?
      return "Pokemon Anil" if modern?
      "Pokemon Z"
    end

    # Pokemon Z es el unico juego con recepcionista en el Centro Pokemon.
    # Sin Game.ini (tests) se conserva el comportamiento historico de Z.
    def self.legacy_z?
      title = ini_title
      return true if title.nil? || title.empty?
      id = known_family_id(title)
      return id == "pokemon z" if id
      # Copia de pruebas con Title= personalizado (PP_A/PP_B...): en los
      # juegos clasicos se conserva el comportamiento de Z.
      !modern?
    end

    # En Essentials v21 la variable global del entrenador paso de $Trainer a
    # $player. El handshake mostraba "Jugador" e ID 0 si no lo adaptabamos.
    def self.trainer
      if modern? && defined?($player) && $player
        return $player
      end
      return $Trainer if defined?($Trainer) && $Trainer
      return $player if defined?($player) && $player
      return nil
    end

    # v16 usa trainertype (entero); v21 usa trainer_type, que puede ser un
    # simbolo (:PLAYER). Se normaliza a un entero estable con FNV-1a de 16 bits
    # para que los dos jugadores con la misma version envien el mismo valor.
    def self.trainer_type_id(trainer)
      return 0 unless trainer
      value = nil
      if trainer.respond_to?(:trainer_type)
        value = trainer.trainer_type
      elsif trainer.respond_to?(:trainertype)
        value = trainer.trainertype
      end
      return 0 if value.nil?
      type_number(value)
    end

    def self.type_number(value)
      return value if value.is_a?(Integer)
      text = value.to_s
      return text.to_i if text =~ /\A\d+\z/
      n = 2166136261
      text.each_byte { |byte| n = ((n ^ byte) * 16777619) & 0xFFFFFFFF }
      n & 0xFFFF
    end

    # Lo contrario en v21/v19: los datos del protagonista cuyo trainer_type
    # da ese numero, o nil. v21 usa GameData::PlayerMetadata.each; v19 usa
    # GameData::Metadata.get_player(0..7), que devuelve [trainer_type, ...].
    def self.player_metadata_for(number)
      return nil unless modern? && defined?(::GameData)
      if ::GameData.const_defined?(:PlayerMetadata)
        ::GameData::PlayerMetadata.each do |data|
          return data if type_number(data.trainer_type) == number.to_i
        end
        return nil
      end
      if ::GameData.const_defined?(:Metadata) &&
         ::GameData::Metadata.respond_to?(:get_player)
        (0..7).each do |i|
          data = nil
          begin
            data = ::GameData::Metadata.get_player(i)
          rescue Exception
            data = nil
          end
          next unless data
          type = data.respond_to?(:trainer_type) ? data.trainer_type : nil
          type = data[0] rescue nil if type.nil? && data.respond_to?(:[])
          next if type.nil?
          if type_number(type) == number.to_i
            charset = nil
            charset = data[1] rescue nil if data.respond_to?(:[])
            charset = data.walk_charset if charset.nil? && data.respond_to?(:walk_charset)
            return PlayerMetadata.new(type, charset)
          end
        end
      end
      nil
    rescue Exception
      nil
    end

    def self.gender(trainer)
      return 0 unless trainer && trainer.respond_to?(:gender)
      value = trainer.gender
      value.is_a?(Integer) ? value : 0
    end

    # En v16 las funciones de mensaje estan en Kernel; en v21 son metodos
    # privados de Object (def de primer nivel). Un unico punto de llamada evita
    # if/else repartidos por el menu, el trade y la pantalla Online.
    def self.call(method, *args, &block)
      return Kernel.send(method, *args, &block) if Kernel.respond_to?(method)
      return send(method, *args, &block) if respond_to?(method, true)
      return nil
    end

    def self.party(trainer)
      return nil unless trainer
      return trainer.party if trainer.respond_to?(:party)
      nil
    end

    # v16-v19 usan PokeBattle_Battle (clase del motor viejo). v21 se adapta con
    # battle_anil.rb a Battle / Battle::Battler.
    def self.battle_supported?
      return true if !modern?
      return true if v21? && defined?(P2P::AnilBattle)
      return true if v19? && defined?(P2P::AnilBattle)
      false
    end

    def self.trade_supported?
      true
    end

    # Solo el juego viejo (Z) tiene el evento de la recepcionista que parchea
    # npc.rb. Los demas juegos abren el menu Online con F7.
    def self.receptionist?
      !modern? && legacy_z?
    end

    # En Anil y en el resto de juegos nuevos F7 es la entrada al menu Online.
    def self.menu_key_always?
      return false if !modern? && legacy_z?
      true
    end
  end
end
