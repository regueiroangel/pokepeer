# PokePeer Online - perfil del juego anfitrion (Ruby 1.8.7 compatible).
#
# El resto del mod se comporta igual en los dos juegos que soporta:
#   * Pokemon Z v2.18 (Essentials v16, mkxp-z 1.3.0): acceso al menu Online
#     hablando con la recepcionista; F7 solo con $DEBUG (para pruebas).
#   * Pokemon Anil v4.x (Essentials v21.1, mkxp-z 2.4.2): no hay recepcionista,
#     asi que F7 abre el menu siempre. El resto de la sesion, el cifrado y el
#     enlace directo son identicos.
#
# Este archivo se carga en preload, cuando los scripts del juego todavia no se
# han ejecutado. Por eso la deteccion se hace dentro de metodos: se evalua mas
# tarde, en install/identity, cuando Settings y Essentials ya existen.
module P2P
  module Game
    LEGACY_VERSION = "2.18" unless const_defined?(:LEGACY_VERSION)
    MODERN_VERSION = "4.14" unless const_defined?(:MODERN_VERSION)

    # True cuando corremos sobre Essentials v20/v21 (Pokemon Anil). Se comprueba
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

    # Version del juego que va en el handshake. En Anil se lee de Settings para
    # no tener que tocar el codigo en cada actualizacion del fan game.
    def self.version
      if modern? && defined?(Settings) && Settings.respond_to?(:const_defined?) &&
         Settings.const_defined?(:GAME_VERSION)
        return Settings::GAME_VERSION.to_s
      end
      return MODERN_VERSION if modern?
      LEGACY_VERSION
    end

    def self.name
      return "Pokemon Anil" if modern?
      "Pokemon Z"
    end

    # En Essentials v21 la variable global del entrenador paso de $Trainer a
    # $player. El handshake mostraba "Jugador" e ID 0 si no lo adaptabamos.
    def self.trainer
      if modern? && defined?($player) && $player
        return $player
      end
      return $Trainer if defined?($Trainer) && $Trainer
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

    # Lo contrario en v21: los datos del protagonista (GameData::PlayerMetadata:
    # trainer_type, walk_charset) cuyo tipo da ese numero, o nil.
    def self.player_metadata_for(number)
      return nil unless modern? && defined?(::GameData) &&
                        ::GameData.const_defined?(:PlayerMetadata)
      ::GameData::PlayerMetadata.each do |data|
        return data if type_number(data.trainer_type) == number.to_i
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

    # v16 usa PokeBattle_Battle. En v21 battle_engine.rb se adapta con
    # battle_anil.rb a Battle / Battle::Battler. Solo se anuncia si las
    # clases del juego ya estan cargadas.
    def self.battle_supported?
      return true if !modern?
      !!(defined?(::Battle) && defined?(::Battle::Battler) &&
         defined?(P2P::AnilBattle))
    end

    def self.trade_supported?
      true
    end

    # Solo el juego viejo tiene el evento de la recepcionista que parchea npc.rb.
    def self.receptionist?
      !modern?
    end

    # En Anil no hay recepcionista: F7 es la unica entrada al menu Online.
    def self.menu_key_always?
      modern?
    end
  end
end
