# PokePeer Online - combate link: red, PRNG y hash (Ruby 1.8.7 compatible)
# Logica pura: no referencia clases RGSS ni de Essentials, se prueba fuera
# del juego. La parte que toca PokeBattle_Battle esta en battle_engine.rb.
#
# Modelo LOCKSTEP determinista (docs/combate.md):
#   * Los dos juegos simulan la MISMA batalla con el mismo PRNG sembrado. La
#     orientacion es canonica en los dos: el anfitrion de la sesion es el
#     indice 0 (party1, abajo) y el invitado el indice 1 (party2, arriba).
#   * Solo viajan las elecciones (BATTLE_CHOICE), una por punto de decision
#     numerado igual en los dos lados (seq).
#   * Al empezar cada fase de comandos cada lado manda el hash de su estado
#     (BATTLE_HASH); si difiere, desincronizacion: se para y se registra.
#   * BATTLE_END lleva el resultado y el hash final; cada lado lo compara.
module P2P
  module Protocol
    # Blob con el equipo (sin esquema: viaja por Session#send_bulk).
    BATTLE_TEAM = 36 unless const_defined?(:BATTLE_TEAM)
    # Cancelar una eleccion ya enviada (fase de comandos, docs/combate.md
    # «Cancelar la eleccion»): ok 0 = el invitado lo pide, ok 1 = el
    # anfitrion lo acepta.
    BATTLE_CANCEL = 37 unless const_defined?(:BATTLE_CANCEL)

    # Esquemas del combate (30-39). Se registran con Protocol.register (base
    # comun) desde aqui, sin tocar protocol.rb.
    BATTLE_SCHEMAS = {
      # id: numero del reto; rules: reglas en texto "clave=valor;..."
      BATTLE_CHALLENGE => [["id", :i], ["format", :s], ["rules", :s],
                           ["nonce", :i], ["mod", :s]],
      # ok: 1 acepta, 0 rechaza (reason dice por que)
      BATTLE_ACCEPT => [["id", :i], ["ok", :i], ["nonce", :i], ["reason", :s]],
      # Cada lado lo manda al tener los dos equipos: semilla y hash de cada
      # equipo tal y como los ve. Deben coincidir.
      BATTLE_SEED => [["id", :i], ["seed", :i], ["host_team", :s],
                      ["guest_team", :s]],
      # seq: punto de decision; battler: indice canonico; kind/a/b/c: accion
      # rev: revision de la eleccion (sube cada vez que se cancela y se vuelve
      # a elegir); peer: en la del anfitrion, la revision del invitado con la
      # que se compromete el turno.
      BATTLE_CHOICE => [["id", :i], ["seq", :i], ["battler", :i], ["kind", :i],
                        ["a", :i], ["b", :i], ["c", :i], ["rev", :i], ["peer", :i]],
      BATTLE_CANCEL => [["id", :i], ["seq", :i], ["battler", :i], ["rev", :i], ["ok", :i]],
      # Hash del estado al empezar la fase de comandos del turno "turn".
      # parts: hash de cada parte (para saber cual difiere).
      BATTLE_HASH => [["id", :i], ["turn", :i], ["hash", :s], ["parts", :s]],
      BATTLE_END => [["id", :i], ["reason", :i], ["decision", :i],
                     ["hash", :s], ["text", :s]]
    } unless const_defined?(:BATTLE_SCHEMAS)

    BATTLE_SCHEMAS.keys.sort.each do |type|
      name = type == BATTLE_CANCEL ? "BATTLE_CANCEL" : "BATTLE_#{type}"
      register(type, NAMES[type] || name, BATTLE_SCHEMAS[type])
    end
    register(BATTLE_TEAM, "BATTLE_TEAM", nil)

    # Todo lo que el combate saca del buzon de la sesion (Session#take).
    BATTLE_TYPES = (BATTLE_SCHEMAS.keys + [BATTLE_TEAM]).sort unless const_defined?(:BATTLE_TYPES)
  end

  # PRNG propio del combate: xorshift32 (Marsaglia). Mismo resultado en
  # Ruby 1.8.7 de 32 bits (con Bignum) y en cualquier otro Ruby: todo son
  # enteros con mascara de 32 bits. No comparte estado con Kernel#rand, asi
  # que ni las animaciones, ni el mapa, ni la red lo pueden mover.
  class BattleRng
    MASK = 0xFFFFFFFF

    class << self
      # PRNG del combate link en curso, o nil. Lo consultan los rand(...)
      # sueltos del codigo de batalla (ver battle_engine.rb).
      attr_accessor :current
    end

    attr_reader :state, :count

    # Array#sample y Array#shuffle no pasan por rand: usan el generador
    # global de Ruby, distinto en cada juego. Dentro del bloque, ese generador
    # sale de una tirada compartida; al acabar vuelve a ser imprevisible.
    def seed_global
      ::Kernel.srand(next32)
      yield
    ensure
      ::Kernel.srand
    end

    def initialize(seed)
      value = seed.to_i & MASK
      value = 0x9E3779B9 if value == 0
      @state = value
      @count = 0
    end

    def next32
      x = @state
      x ^= (x << 13) & MASK
      x ^= x >> 17
      x ^= (x << 5) & MASK
      @state = x
      @count += 1
      x
    end

    # Misma firma que el rand global del juego, que 207 - Menu Mejorado.rb:1104
    # redefine como rand(a = nil, b = nil): rango, entero, (a, b) o nada.
    # Con 0 o nil devuelve un Float en [0, 1), como Kernel#rand.
    def rand(max = nil, upper = nil)
      if max.is_a?(Range)
        low = max.first.to_i
        high = max.last.to_i
        high -= 1 if max.exclude_end?
        return low if high < low
        return low + int(high - low + 1)
      end
      if max.is_a?(Numeric) && upper.is_a?(Numeric)
        return max.to_i + int(upper.to_i - max.to_i)
      end
      return rand(upper) if max.nil? && upper
      return float if max.nil?
      limit = max.to_i.abs
      return float if limit == 0
      int(limit)
    end

    def int(limit)
      return 0 if limit <= 0
      next32 % limit
    end

    def float
      next32 / 4294967296.0
    end
  end

  # Hash del estado del combate. Lee el objeto batalla por sus metodos
  # publicos (o variables de instancia si no los hay), asi vale con
  # PokeBattle_Battle del juego y con las clases falsas de los tests.
  module BattleDigest
    BATTLER_FIELDS = [:index, :pokemonIndex, :species, :form, :hp, :totalhp,
                      :status, :statusCount, :ability, :item, :type1, :type2,
                      :attack, :defense, :spatk, :spdef, :speed, :level,
                      :stages, :effects, :turncount, :lastMoveUsed,
                      :fainted,
                      # Nombres de v21 (Anil); en Z no existen y valen nil.
                      :types, :turnCount, :ability_id, :item_id,
                      :lastRegularMoveUsed] unless const_defined?(:BATTLER_FIELDS)
    POKEMON_FIELDS = [:species, :form, :level, :hp, :totalhp, :status,
                      :statusCount, :item, :ability, :ability_id,
                      :item_id] unless const_defined?(:POKEMON_FIELDS)

    # FNV-1a de 32 bits en hexadecimal (8 cifras).
    def self.fnv(text)
      value = 2166136261
      P2P::Protocol.binary(text).each_byte do |byte|
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
      end
      sprintf("%08x", value)
    end

    def self.read(object, name)
      return nil if object.nil?
      if object.respond_to?(name)
        return object.send(name)
      end
      ivar = "@#{name}"
      if object.instance_variables.map { |v| v.to_s }.include?(ivar)
        return object.instance_variable_get(ivar)
      end
      nil
    rescue Exception => error
      "!#{error.class}"
    end

    # Texto estable de un valor: sin object_id ni direcciones de memoria.
    def self.dump(value, depth = 0)
      return "~" if depth > 4
      case value
      when nil then "n"
      when true then "t"
      when false then "f"
      when Integer then value.to_s
      when Float then sprintf("%.6f", value)
      when String then "s" + value.size.to_s + ":" + value
      when Symbol then ":" + value.to_s
      when Array then "[" + value.map { |v| dump(v, depth + 1) }.join(",") + "]"
      when Hash
        # v21 guarda asi las etapas y otros datos. Ordenado por el texto de la
        # clave: el orden de insercion no es parte del estado.
        pairs = value.map { |k, v| dump(k, depth + 1) + "=" + dump(v, depth + 1) }
        "{" + pairs.sort.join(",") + "}"
      else
        # Objetos del juego: un dato estable, nunca Object#id (en Ruby 1.8.7
        # todo objeto responde a id y devuelve su object_id, distinto en
        # cada maquina).
        name = value.class.to_s
        if name =~ /Move/ && value.class.method_defined?(:id)
          return name + "#" + read(value, :id).to_s
        elsif name =~ /Battler/
          return name + "#" + read(value, :index).to_s
        elsif value.class.method_defined?(:species)
          return name + "#" + read(value, :species).to_s
        elsif name =~ /\AGameData::/
          return name + "#" + read(value, :id).to_s
        end
        name
      end
    end

    def self.moves_of(object)
      moves = read(object, :moves)
      return "n" unless moves.is_a?(Array)
      moves.map { |m| m ? "#{read(m, :id)}/#{read(m, :pp)}" : "n" }.join(",")
    end

    def self.battler(b)
      return "n" if b.nil?
      fields = BATTLER_FIELDS.map { |name| dump(read(b, name)) }
      fields.join(";") + ";m=" + moves_of(b)
    end

    def self.pokemon(p)
      return "n" if p.nil?
      POKEMON_FIELDS.map { |name| dump(read(p, name)) }.join(";") + ";m=" + moves_of(p)
    end

    # [[nombre, texto], ...] en orden fijo.
    def self.parts(battle, rng = nil)
      list = []
      rng ||= read(battle, :p2p_rng)
      list << ["rng", rng ? "#{rng.state}/#{rng.count}" : "n"]
      field = read(battle, :field)
      list << ["campo", [read(battle, :weather), read(battle, :weatherduration),
                         read(battle, :turncount), read(battle, :decision),
                         read(field, :effects),
                         read(field, :weather), read(field, :weatherDuration),
                         read(field, :terrain), read(field, :terrainDuration),
                         read(battle, :turnCount)].map { |v| dump(v) }.join(";")]
      sides = read(battle, :sides) || []
      [0, 1].each do |i|
        list << ["lado#{i}", dump(read(sides[i], :effects))]
      end
      battlers = read(battle, :battlers) || []
      # Efectos por posicion de v21 (Deseo, Premonicion...).
      positions = read(battle, :positions)
      if positions.is_a?(Array)
        list << ["pos", positions.map { |pos| dump(read(pos, :effects)) }.join("|")]
      end
      (0...4).each do |i|
        list << ["b#{i}", battler(battlers[i])]
      end
      [:party1, :party2].each do |name|
        party = read(battle, name) || []
        list << [name.to_s, party.map { |p| pokemon(p) }.join("|")]
      end
      list
    end

    # [hash total, "nombre=hash,..." por parte, partes en claro]
    def self.compute(battle, rng = nil)
      list = parts(battle, rng)
      total = fnv(list.map { |name, text| name + "=" + text }.join("\n"))
      summary = list.map { |name, text| name + "=" + fnv(text) }.join(",")
      [total, summary, list]
    end

    # Nombres de las partes cuyo hash difiere entre dos resumenes.
    def self.diff(summary_a, summary_b)
      a = {}
      summary_a.to_s.split(",").each { |kv| k, v = kv.split("="); a[k] = v }
      b = {}
      summary_b.to_s.split(",").each { |kv| k, v = kv.split("="); b[k] = v }
      (a.keys | b.keys).select { |k| a[k] != b[k] }.sort
    end
  end

  # Equipo del combate: lista de Pokemon codificados con P2P::PokemonCodec
  # (lo aporta la base comun, feat/base-pokemon-red). Aqui solo se agrupan:
  #   "PPTEAM1" + [n: 1 byte] + n * ([longitud: 4 bytes][bytes])
  # El codec se inyecta para poder probar con un doble.
  module BattleTeam
    MAGIC = "PPTEAM1" unless const_defined?(:MAGIC)
    MAX_POKEMON = 6 unless const_defined?(:MAX_POKEMON)
    MAX_ONE = 16 * 1024 unless const_defined?(:MAX_ONE)

    def self.codec
      return P2P::PokemonCodec if defined?(P2P::PokemonCodec)
      raise P2P::Error, "falta la base comun (P2P::PokemonCodec): no se " +
                        "puede mandar el equipo"
    end

    def self.available?
      defined?(P2P::PokemonCodec) ? true : false
    end

    # Pokemon que pueden combatir: sin huevos y como mucho 6.
    def self.eligible(party)
      list = (party || []).compact.reject do |p|
        (p.respond_to?(:isEgg?) && p.isEgg?) || (p.respond_to?(:egg?) && p.egg?)
      end
      list[0, MAX_POKEMON]
    end

    def self.encode(party, codec = nil)
      codec ||= self.codec
      list = eligible(party)
      raise P2P::Error, "no tienes ningun Pokemon que pueda combatir" if list.empty?
      blob = P2P::Protocol.binary(MAGIC) + [list.size].pack("C")
      list.each do |pkmn|
        data = P2P::Protocol.binary(codec.encode(pkmn))
        raise P2P::Error, "Pokemon codificado demasiado grande" if data.size > MAX_ONE
        blob << [data.size].pack("N") << data
      end
      blob
    end

    # Devuelve los Pokemon ya decodificados (y validados por el codec).
    def self.decode(blob, codec = nil)
      codec ||= self.codec
      blob = P2P::Protocol.binary(blob)
      raise P2P::Error, "equipo sin cabecera" unless blob[0, MAGIC.size] == MAGIC
      pos = MAGIC.size
      raise P2P::Error, "equipo corto" if pos + 1 > blob.size
      count = blob[pos, 1].unpack("C")[0]
      pos += 1
      raise P2P::Error, "equipo con #{count} Pokemon" if count < 1 || count > MAX_POKEMON
      list = []
      count.times do
        raise P2P::Error, "equipo corto" if pos + 4 > blob.size
        size = blob[pos, 4].unpack("N")[0]
        pos += 4
        raise P2P::Error, "Pokemon de tamano invalido" if size < 1 || size > MAX_ONE
        raise P2P::Error, "equipo corto" if pos + size > blob.size
        list << codec.decode(blob[pos, size])
        pos += size
      end
      raise P2P::Error, "equipo con datos sobrantes" if pos != blob.size
      list
    end
  end

  # Reloj de una eleccion del combate (docs/combate.md, «Temporizador»).
  # Logica pura. El motor (battle_engine.rb) crea uno al empezar cada punto
  # de decision (fase de comandos, sustituto tras debilitarse, cambio a mitad
  # de turno) y lo avanza en sus esperas; el HUD (battle_hud.rb) lo avanza y
  # lo ensena en cada frame, tambien dentro de los menus del juego.
  #
  #   * Cuenta `limit` segundos desde que empieza la eleccion, para los dos
  #     igual: mientras eliges y mientras esperas al otro. Cancelar la
  #     eleccion no lo reinicia.
  #   * Mientras la conexion esta en pausa (reconectando) no corre.
  #   * Con `ready` (fase de comandos) no empieza hasta que el otro juego
  #     llega al mismo punto (ready devuelve cuando llego, o nil), como mucho
  #     `hold_max` segundos: asi los dos relojes van a la par aunque uno tarde
  #     mas en ver las animaciones.
  #   * Al acabarse no hace nada por si mismo: el motor pregunta a quien
  #     espera si sigue esperando (como antes) y `restart` da otra vuelta.
  #
  # No es estado de la simulacion: no lo lee el hash (BattleDigest) ni toca
  # el PRNG del combate.
  class TurnClock
    attr_reader :limit, :warn, :critical, :elapsed
    # :choosing (eligiendo) o :waiting (esperando al otro); solo informativo.
    attr_accessor :mode

    def initialize(limit, warn, critical, now, opts = {})
      @limit = limit.to_f
      @warn = warn.to_f
      @critical = critical.to_f
      @ready = opts[:ready]
      @hold_max = opts[:hold_max].to_f
      @last = now.to_f
      @held = @ready ? true : false
      @held_for = 0.0
      @elapsed = 0.0
      @paused = false
      @mode = :choosing
    end

    # Avanza hasta `now`. paused: la conexion esta reconectando (ese rato no
    # cuenta, ni para el reloj ni para la espera del otro).
    def tick(now, paused = false)
      now = now.to_f
      delta = now - @last
      delta = 0.0 if delta < 0
      previous = @last
      @last = now if now > @last
      @paused = paused ? true : false
      if @held
        ready_at = nil
        begin
          ready_at = @ready.call
        rescue Exception
          ready_at = nil
        end
        if ready_at
          # Cuenta desde que estan los dos, nunca desde antes de esta eleccion.
          @held = false
          from = [ready_at.to_f, previous].max
          delta = from < now ? now - from : 0.0
        else
          @held_for += delta unless @paused
          return self if @held_for < @hold_max
          # El otro no llega: el reloj empieza igualmente.
          @held = false
          delta = @held_for - @hold_max
        end
      end
      @elapsed += delta unless @paused
      self
    end

    # Esperando a que el otro llegue a esta eleccion (aun no cuenta).
    def held?
      @held
    end

    # La conexion estaba en pausa en el ultimo tick.
    def paused?
      @paused
    end

    def remaining
      left = @limit - @elapsed
      left > 0 ? left : 0.0
    end

    # Segundos que se ensenan (redondeo hacia arriba: 2:00 el primer segundo).
    def seconds_left
      remaining.ceil.to_i
    end

    def expired?
      !@held && @elapsed >= @limit
    end

    def fraction
      @limit > 0 ? remaining / @limit : 0.0
    end

    # :paused, :held, :expired, :critical, :warn o :normal.
    def phase
      return :paused if @paused
      return :held if @held
      return :expired if expired?
      return :critical if remaining <= @critical
      return :warn if @elapsed >= @warn
      :normal
    end

    # Otra vuelta completa (quien espera eligio «Seguir esperando»).
    def restart(now)
      @elapsed = 0.0
      @held = false
      @last = now.to_f
      self
    end

    def text
      TurnClock.format(seconds_left)
    end

    # "m:ss"
    def self.format(seconds)
      s = seconds.to_i
      s = 0 if s < 0
      sprintf("%d:%02d", s / 60, s % 60)
    end
  end

  # Controlador de un combate con el otro jugador: reto, aceptacion,
  # intercambio de equipos y semilla, y durante el combate elecciones,
  # hashes y final. No dibuja nada: el menu y battle_engine.rb lo consultan.
  #
  # Estados: :idle, :challenging (reto enviado), :incoming (reto recibido),
  # :exchanging (equipos y semilla), :ready (todo listo, falta abrir la
  # batalla), :battling, :over (termino; result dice como).
  class BattleLink
    FORMAT = "singles" unless const_defined?(:FORMAT)
    # La regla "level" (Fase 4, docs/combate.md): 0 = como estan, o 50/100
    # (todos al mismo nivel). 0 no viaja: las reglas quedan igual que en la
    # beta 0.3.0-beta.2 y son compatibles en los dos sentidos.
    LEVEL_VALUES = [50, 100] unless const_defined?(:LEVEL_VALUES)
    RULES = "heal=1;items=0;mega=1" unless const_defined?(:RULES)
    REQUIRED_RULES = { "heal" => "1", "items" => "0", "mega" => "1" } unless const_defined?(:REQUIRED_RULES)
    # Modo aleatorio (docs/combate.md, «Modo aleatorio»): "team=random" en
    # las reglas. Al aceptar, los dos juegos pasan a :generating y cada uno
    # genera LOS DOS equipos con la semilla del combate (random_team.rb,
    # build_pair); no viaja ningun equipo, solo el hash de cada uno en
    # BATTLE_SEED. Siempre a nivel 50: el reto lleva level=50 y la simulacion
    # ajusta las copias como en «Todos a nivel 50».
    TEAM_RANDOM = "random" unless const_defined?(:TEAM_RANDOM)
    RANDOM_LEVEL = 50 unless const_defined?(:RANDOM_LEVEL)

    # Lee la cadena de reglas "clave=valor;..." del reto. Devuelve un Hash con
    # "level" como entero (0, 50 o 100) y "random" (true/false), o nil si no
    # se entiende (reglas de otra version del mod). Un reto sin "level" vale
    # 0 (como estan), igual que la beta 0.3.0-beta.2; sin "team", el equipo
    # de cada uno.
    def self.parse_rules(text)
      rules = {}
      text.to_s.split(";").each do |par|
        key, value = par.split("=", 2)
        return nil if key.nil? || key.empty? || value.nil?
        rules[key] = value
      end
      REQUIRED_RULES.each do |key, expected|
        return nil unless rules[key] == expected
      end
      level = rules["level"].to_s
      if level.empty? || level == "0"
        rules["level"] = 0
      else
        return nil unless LEVEL_VALUES.include?(level.to_i) && level.to_i.to_s == level
        rules["level"] = level.to_i
      end
      team = rules["team"]
      if team.nil?
        rules["random"] = false
      elsif team == TEAM_RANDOM && rules["level"] == RANDOM_LEVEL
        rules["random"] = true
      else
        return nil
      end
      rules
    end

    # Reglas del reto en texto, tal y como viajan.
    def self.rules_text(level, random = false)
      return "#{RULES};level=#{RANDOM_LEVEL};team=#{TEAM_RANDOM}" if random
      level.to_i > 0 ? "#{RULES};level=#{level.to_i}" : RULES
    end

    # Como se describe la regla en el log y en los avisos.
    def self.rules_label(level, random = false)
      return "aleatorio, nivel #{RANDOM_LEVEL}" if random
      level.to_i > 0 ? "todos a nivel #{level.to_i}" : ""
    end

    # Ajusta el nivel de una COPIA del equipo para la simulacion (regla
    # "todos al mismo nivel"). Nunca toca la partida de nadie: la batalla usa
    # copias decodificadas del blob (BattleGame.run). En el juego, level= (123
    # - PokeBattle_Pokemon.rb:762) recalcula la experiencia y calcStats
    # (123:851) las estadisticas; con los PS ya curados quedan llenos.
    def self.scale_party(party, level)
      return party unless level.is_a?(Integer) && level > 0
      party.each do |pkmn|
        next unless pkmn
        pkmn.level = level
        # v21 (Anil) lo llama calc_stats: sin esto el nivel cambiaba pero las
        # estadisticas seguian siendo las del nivel original.
        if pkmn.respond_to?(:calc_stats)
          pkmn.calc_stats
        elsif pkmn.respond_to?(:calcStats)
          pkmn.calcStats
        end
      end
      party
    end


    # Tiempos (segundos). La espera del turno no cuenta mientras el enlace
    # esta reconectando.
    CHALLENGE_TIMEOUT = 60.0 unless const_defined?(:CHALLENGE_TIMEOUT)
    EXCHANGE_TIMEOUT = 45.0 unless const_defined?(:EXCHANGE_TIMEOUT)
    # Reloj de cada eleccion (P2P::TurnClock, docs/combate.md «Temporizador»):
    # TURN_LIMIT segundos desde que empieza la eleccion; a los TURN_WARN se
    # avisa (amarillo) y en los ultimos TURN_CRITICAL parpadea en rojo. Si se
    # acaba mientras esperas al otro, se pregunta si seguir esperando.
    TURN_LIMIT = 120.0 unless const_defined?(:TURN_LIMIT)
    TURN_WARN = 60.0 unless const_defined?(:TURN_WARN)
    TURN_CRITICAL = 10.0 unless const_defined?(:TURN_CRITICAL)
    # En la fase de comandos el reloj espera, como mucho esto, a que el otro
    # juego llegue al mismo turno (su BATTLE_HASH de ese turno).
    TURN_SYNC_MAX = 30.0 unless const_defined?(:TURN_SYNC_MAX)
    END_WAIT = 15.0 unless const_defined?(:END_WAIT)

    # BATTLE_CHOICE kind
    NONE = 0 unless const_defined?(:NONE)
    MOVE = 1 unless const_defined?(:MOVE)
    SWITCH = 2 unless const_defined?(:SWITCH)
    AUTO = 3 unless const_defined?(:AUTO)

    # BATTLE_END reason
    FINISHED = 1 unless const_defined?(:FINISHED)
    FORFEIT = 2 unless const_defined?(:FORFEIT)
    DESYNC = 3 unless const_defined?(:DESYNC)
    TIMEOUT = 4 unless const_defined?(:TIMEOUT)
    CANCEL = 5 unless const_defined?(:CANCEL)
    ERROR = 6 unless const_defined?(:ERROR)
    LOST = 7 unless const_defined?(:LOST)   # solo local: conexion perdida
    REASONS = { FINISHED => "terminado", FORFEIT => "rendicion",
                DESYNC => "desincronizacion", TIMEOUT => "sin respuesta",
                CANCEL => "cancelado", ERROR => "error",
                LOST => "conexion perdida" } unless const_defined?(:REASONS)

    attr_reader :state, :battle_id, :session, :result, :seed, :remote_end,
                :desync, :incoming_info, :local_hashes, :remote_hashes, :codec
    # proc { } -> blob del equipo local (por defecto el de $Trainer).
    attr_accessor :team_provider

    def initialize(session, opts = {})
      @session = session
      @log = opts[:log]
      @clock = opts[:clock] || proc { Time.now.to_f }
      @nonce_source = opts[:nonce] || proc { P2P::BattleLink.random_nonce }
      @team_provider = opts[:team_provider]
      # Codec de los Pokemon (P2P::PokemonCodec de la base; un doble en tests).
      @codec = opts[:codec]
      reset(:idle)
    end

    def self.random_nonce
      bytes = P2P::Crypto.random_bytes(4) if defined?(P2P::Crypto) && P2P::Crypto.respond_to?(:random_bytes)
      value = bytes ? bytes.unpack("N")[0] : Kernel.rand(0x7FFFFFFF)
      (value & 0x7FFFFFFF) | 1
    rescue Exception
      Kernel.rand(0x7FFFFFFF) | 1
    end

    # --- Conexion ----------------------------------------------------------

    # Saca del buzon de la sesion (Session#take, base comun) los mensajes
    # del combate y los atiende en orden de llegada. Lo llama update (cada
    # frame, desde Runtime#update) y las esperas del motor.
    def poll_inbox
      return 0 unless @session && @session.respond_to?(:take)
      entries = @session.take(Protocol::BATTLE_TYPES)
      entries.each do |type, payload|
        begin
          if type == Protocol::BATTLE_TEAM
            on_team(payload)
          else
            on_message(type, payload)
          end
        rescue Exception => error
          log("error atendiendo #{Protocol.name_for(type)}: #{error.class}: #{error.message}")
        end
      end
      entries.size
    end

    def role
      r = @session.respond_to?(:role) ? @session.role : :host
      r == :guest ? :guest : :host
    end

    # Indice canonico propio: anfitrion 0 (abajo), invitado 1 (arriba).
    def local_index
      role == :host ? 0 : 1
    end

    def peer_name
      peer = @session.respond_to?(:peer) ? @session.peer : nil
      name = peer ? peer["name"].to_s : ""
      name.empty? ? "el otro jugador" : name
    end

    # Dueno del equipo de un lado (:host / :guest) tal como lo ven los dos
    # juegos: nombre e ID de entrenador que cada uno mando en el saludo.
    def owner_info(side)
      info = nil
      if side == role
        info = @session.respond_to?(:identity) ? @session.identity : nil
      else
        info = @session.respond_to?(:peer) ? @session.peer : nil
      end
      info ||= {}
      name = info["name"].to_s
      name = side == :host ? "Anfitrion" : "Invitado" if name.empty?
      { :name => name, :id => info["trainer_id"].to_i & 0xFFFFFFFF }
    end

    # :ok, :paused (reconectando) o :lost
    def connection
      return :lost unless @session
      return :paused if @session.respond_to?(:paused?) && @session.paused?
      return :ok if @session.respond_to?(:connected?) ? @session.connected? : true
      :lost
    end

    def busy?
      ![:idle, :over].include?(@state)
    end

    def incoming?
      @state == :incoming
    end

    def ready?
      @state == :ready
    end

    def battling?
      @state == :battling
    end

    # ¿El reto en curso es del modo aleatorio (team=random)?
    def random?
      @random ? true : false
    end

    # En Z los dos juegos generan los dos equipos con la misma semilla. En
    # Anil cada juego saca el de su jugador (random_anil.rb) y se mandan como
    # en un combate normal. El reto dice en los dos casos team=random.
    def shared_random?
      return false unless random?
      !(defined?(P2P::AnilRandom) && P2P::AnilRandom.available?)
    end

    # Reto aleatorio aceptado: hay que generar los dos equipos
    # (BattleGame.generate_random_teams) y darlos con provide_random_teams!.
    def generating?
      @state == :generating
    end

    # Lo que necesita el generador, igual en los dos juegos: la semilla de
    # los equipos (sale de la del combate, que sale de los dos nonces) y el
    # dueno de cada equipo (nombre e ID del saludo de cada jugador).
    def random_setup
      return nil unless @state == :generating
      @seed ||= compute_seed
      { :seed => BattleLink.team_seed(@seed),
        :host => owner_info(:host), :guest => owner_info(:guest),
        :battle_id => @battle_id }
    end

    # Semilla de los equipos aleatorios: otra rama de la del combate, para
    # que generar no comparta secuencia con el PRNG de la batalla.
    def self.team_seed(seed)
      value = BattleDigest.fnv("equipos:#{seed}").to_i(16)
      value == 0 ? 1 : value
    end

    # Los dos equipos generados aqui. Se comparan con los del otro juego por
    # el hash de BATTLE_SEED: si no salieron iguales, no se combate.
    def provide_random_teams!(host_blob, guest_blob)
      return false unless @state == :generating
      @team_local = Protocol.binary(role == :host ? host_blob : guest_blob)
      @team_remote = Protocol.binary(role == :host ? guest_blob : host_blob)
      @team_sent = true
      @state = :exchanging
      @deadline = now + EXCHANGE_TIMEOUT
      log("equipos aleatorios generados (#{@team_local.size} B / #{@team_remote.size} B); comparando")
      check_exchange
      true
    end

    def random_failed!(text)
      return false unless @state == :generating
      send_end(ERROR, 0, "", "no pudo generar los equipos aleatorios")
      finish_over(ERROR, text, false)
      true
    end

    # --- Reto ----------------------------------------------------------------

    # level: 0 (como estan), 50 o 100. opts[:random] = true: reto del modo
    # aleatorio (team=random, siempre a nivel 50); los equipos se generan al
    # aceptar, en los dos juegos a la vez.
    def challenge!(level = nil, opts = {})
      if connection != :ok
        return fail_now("no hay conexion con el otro jugador")
      end
      return fail_now("ya hay un combate en marcha") if busy?
      random = opts[:random] ? true : false
      level = random ? RANDOM_LEVEL : level.to_i
      level = 0 unless LEVEL_VALUES.include?(level)
      reset(:challenging)
      @level = level
      @random = random
      @battle_id = (@nonce_source.call.to_i & 0x3FFFFFFF) | 1
      @nonce_mine = @nonce_source.call.to_i
      @challenger = :local
      @deadline = now + CHALLENGE_TIMEOUT
      rules = BattleLink.rules_text(level, random)
      ok = transmit(Protocol::BATTLE_CHALLENGE, "format" => FORMAT, "rules" => rules,
                "nonce" => @nonce_mine, "mod" => P2P::MOD_VERSION)
      return fail_now("no se pudo enviar el reto") unless ok
      label = BattleLink.rules_label(level, random)
      log("reto #{@battle_id} enviado a #{peer_name}" + (label.empty? ? "" : " (#{label})"))
      true
    end

    # Respuesta local a un reto recibido. opts:
    #   :reason  motivo del rechazo que vera el otro (por defecto "rechazado")
    # Aceptar un reto aleatorio no manda equipo: pasa a :generating.
    def answer!(accept, opts = {})
      return false unless @state == :incoming
      if !accept
        reason = opts[:reason].to_s
        reason = "rechazado" if reason.empty?
        transmit(Protocol::BATTLE_ACCEPT, "ok" => 0, "nonce" => 0, "reason" => reason)
        log("reto #{@battle_id} rechazado" + (reason == "rechazado" ? "" : " (#{reason})"))
        finish_over(CANCEL, reason == "rechazado" ? "Has rechazado el combate." :
                            "No se acepto el combate: #{reason}.", false)
        return true
      end
      if shared_random?
        @nonce_mine = @nonce_source.call.to_i
        transmit(Protocol::BATTLE_ACCEPT, "ok" => 1, "nonce" => @nonce_mine, "reason" => "")
        log("reto #{@battle_id} aceptado; generando los equipos aleatorios")
        @state = :generating
        @deadline = now + EXCHANGE_TIMEOUT
        return true
      end
      blob = local_team
      unless blob
        transmit(Protocol::BATTLE_ACCEPT, "ok" => 0, "nonce" => 0,
             "reason" => "no puede preparar su equipo")
        return false
      end
      @nonce_mine = @nonce_source.call.to_i
      transmit(Protocol::BATTLE_ACCEPT, "ok" => 1, "nonce" => @nonce_mine, "reason" => "")
      log("reto #{@battle_id} aceptado; mandando el equipo")
      @state = :exchanging
      @deadline = now + EXCHANGE_TIMEOUT
      send_team(blob)
      true
    end

    # Cancela el reto o la preparacion (no un combate en marcha: forfeit!).
    def cancel!(text = "Combate cancelado.")
      return false unless [:challenging, :incoming, :generating, :exchanging, :ready].include?(@state)
      send_end(CANCEL, 0, "", text)
      finish_over(CANCEL, text, false)
      true
    end

    # Datos para abrir la batalla (solo en :ready).
    def setup
      return nil unless @state == :ready || @state == :battling
      { :battle_id => @battle_id, :seed => @seed, :role => role,
        :local_index => local_index, :level => @level, :random => random?,
        :host_team => team_of(:host),
        :guest_team => team_of(:guest) }
    end

    # --- Durante el combate --------------------------------------------------

    def begin!
      return false unless @state == :ready
      @state = :battling
      log("combate #{@battle_id} empieza (semilla #{@seed}, yo soy el indice #{local_index})")
      true
    end

    def send_choice(seq, battler, kind, a = 0, b = 0, c = 0, rev = 0, peer = 0)
      log("eleccion #{seq} (b#{battler}): kind=#{kind} a=#{a} b=#{b} c=#{c}" +
          (rev > 0 ? " rev=#{rev}" : "") + (peer > 0 ? " compromete rev #{peer}" : ""))
      transmit(Protocol::BATTLE_CHOICE, "seq" => seq, "battler" => battler,
           "kind" => kind, "a" => a, "b" => b, "c" => c, "rev" => rev, "peer" => peer)
    end

    # Eleccion recibida para ese punto y combatiente, o nil.
    def take_choice(seq, battler)
      @choices.delete([seq.to_i, battler.to_i])
    end

    # Sin sacarla: para ver si ya llego (y con que revision).
    def peek_choice(seq, battler)
      @choices[[seq.to_i, battler.to_i]]
    end

    # --- Cancelar la eleccion (fase de comandos) ---------------------------
    # El anfitrion arbitra: su eleccion no sale hasta que tiene la del
    # invitado, y al mandarla (con peer = revision del invitado) el turno
    # queda comprometido. El invitado pide cancelar con send_cancel; el
    # anfitrion lo acepta con accept_cancel si aun no se comprometio.

    # Invitado: pide retirar su eleccion `rev` de (seq, battler).
    def send_cancel(seq, battler, rev)
      log("pide cancelar la eleccion #{seq} (b#{battler}) rev=#{rev}")
      transmit(Protocol::BATTLE_CANCEL, "seq" => seq, "battler" => battler,
               "rev" => rev, "ok" => 0)
    end

    # Anfitrion: peticion de cancelar pendiente para (seq, battler) -> rev o nil.
    def take_cancel_request(seq, battler)
      @cancel_requests.delete([seq.to_i, battler.to_i])
    end

    # Anfitrion: retira la eleccion `rev` (y las anteriores) y lo confirma.
    def accept_cancel(seq, battler, rev)
      key = [seq.to_i, battler.to_i]
      @cancelled[key] = [@cancelled[key].to_i, rev.to_i].max
      choice = @choices[key]
      @choices.delete(key) if choice && choice[:rev].to_i <= rev.to_i
      log("acepta cancelar la eleccion #{seq} (b#{battler}) rev=#{rev}")
      transmit(Protocol::BATTLE_CANCEL, "seq" => seq, "battler" => battler,
               "rev" => rev, "ok" => 1)
    end

    # Invitado: ¿el anfitrion acepto cancelar la revision `rev`?
    def cancel_accepted?(seq, battler, rev)
      @cancel_acks[[seq.to_i, battler.to_i]].to_i >= rev.to_i && rev.to_i > 0
    end

    def pending_choices
      @choices.keys
    end

    # Momento (reloj local) en que llego el BATTLE_HASH del otro para ese
    # turno, o nil: el otro juego ya esta eligiendo ese turno. Lo usa el
    # temporizador para empezar a contar a la vez en los dos juegos aunque
    # uno vea las animaciones y el otro no (sin mensajes nuevos).
    def remote_turn_ready_at(turn)
      @remote_hash_at[turn.to_i]
    end

    # Guarda el hash local del turno, lo manda y compara si ya llego el otro.
    def send_hash(turn, hash, summary, detail = nil)
      @local_hashes[turn.to_i] = [hash.to_s, summary.to_s, detail]
      transmit(Protocol::BATTLE_HASH, "turn" => turn, "hash" => hash, "parts" => summary)
      compare_hash(turn.to_i)
    end

    def forfeit!
      send_end(FORFEIT, 0, "", "#{own_name} se ha rendido")
      finish_over(FORFEIT, "Te has rendido.", false, :lose)
    end

    # El jugador local abandona porque el otro no responde.
    def abandon!
      send_end(TIMEOUT, 0, "", "#{own_name} dejo de esperar")
      finish_over(TIMEOUT, "Combate terminado: #{peer_name} no respondia.", false)
    end

    # Para el combate por desincronizacion (detectada aqui o por el motor).
    def report_desync(text)
      send_end(DESYNC, 0, "", text)
      finish_over(DESYNC, text, false)
    end

    def report_error(text)
      send_end(ERROR, 0, "", text)
      finish_over(ERROR, text, false)
    end

    def report_lost
      finish_over(LOST, "Se perdio la conexion con #{peer_name}. El combate " +
                        "no cuenta y tu equipo esta como antes.", false)
    end

    # Fin normal: manda el resultado canonico (1 gana el anfitrion, 2 gana
    # el invitado, 5 empate) y el hash final.
    def finish!(decision, hash)
      @local_end = [decision.to_i, hash.to_s]
      send_end(FINISHED, decision, hash, "")
      log("fin local: decision #{decision}, hash #{hash}")
    end

    # Tras finish!: nil mientras no llega el del otro; :ok si coincide;
    # [:mismatch, texto] si no.
    def end_check
      return nil unless @local_end && @remote_end
      if @remote_end["reason"].to_i != FINISHED
        return [:mismatch, "el otro termino por #{REASONS[@remote_end['reason'].to_i] || '?'}"]
      end
      mine = @local_end
      if mine[0] != @remote_end["decision"].to_i || mine[1] != @remote_end["hash"].to_s
        return [:mismatch, "resultado local #{mine[0]}/#{mine[1]}, del otro " +
                           "#{@remote_end['decision']}/#{@remote_end['hash']}"]
      end
      :ok
    end

    # Cierra un combate terminado normalmente (o sin respuesta del otro).
    def close_finished(outcome, text)
      finish_over(FINISHED, text, false, outcome)
    end

    # Fin del otro lado que obliga a parar el combate ya (rendicion, desync,
    # abandono, error, cancelacion). nil si no hay.
    def remote_stop
      return nil unless @remote_end
      reason = @remote_end["reason"].to_i
      return nil if reason == FINISHED
      @remote_end
    end

    # El motor ya paro el combate por un fin remoto: queda como resultado.
    def close_remote(values = @remote_end)
      reason = values ? values["reason"].to_i : ERROR
      outcome = reason == FORFEIT ? :win : nil
      finish_over(reason, describe_remote_end(values), false, outcome)
    end

    # Texto para el jugador de un fin remoto.
    def describe_remote_end(values = @remote_end)
      return "" unless values
      reason = values["reason"].to_i
      case reason
      when FORFEIT then "#{peer_name} se ha rendido. \302\241Has ganado!"
      when DESYNC then "El combate se paro por una desincronizacion (detectada por " +
                       "#{peer_name}). No cuenta. Detalles en P2P/p2p.log."
      when TIMEOUT then "#{peer_name} dejo de esperar y termino el combate."
      when CANCEL then values["text"].to_s.empty? ? "#{peer_name} cancelo el combate." :
                       "#{peer_name}: #{values['text']}"
      when ERROR then "El combate se paro por un error en el juego de #{peer_name}" +
                      (values["text"].to_s.empty? ? "." : ": #{values['text']}")
      when FINISHED then "Combate terminado."
      else "El combate termino (#{REASONS[reason] || reason})."
      end
    end

    # El juego ya volvio al mapa: el controlador queda libre para otro reto.
    def release!
      @state = :idle if @state == :over || @state == :battling
    end

    # --- Bucle ---------------------------------------------------------------

    def update
      poll_inbox
      t = now
      if busy? && connection == :lost
        if @state == :battling
          # El motor lo vera en su espera y llamara a report_lost.
          return
        end
        finish_over(LOST, "Se perdio la conexion con #{peer_name}.", false)
        return
      end
      if connection == :paused && @deadline
        # Reconectando: los plazos no corren.
        @deadline += (t - (@last_update || t))
      end
      @last_update = t
      return unless @deadline && t > @deadline
      case @state
      when :challenging
        send_end(CANCEL, 0, "", "sin respuesta al reto")
        finish_over(CANCEL, "#{peer_name} no respondio al reto.", false)
      when :incoming
        transmit(Protocol::BATTLE_ACCEPT, "ok" => 0, "nonce" => 0, "reason" => "sin respuesta")
        finish_over(CANCEL, "El reto de #{peer_name} caduco.", false)
      when :generating
        send_end(ERROR, 0, "", "no genero los equipos a tiempo")
        finish_over(ERROR, "No se generaron los equipos aleatorios a tiempo.", false)
      when :exchanging
        send_end(ERROR, 0, "", "no llego el equipo a tiempo")
        finish_over(ERROR, "No se pudieron intercambiar los equipos a tiempo.", false)
      end
    end

    # Texto corto para la ventana del menu.
    def status_text
      case @state
      when :challenging then "Combate: esperando respuesta de #{peer_name}..."
      when :incoming then "Combate: #{peer_name} te reta"
      when :generating then "Combate: generando los equipos aleatorios..."
      when :exchanging then "Combate: intercambiando equipos..."
      when :ready then "Combate: listo para empezar"
      when :battling then "Combate: en curso"
      when :over then @result ? "Combate: #{@result[:text]}" : nil
      else nil
      end
    end

    # Equipo del otro: blob BATTLE_TEAM ya reensamblado por la base comun
    # (Session#send_bulk). Empieza por el id del reto (4 bytes).
    def on_team(data)
      data = Protocol.binary(data)
      return false if data.size < 4
      id = data[0, 4].unpack("N")[0]
      # En :challenging se guarda: el equipo puede llegar antes de que se
      # procese su BATTLE_ACCEPT (depende de como entregue la base).
      if id != @battle_id || shared_random? || ![:challenging, :exchanging].include?(@state)
        log("equipo ignorado (id #{id}, estado #{@state})")
        return false
      end
      team = data[4..-1]
      # Se valida ya con el codec (lista blanca): un equipo que no se puede
      # leer para aqui, no al abrir la batalla.
      begin
        count = P2P::BattleTeam.decode(team, @codec).size
      rescue Exception => error
        log("equipo de #{peer_name} NO valido: #{error.class}: #{error.message}")
        send_end(ERROR, 0, "", "equipo no valido (#{error.message})")
        finish_over(ERROR, "El equipo de #{peer_name} no es valido: #{error.message}", false)
        return false
      end
      @team_remote = team
      log("equipo de #{peer_name} recibido (#{count} Pokemon, #{team.size} B)")
      check_exchange
      true
    end

    # --- Interno -------------------------------------------------------------

    def on_message(type, values)
      id = values["id"].to_i
      case type
      when Protocol::BATTLE_CHALLENGE then on_challenge(values)
      when Protocol::BATTLE_ACCEPT then on_accept(values) if id == @battle_id
      when Protocol::BATTLE_SEED then on_seed(values) if id == @battle_id
      when Protocol::BATTLE_CHOICE
        return unless id == @battle_id
        key = [values["seq"].to_i, values["battler"].to_i]
        rev = values["rev"].to_i
        if @cancelled[key] && rev <= @cancelled[key]
          log("eleccion #{key[0]} (b#{key[1]}) rev=#{rev} ignorada: ya se cancelo")
          return
        end
        @choices[key] = {
          :kind => values["kind"].to_i, :a => values["a"].to_i,
          :b => values["b"].to_i, :c => values["c"].to_i,
          :rev => rev, :peer => values["peer"].to_i }
      when Protocol::BATTLE_CANCEL
        return unless id == @battle_id
        key = [values["seq"].to_i, values["battler"].to_i]
        if values["ok"].to_i == 1
          @cancel_acks[key] = [@cancel_acks[key].to_i, values["rev"].to_i].max
        else
          @cancel_requests[key] = values["rev"].to_i
        end
      when Protocol::BATTLE_HASH
        return unless id == @battle_id
        @remote_hashes[values["turn"].to_i] = [values["hash"].to_s, values["parts"].to_s]
        @remote_hash_at[values["turn"].to_i] ||= now
        compare_hash(values["turn"].to_i)
      when Protocol::BATTLE_END then on_end(values) if id == @battle_id
      end
    end

    def on_challenge(values)
      id = values["id"].to_i
      rules = P2P::BattleLink.parse_rules(values["rules"])
      if values["format"].to_s != FORMAT
        reply_reject(id, "formato distinto (#{values['format']})")
        return
      end
      unless rules
        reply_reject(id, "reglas distintas (#{values['rules']}); actualiza PokePeer")
        return
      end
      if @state == :challenging && @challenger == :local
        # Retos cruzados: gana el del anfitrion.
        if role == :host
          log("reto cruzado de #{peer_name}: se mantiene el nuestro")
          return
        end
        log("reto cruzado: se retira el nuestro y se atiende el del anfitrion")
      elsif busy?
        reply_reject(id, "esta ocupado con otro combate")
        return
      end
      reset(:incoming)
      @battle_id = id
      @challenger = :remote
      @nonce_peer = values["nonce"].to_i
      @level = rules["level"]
      @random = rules["random"] ? true : false
      @deadline = now + CHALLENGE_TIMEOUT
      @incoming_info = { :name => peer_name, :format => FORMAT, :level => @level,
                         :random => @random }
      label = BattleLink.rules_label(@level, @random)
      log("reto #{id} recibido de #{peer_name}" + (label.empty? ? "" : " (#{label})"))
    end

    def reply_reject(id, reason)
      @session.send_message(Protocol::BATTLE_ACCEPT, "id" => id, "ok" => 0,
                            "nonce" => 0, "reason" => reason) if @session
      log("reto #{id} rechazado automaticamente: #{reason}")
    end

    def on_accept(values)
      return unless @state == :challenging
      if values["ok"].to_i != 1
        reason = values["reason"].to_s
        finish_over(CANCEL, "#{peer_name} ha rechazado el combate" +
                            (reason.empty? || reason == "rechazado" ? "." : " (#{reason})."), false)
        return
      end
      @nonce_peer = values["nonce"].to_i
      if shared_random?
        @state = :generating
        @deadline = now + EXCHANGE_TIMEOUT
        log("#{peer_name} acepto; generando los equipos aleatorios")
        return
      end
      blob = local_team
      unless blob
        send_end(ERROR, 0, "", "no pudo preparar su equipo")
        return
      end
      @state = :exchanging
      @deadline = now + EXCHANGE_TIMEOUT
      log("#{peer_name} acepto; mandando el equipo")
      send_team(blob)
    end

    # Puede llegar mientras aun generamos los equipos aleatorios: se guarda.
    def on_seed(values)
      return unless @state == :exchanging || @state == :generating
      @seed_remote = values
      check_exchange
    end

    def on_end(values)
      @remote_end = values
      log("BATTLE_END recibido: #{REASONS[values['reason'].to_i] || values['reason']} " +
          "decision=#{values['decision']} hash=#{values['hash']} #{values['text']}")
      case @state
      when :challenging, :incoming, :generating, :exchanging, :ready
        finish_over(values["reason"].to_i, describe_remote_end(values), false)
      end
      # Durante :battling lo recoge el motor (remote_stop / end_check).
    end

    def local_team
      blob = @team_provider ? @team_provider.call : nil
      raise P2P::Error, "sin equipo" if blob.nil? || blob.empty?
      @team_local = Protocol.binary(blob)
    rescue Exception => error
      log("no se pudo preparar el equipo: #{error.class}: #{error.message}")
      @state_error = error.message
      finish_over(ERROR, "No se pudo preparar tu equipo: #{error.message}", false)
      nil
    end

    def send_team(blob)
      data = [@battle_id].pack("N") + blob
      # Troceado y reensamblado: base comun (Session#send_bulk, BULK_DATA).
      unless @session.send_bulk(Protocol::BATTLE_TEAM, data)
        finish_over(ERROR, "No se pudo mandar el equipo (sin conexion).", false)
        return
      end
      @team_sent = true
      log("equipo propio enviado (#{data.size} B)")
      check_exchange
    rescue Exception => error
      log("error mandando el equipo: #{error.class}: #{error.message}")
      send_end(ERROR, 0, "", "error mandando el equipo")
      finish_over(ERROR, "Error mandando el equipo: #{error.message}", false)
    end

    def compute_seed
      # La semilla sale de los dos nonces (nadie la elige solo), por papel:
      # el del anfitrion primero; quien retara a quien da igual.
      host_nonce, guest_nonce = role == :host ?
        [@nonce_mine, @nonce_peer] : [@nonce_peer, @nonce_mine]
      seed = BattleDigest.fnv("#{@battle_id}:#{host_nonce}:#{guest_nonce}").to_i(16)
      seed == 0 ? 1 : seed
    end

    def team_of(side)
      side == role ? @team_local : @team_remote
    end

    def check_exchange
      return unless @state == :exchanging && @team_sent && @team_remote
      @seed ||= compute_seed
      host_hash = BattleDigest.fnv(team_of(:host))
      guest_hash = BattleDigest.fnv(team_of(:guest))
      unless @seed_sent
        @seed_sent = transmit(Protocol::BATTLE_SEED, "seed" => @seed,
                          "host_team" => host_hash, "guest_team" => guest_hash)
      end
      return unless @seed_remote
      if @seed_remote["seed"].to_i != @seed ||
         @seed_remote["host_team"].to_s != host_hash ||
         @seed_remote["guest_team"].to_s != guest_hash
        log("semilla/equipos distintos: local #{@seed}/#{host_hash}/#{guest_hash}, " +
            "remoto #{@seed_remote['seed']}/#{@seed_remote['host_team']}/#{@seed_remote['guest_team']}")
        if @random
          send_end(ERROR, 0, "", "los equipos aleatorios no salieron iguales")
          finish_over(ERROR, "Los equipos aleatorios no salieron iguales en los dos " +
                             "juegos. Detalles en P2P/p2p.log.", false)
        else
          send_end(ERROR, 0, "", "los equipos o la semilla no coinciden")
          finish_over(ERROR, "Los equipos no llegaron igual a los dos juegos.", false)
        end
        return
      end
      @state = :ready
      @deadline = nil
      log("combate #{@battle_id} listo: semilla #{@seed}, equipos #{host_hash}/#{guest_hash}")
    end

    def compare_hash(turn)
      mine = @local_hashes[turn]
      theirs = @remote_hashes[turn]
      return nil unless mine && theirs
      return nil if mine[0] == theirs[0]
      return @desync if @desync
      parts = BattleDigest.diff(mine[1], theirs[1])
      @desync = { :turn => turn, :local => mine[0], :remote => theirs[0],
                  :parts => parts }
      log("DESYNC en el turno #{turn}: hash local #{mine[0]}, remoto #{theirs[0]}; " +
          "partes distintas: #{parts.join(', ')}")
      if mine[2]
        mine[2].each do |name, text|
          next unless parts.include?(name)
          log("DESYNC detalle local #{name}: #{text}")
        end
      end
      @desync
    end

    def send_end(reason, decision, hash, text)
      transmit(Protocol::BATTLE_END, "reason" => reason, "decision" => decision,
           "hash" => hash, "text" => text)
    end

    def transmit(type, values)
      return false unless @session && @session.respond_to?(:send_message)
      values = values.merge("id" => @battle_id.to_i)
      @session.send_message(type, values)
    rescue Exception => error
      log("error enviando #{Protocol.name_for(type)}: #{error.message}")
      false
    end

    def own_name
      identity = @session.respond_to?(:identity) ? @session.identity : nil
      name = identity ? identity["name"].to_s : ""
      name.empty? ? "el otro jugador" : name
    end

    def finish_over(reason, text, keep_state = false, outcome = nil)
      @result = { :reason => reason, :text => text.to_s, :outcome => outcome }
      log("combate #{@battle_id}: #{REASONS[reason] || reason} - #{text}")
      @state = :over unless keep_state
      @deadline = nil
      true
    end

    def fail_now(text)
      @result = { :reason => ERROR, :text => text, :outcome => nil }
      log("no se puede retar: #{text}")
      false
    end

    def reset(state)
      @state = state
      @battle_id = 0 if state == :idle
      @result = nil
      @seed = nil
      @level = 0
      @random = false
      @nonce_mine = nil
      @nonce_peer = nil
      @challenger = nil
      @deadline = nil
      @team_local = nil
      @team_remote = nil
      @team_sent = false
      @seed_sent = false
      @seed_remote = nil
      @remote_end = nil
      @local_end = nil
      @desync = nil
      @incoming_info = nil
      @choices = {}
      @cancel_requests = {}
      @cancel_acks = {}
      @cancelled = {}
      @local_hashes = {}
      @remote_hashes = {}
      @remote_hash_at = {}
    end

    def now
      @clock.call.to_f
    end

    def log(message)
      return unless @log
      line = "P2P Combate #{message}"
      if @log.respond_to?(:call)
        @log.call(line)
      elsif @log.respond_to?(:<<)
        @log << line
      end
    rescue Exception
    end
  end

  # Extension del runtime: un BattleLink por sesion.
  module BattleNet
    class << self
      attr_reader :link
      attr_accessor :team_provider, :log, :codec

      def attach(runtime, session)
        log = runtime.respond_to?(:log) ? runtime.log : nil
        @log = log
        P2P::RandomTeam.log = log if defined?(P2P::RandomTeam)
        @link = P2P::BattleLink.new(session, :log => log, :codec => @codec,
          :team_provider => proc { P2P::BattleNet.local_team_blob })
      end

      def update(runtime)
        return unless @link
        session = runtime.respond_to?(:session) ? runtime.session : nil
        if session && !session.equal?(@link.session)
          attach(runtime, session)
        end
        @link.update
      end

      # Blob del equipo local: $Trainer.party por el codec de la base.
      def local_team_blob
        return @team_provider.call if @team_provider
        # Solo si ESTE combate es aleatorio: un equipo al azar que quedara de
        # un reto rechazado no puede sustituir al del jugador.
        if @link && @link.random? && defined?(P2P::AnilRandom)
          unless P2P::AnilRandom.team || P2P::AnilRandom.prepare
            raise P2P::Error, "no se pudo generar el equipo aleatorio"
          end
          return P2P::BattleTeam.encode(P2P::AnilRandom.team)
        end
        party = if defined?(P2P::Game)
                  P2P::Game.party(P2P::Game.trainer)
                else
                  (defined?($Trainer) && $Trainer) ? $Trainer.party : nil
                end
        P2P::BattleTeam.encode(party)
      end

      def reset!
        @link = nil
      end
    end
  end
end

P2P::Runtime.register_extension(P2P::BattleNet) if defined?(P2P::Runtime) &&
  P2P::Runtime.respond_to?(:register_extension)
