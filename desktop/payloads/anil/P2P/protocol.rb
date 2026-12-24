# PokePeer Online - protocolo de sesion (Ruby 1.8.7 compatible)
# Registro de tipos y codec binario con lista blanca. Sin Marshal, sin json,
# sin gems y sin hilos. El framing es el de core.rb:
#   [4 bytes: longitud del payload + 1][1 byte: tipo][payload]
module P2P
  # Version del mod: la que ve el jugador en el menu Online y en p2p.log.
  # Cambiarla en cada release (CHANGELOG.md).
  MOD_VERSION = "0.5.0-beta.10" unless const_defined?(:MOD_VERSION)

  module Protocol
    MAX_FRAME = 1024 * 1024 unless const_defined?(:MAX_FRAME)

    # Version del protocolo de sesion (no confundir con la version del juego).
    #   1: 0.1.x a 0.2.0-beta.2
    #   2: HELLO/WELCOME llevan "mod" (MOD_VERSION) al final; se rechaza a
    #      quien tenga otra version con un mensaje que muestra las dos.
    VERSION = 2
    GAME_VERSION = "2.18"

    # Tipos implementados en esta fase.
    HELLO   = 1
    WELCOME = 2
    REJECT  = 3
    PING    = 90
    PONG    = 91

    # Reservados para fases posteriores: solo constantes, sin codec ni manejo.
    POS              = 10
    CHAT             = 11
    TRADE_OFFER      = 20
    TRADE_ACCEPT     = 21
    TRADE_CANCEL     = 22
    TRADE_COMMIT     = 23
    BATTLE_CHALLENGE = 30
    BATTLE_ACCEPT    = 31
    BATTLE_SEED      = 32
    BATTLE_CHOICE    = 33
    BATTLE_HASH      = 34
    BATTLE_END       = 35

    # Base comun (40-49): datos grandes por trozos sobre la sesion. El enlace
    # directo no admite frames de mas de 1.100 B (Link::MAX_FRAME), asi que
    # Session#send_bulk parte el blob en BULK_DATA y el otro lado lo
    # reensambla. Rangos: intercambio 20-29, combate 30-39, base 40-49.
    BULK_DATA        = 40
    BULK_ABORT       = 41

    NAMES = {
      HELLO => "HELLO", WELCOME => "WELCOME", REJECT => "REJECT",
      POS => "POS", CHAT => "CHAT",
      TRADE_OFFER => "TRADE_OFFER", TRADE_ACCEPT => "TRADE_ACCEPT",
      TRADE_CANCEL => "TRADE_CANCEL", TRADE_COMMIT => "TRADE_COMMIT",
      BATTLE_CHALLENGE => "BATTLE_CHALLENGE", BATTLE_ACCEPT => "BATTLE_ACCEPT",
      BATTLE_SEED => "BATTLE_SEED", BATTLE_CHOICE => "BATTLE_CHOICE",
      BATTLE_HASH => "BATTLE_HASH", BATTLE_END => "BATTLE_END",
      BULK_DATA => "BULK_DATA", BULK_ABORT => "BULK_ABORT",
      PING => "PING", PONG => "PONG"
    }

    # Esquemas de los unicos mensajes que se saben codificar y decodificar.
    # :i = entero decimal, :s = texto (bytes UTF-8 del juego).
    SCHEMAS = {
      HELLO => [["protocol", :i], ["game", :s], ["hash", :s], ["name", :s],
                ["trainer_id", :i], ["trainertype", :i], ["gender", :i],
                ["mod", :s]],
      WELCOME => [["protocol", :i], ["game", :s], ["hash", :s], ["name", :s],
                  ["trainer_id", :i], ["trainertype", :i], ["gender", :i],
                  ["mod", :s]],
      REJECT => [["reason", :s], ["protocol", :i], ["game", :s]],
      PING => [["seq", :i], ["time", :i]],
      PONG => [["seq", :i], ["time", :i]],
      # Un trozo de un blob: id de la transferencia, tipo (kind) del blob ya
      # reensamblado, tamano total, posicion de este trozo y sus bytes. :s
      # lleva bytes tal cual (longitud de 2 bytes delante), tambien binarios.
      BULK_DATA => [["id", :i], ["kind", :i], ["total", :i], ["offset", :i],
                    ["data", :s]],
      BULK_ABORT => [["id", :i], ["reason", :s]]
    }

    # Campos finales que pueden faltar: un HELLO del protocolo 1 no trae
    # "mod". Asi se decodifica igual y se rechaza por version con un mensaje
    # claro, en vez de "payload corto".
    OPTIONAL_TAIL = { HELLO => ["mod"], WELCOME => ["mod"] }

    # Lista blanca: cualquier otro tipo se descarta antes de tocar el payload.
    ALLOWED = [HELLO, WELCOME, REJECT, PING, PONG, BULK_DATA, BULK_ABORT]

    # Tipos que maneja la propia sesion: nadie puede registrarlos encima.
    CORE_TYPES = [HELLO, WELCOME, REJECT, PING, PONG, BULK_DATA, BULK_ABORT]

    # Tipos de las funciones de juego (intercambio, combate...). Cada una
    # registra los suyos con Protocol.register al cargarse, en su propio
    # archivo, sin tocar este. Session los deja en su buzon (Session#take).
    #   * con esquema: mensaje pequeno -> Session#send_message, llega un Hash.
    #   * sin esquema (nil): blob -> Session#send_bulk, llega un String.
    APP_TYPES = [] unless const_defined?(:APP_TYPES)
    APP_RANGE = 10..39

    DEFAULT_IDENTITY = {
      "protocol" => VERSION,
      "game" => GAME_VERSION,
      "hash" => "dev",
      "name" => "Jugador",
      "trainer_id" => 0,
      "trainertype" => 0,
      "gender" => 0,
      "mod" => MOD_VERSION
    }

    # Fuerza bytes en Ruby >= 1.9; en Ruby 1.8.7 es un simple dup.
    def self.binary(str)
      s = str.to_s.dup
      s.force_encoding("ASCII-8BIT") if s.respond_to?(:force_encoding)
      s
    end

    # En Ruby 1.8.7 size ya cuenta bytes; en 1.9+ hay que pedir bytesize.
    unless respond_to?(:bytesize)
      def self.bytesize(str)
        return str.bytesize if str.respond_to?(:bytesize)
        str.size
      end
    end

    # Estas tres funciones de framing tambien estan en core.rb. Se definen
    # aqui solo si protocol.rb se carga sin core.rb (por ejemplo en tests).
    unless respond_to?(:encode)
      def self.encode(type, payload = "")
        payload = binary(payload)
        [Protocol.bytesize(payload) + 1].pack("N") + [type & 0xFF].pack("C") + payload
      end
    end

    unless respond_to?(:split_frames)
      def self.split_frames(buffer)
        buffer = binary(buffer)
        frames = []
        loop do
          break if buffer.size < 4
          length = buffer[0, 4].unpack("N")[0]
          raise Error, "frame invalido" if length < 1 || length > MAX_FRAME
          break if buffer.size < 4 + length
          frames << buffer[0, 4 + length]
          buffer = buffer[(4 + length)..-1] || ""
        end
        return [frames, buffer]
      end
    end

    unless respond_to?(:parse)
      def self.parse(buffer)
        frames, rest = split_frames(buffer)
        messages = []
        frames.each do |frame|
          length = frame[0, 4].unpack("N")[0]
          messages << [frame[4, 1].unpack("C")[0], frame[5, length - 1] || ""]
        end
        return [messages, rest]
      end
    end

    def self.name_for(type)
      NAMES[type] || "TYPE_#{type.to_i}"
    end

    def self.allowed?(type)
      ALLOWED.include?(type.to_i)
    end

    def self.implemented?(type)
      allowed?(type) && !SCHEMAS[type.to_i].nil?
    end

    def self.schema(type)
      SCHEMAS[type.to_i]
    end

    def self.normalize_identity(values)
      result = {}
      DEFAULT_IDENTITY.each { |key, value| result[key] = value }
      (values || {}).each do |key, value|
        field = key.to_s
        result[field] = value if result.has_key?(field)
      end
      result
    end

    # Registra un tipo de una funcion de juego (ver APP_TYPES). Lo llama cada
    # funcion en su archivo: Protocol.register(TRADE_ACCEPT, "TRADE_ACCEPT",
    # [["trade", :s], ...]) o, para un blob, con schema nil. Volver a
    # registrar el mismo tipo lo sustituye (load repetido del archivo).
    def self.register(type, name, schema = nil)
      type = type.to_i
      if CORE_TYPES.include?(type) || !APP_RANGE.include?(type)
        raise Error, "tipo #{type} no registrable (funciones: #{APP_RANGE.first}-#{APP_RANGE.last})"
      end
      NAMES[type] = name.to_s
      if schema
        SCHEMAS[type] = schema
      else
        SCHEMAS.delete(type)
      end
      ALLOWED << type unless ALLOWED.include?(type)
      APP_TYPES << type unless APP_TYPES.include?(type)
      type
    end

    # Tipo registrado por una funcion de juego.
    def self.app_type?(type)
      APP_TYPES.include?(type.to_i)
    end

    # Tipo registrado sin esquema: solo viaja como blob por send_bulk.
    def self.bulk_type?(type)
      app_type?(type) && SCHEMAS[type.to_i].nil?
    end

    # Campos con longitud delante (2 bytes) en el orden del esquema. Es el
    # mismo formato de siempre de los mensajes; se expone para que una
    # funcion lo use tambien dentro de un blob (p. ej. la oferta de
    # intercambio: varios campos y el Pokemon codificado).
    def self.pack_fields(schema, values)
      payload = binary("")
      schema.each do |name, kind|
        value = values[name]
        value = values[name.to_sym] if value.nil?
        text = (kind == :i) ? value.to_i.to_s : value.to_s
        size = bytesize(text)
        raise Error, "campo #{name} demasiado largo" if size > 65535
        payload << [size].pack("n") << binary(text)
      end
      payload
    end

    def self.unpack_fields(schema, payload, optional = [])
      payload = binary(payload)
      values = {}
      pos = 0
      schema.each do |name, kind|
        if pos == payload.size && optional.include?(name)
          values[name] = (kind == :i) ? 0 : ""
          next
        end
        raise Error, "payload corto en #{name}" if pos + 2 > payload.size
        length = payload[pos, 2].unpack("n")[0]
        pos += 2
        raise Error, "payload corto en #{name}" if pos + length > payload.size
        text = payload[pos, length]
        pos += length
        values[name] = (kind == :i) ? text.to_i : text
      end
      raise Error, "payload sobrante" if pos != payload.size
      values
    end

    def self.encode_message(type, values)
      raise Error, "tipo fuera de lista blanca: #{name_for(type)}" unless allowed?(type)
      schema = schema(type)
      raise Error, "sin esquema para #{name_for(type)}" unless schema
      encode(type, pack_fields(schema, values))
    end

    def self.decode_message(type, payload)
      raise Error, "tipo fuera de lista blanca: #{name_for(type)}" unless allowed?(type)
      schema = schema(type)
      raise Error, "sin esquema para #{name_for(type)}" unless schema
      unpack_fields(schema, payload, OPTIONAL_TAIL[type.to_i] || [])
    end

    def self.decode_frame(frame)
      messages, rest = parse(frame)
      raise Error, "frame incompleto" if messages.empty? || !rest.empty?
      type, payload = messages[0]
      return [type, decode_message(type, payload)]
    end
  end
end
