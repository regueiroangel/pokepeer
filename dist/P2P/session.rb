# PokePeer Online - maquina de estados de sesion (Ruby 1.8.7 compatible)
# Sin hilos: se bombea llamando a update una vez por frame desde Scene_Map.
module P2P
  class Session
    # Latido cada 2 s (antes 1 s): la mitad de paquetes y de cifrado.
    HEARTBEAT = 2.0
    # Sin ningun frame del otro en 4,5 s -> caida. Por que 4,5:
    #   * el hueco normal mas largo entre frames es un latido (2 s: el PING
    #     del otro; sus PONG a los nuestros llegan entre medias);
    #   * el enlace directo reenvia un DATA perdido cada 300 ms, asi que los
    #     2,5 s restantes aguantan unas 8 perdidas seguidas sin cortar;
    #   * se detecta en 4,5 s + 1 frame, por debajo de los 5 s exigidos.
    # En el enlace directo un corte lo detecta antes el propio enlace (3,5 s
    # sin paquetes) y pasa a reconectar: mientras tanto este timeout y el
    # latido quedan en pausa (ver paused?).
    TIMEOUT = 4.5

    # Datos grandes por trozos (send_bulk). Link::MAX_FRAME es 1.100 B por
    # frame; un BULK_DATA con 900 B de datos ocupa ~935 B con su cabecera.
    BULK_CHUNK = 900
    # Tope de un blob ya reensamblado: un equipo de 6 Pokemon codificados
    # ocupa unos 3 KB; 64 KiB deja margen y acota la memoria de un peer
    # malicioso.
    BULK_MAX = 64 * 1024
    # Transferencias a medias a la vez por cada lado.
    BULK_OPEN_MAX = 4
    # Mensajes de funciones sin recoger (take) antes de cortar la sesion.
    INBOX_MAX = 256

    attr_reader :state, :role, :identity, :peer, :last_error,
                :last_activity, :stats, :latency

    def initialize(transport, identity, opts = {})
      @transport = transport
      @role = (opts[:role] || :guest).to_sym
      @identity = Protocol.normalize_identity(identity)
      @log = opts[:logger]
      @heartbeat = (opts[:heartbeat] || HEARTBEAT).to_f
      @timeout = (opts[:timeout] || TIMEOUT).to_f
      @clock = opts[:clock] || proc { Time.now.to_f }
      @state = :offline
      @peer = nil
      @last_error = nil
      @seq = 0
      @last_ping = 0.0
      @last_activity = @clock.call
      @latency = nil
      @paused = false
      @draining = false
      @pong_floor = 0
      @stats = { :pings => 0, :pongs => 0, :rejects => 0, :pauses => 0,
                 :bulk_sent => 0, :bulk_received => 0, :bulk_dropped => 0 }
      # Buzon de las funciones de juego: [tipo, Hash] o [tipo, String].
      @inbox = []
      # Blobs a medias: id -> { :kind, :total, :data }.
      @bulk_in = {}
      @bulk_next_id = 0
    end

    def start
      raise P2P::Error, "sesion ya iniciada" unless @state == :offline
      @state = :handshaking
      now = @clock.call
      @last_activity = now
      @last_ping = now
      emit(Protocol::HELLO, @identity) if @role == :guest
      log("iniciada como #{@role}, PokePeer #{@identity['mod']}, protocolo " +
          "#{@identity['protocol']}, juego #{@identity['game']}")
      self
    end

    # Se llama una vez por frame. Procesa frames, late heartbeat y comprueba
    # que el peer siga respondiendo.
    def update
      return if @state == :offline || @state == :closed ||
                @state == :rejected || @state == :disconnected
      closed = @transport.closed?
      # Cerrado o no, primero lo que ya habia llegado: en el enlace directo el
      # ultimo mensaje (p. ej. el REJECT con el motivo) y el aviso de cierre
      # entran en el mismo frame, y el motivo se perdia.
      @draining = closed
      begin
        frames = @transport.poll
      rescue Exception => error
        disconnect("error leyendo: #{error.message}")
        return
      end
      frames.each do |frame|
        handle_frame(frame)
        break if @state == :rejected || @state == :disconnected
      end
      if closed
        transport_closed unless @state == :rejected || @state == :disconnected
        return
      end
      now = @clock.call
      return if pause_check(now)
      if @state == :connected && (now - @last_ping) >= @heartbeat
        emit(Protocol::PING, "seq" => (@seq += 1), "time" => (now * 1000).to_i)
        @last_ping = now
      end
      if (@state == :connected || @state == :handshaking) &&
         (now - @last_activity) > @timeout
        disconnect("sin respuesta por #{format_seconds(now - @last_activity)}")
      end
    end

    def connected?
      @state == :connected
    end

    def handshaking?
      @state == :handshaking
    end

    def rejected?
      @state == :rejected
    end

    def disconnected?
      @state == :disconnected
    end

    # El enlace esta reconectando: ni latido ni timeout hasta que vuelva.
    def paused?
      @paused
    end

    def close
      log("cerrada por el jugador")
      @state = :closed
      drop_partial_bulks("sesion cerrada")
      begin
        @transport.close
      rescue Exception
      end
    end

    # --- API para las funciones de juego (intercambio, combate) ------------

    # Manda un mensaje pequeno de un tipo registrado con esquema
    # (Protocol.register). Devuelve true, o false si la sesion no esta
    # conectada o el envio fallo (la sesion se cae con el motivo).
    def send_message(type, values)
      return false unless connected?
      unless Protocol.app_type?(type) && !Protocol.bulk_type?(type)
        raise P2P::Error, "#{Protocol.name_for(type)} no es un mensaje registrado"
      end
      emit(type, values)
    end

    # Manda un blob de cualquier tamano (hasta BULK_MAX) partido en trozos
    # BULK_DATA. kind es un tipo registrado sin esquema. El enlace es fiable
    # y ordenado, asi que el otro lo reensambla en orden. Devuelve el id de
    # la transferencia o false si no esta conectada.
    def send_bulk(kind, data)
      return false unless connected?
      unless Protocol.bulk_type?(kind)
        raise P2P::Error, "#{Protocol.name_for(kind)} no es un tipo de blob registrado"
      end
      data = Protocol.binary(data)
      total = Protocol.bytesize(data)
      raise P2P::Error, "blob de #{total} B: el maximo es #{BULK_MAX}" if total > BULK_MAX
      id = (@bulk_next_id += 1)
      offset = 0
      loop do
        piece = data[offset, BULK_CHUNK] || ""
        ok = emit(Protocol::BULK_DATA, "id" => id, "kind" => kind.to_i,
                  "total" => total, "offset" => offset, "data" => piece)
        return false unless ok
        offset += piece.size
        break if offset >= total
      end
      @stats[:bulk_sent] += 1
      log("blob #{Protocol.name_for(kind)} enviado: #{total} B en " +
          "#{total == 0 ? 1 : (total + BULK_CHUNK - 1) / BULK_CHUNK} trozos")
      id
    end

    # Saca del buzon los mensajes de los tipos pedidos (Array o Range), en
    # el orden en que llegaron, y deja los demas para su funcion. Cada uno
    # es [tipo, Hash] (mensaje) o [tipo, String] (blob reensamblado).
    def take(types)
      mine = []
      rest = []
      @inbox.each do |entry|
        (types.include?(entry[0]) ? mine : rest) << entry
      end
      @inbox = rest
      mine
    end

    # Mensajes de funciones que nadie ha recogido todavia.
    def inbox_size
      @inbox.size
    end

    # Transferencias de blob a medias (para tests y el log).
    def partial_bulks
      @bulk_in.size
    end

    private

    def transport_closed
      reason = @transport.respond_to?(:last_error) ? @transport.last_error : nil
      if @state == :handshaking
        # Un PokePeer del protocolo 1 corta al ver el campo "mod" del HELLO.
        disconnect("transporte cerrado durante el saludo#{reason ? ": #{reason}" : ""} " +
                   "(puede que el otro tenga otra version de PokePeer; la tuya es " +
                   "#{P2P::MOD_VERSION})")
      elsif reason
        disconnect("transporte cerrado: #{reason}")
      else
        disconnect("transporte cerrado")
      end
    end

    # Devuelve true si la sesion esta en pausa porque el transporte (el
    # enlace directo) esta reconectando. TCP no tiene reconnecting?.
    def pause_check(now)
      reconnecting = (@state == :connected || @state == :handshaking) &&
                     @transport.respond_to?(:reconnecting?) && @transport.reconnecting?
      if reconnecting
        unless @paused
          @paused = true
          @stats[:pauses] += 1
          log("en pausa: el enlace esta reconectando")
        end
        @last_activity = now
        return true
      end
      if @paused
        @paused = false
        @last_activity = now
        # Latido ya, para medir otra vez la latencia; un PONG de un PING de
        # antes del corte daria la duracion del corte, no la latencia.
        @last_ping = now - @heartbeat
        @latency = nil
        @pong_floor = (now * 1000).to_i
        log("enlace recuperado; la sesion sigue")
      end
      false
    end

    # Float#round no admite argumentos en Ruby 1.8.7 (ArgumentError).
    def format_seconds(seconds)
      sprintf("%.2f", seconds.to_f)
    end

    def handle_frame(frame)
      type, values = Protocol.decode_frame(frame)
      @last_activity = @clock.call
      case type
      when Protocol::HELLO   then on_hello(values)
      when Protocol::WELCOME then on_welcome(values)
      when Protocol::REJECT  then on_reject(values)
      when Protocol::PING    then on_ping(values)
      when Protocol::PONG    then on_pong(values)
      when Protocol::BULK_DATA  then on_bulk_data(values)
      when Protocol::BULK_ABORT then on_bulk_abort(values)
      else
        return on_app(type, values) if Protocol.app_type?(type)
        disconnect("tipo no soportado: #{Protocol.name_for(type)}")
      end
    rescue P2P::Error => error
      disconnect("frame invalido: #{error.message}")
    end

    # Texto de version de un lado: "0.2.0-beta.3 (protocolo 2)". Los del
    # protocolo 1 no mandan "mod".
    def self.describe_version(values, protocol = true)
      mod = values["mod"].to_s
      mod = "anterior a 0.2.0-beta.3" if mod.empty?
      protocol ? "#{mod} (protocolo #{values['protocol']})" : mod
    end

    # Compara "0.5.0-beta.9" y "0.5.0-beta.10": -1, 0 o 1. Una version final va
    # por delante de sus betas y la vacia (protocolo 1) es la mas antigua.
    def self.compare_versions(a, b)
      return 0 if a.to_s == b.to_s
      one, two = [a, b].map do |text|
        core, pre = text.to_s.split("-", 2)
        numbers = core.to_s.split(".").map { |n| n.to_i }
        numbers << 0 while numbers.size < 3
        numbers + [pre ? 0 : 1] + pre.to_s.scan(/\d+/).map { |n| n.to_i }
      end
      return -1 if a.to_s.empty?
      return 1 if b.to_s.empty?
      one <=> two
    end

    # Quien tiene que actualizar, dicho igual para los dos lados.
    def self.update_advice(host_mod, guest_mod)
      order = compare_versions(host_mod, guest_mod)
      return "Actualizad PokePeer los dos" if order == 0
      "Falta actualizar PokePeer en el #{order < 0 ? 'anfitrion' : 'invitado'}: " +
        "abre PokePeer y pulsa Actualizar"
    end

    def check_identity(values)
      local = @identity
      # Tambien la del mod: con el mismo protocolo pueden cambiar las reglas
      # del combate, el hash de cada turno o el formato de los Pokemon.
      if values["protocol"].to_i != local["protocol"].to_i ||
         values["mod"].to_s != local["mod"].to_s
        # El protocolo solo se cuenta si es lo que cambia.
        other = values["protocol"].to_i != local["protocol"].to_i
        mine = Session.describe_version(local, other)
        theirs = Session.describe_version(values, other)
        # Con los papeles, el mensaje se entiende igual en los dos lados
        # (el REJECT lleva el texto tal cual al otro).
        host, guest = @role == :host ? [mine, theirs] : [theirs, mine]
        mods = [local["mod"].to_s, values["mod"].to_s]
        mods.reverse! if @role != :host
        # Lo que hay que hacer va primero: la ventana puede recortar el final.
        return "#{Session.update_advice(mods[0], mods[1])} (versiones distintas " +
               "de PokePeer: anfitrion #{host}, invitado #{guest})"
      end
      if values["game"].to_s != local["game"].to_s
        return "version del juego distinta: local=#{local['game']} remoto=#{values['game']}"
      end
      if values["hash"].to_s != local["hash"].to_s
        return "hash de datos distinto: local=#{local['hash']} remoto=#{values['hash']}"
      end
      nil
    end

    def on_hello(values)
      if @role != :host
        disconnect("HELLO inesperado en el invitado")
        return
      end
      if @state != :handshaking
        disconnect("HELLO fuera del handshake")
        return
      end
      reason = check_identity(values)
      return refuse(reason) if reason
      @peer = values
      send_welcome
      @state = :connected
      @last_ping = @clock.call
      log("handshake OK con #{values['name']} (ID #{values['trainer_id']}, " +
          "PokePeer #{Session.describe_version(values)})")
    end

    def on_welcome(values)
      if @role != :guest
        disconnect("WELCOME inesperado en el anfitrion")
        return
      end
      if @state != :handshaking
        disconnect("WELCOME fuera del handshake")
        return
      end
      reason = check_identity(values)
      return refuse(reason) if reason
      @peer = values
      @state = :connected
      @last_ping = @clock.call
      log("handshake OK con #{values['name']} (ID #{values['trainer_id']}, " +
          "PokePeer #{Session.describe_version(values)})")
    end

    # No se puede jugar con el otro: se le dice por que y se cierra.
    def refuse(reason)
      send_reject(reason)
      @last_error = reason
      @state = :rejected
      log("rechazado: #{reason}")
      # Por TCP el REJECT ya esta en el buffer del sistema y closesocket es
      # ordenado; el enlace directo espera a que el otro lo lea.
      begin
        @transport.respond_to?(:finish) ? @transport.finish : @transport.close
      rescue Exception
      end
    end

    def on_reject(values)
      @last_error = values["reason"].to_s
      @stats[:rejects] += 1
      @state = :rejected
      log("rechazado por el peer: #{@last_error}")
      begin
        @transport.close
      rescue Exception
      end
    end

    def on_ping(values)
      @stats[:pings] += 1
      emit(Protocol::PONG, "seq" => values["seq"], "time" => values["time"])
    end

    def on_pong(values)
      @stats[:pongs] += 1
      moment = values["time"].to_i
      return if moment <= 0 || moment < @pong_floor
      measured = (@clock.call * 1000).to_i - moment
      @latency = measured if measured >= 0
    end

    # --- funciones de juego y blobs --------------------------------------------

    # Solo con la sesion ya saludada: antes no se sabe quien es el otro.
    def app_allowed?(type)
      return true if @state == :connected
      disconnect("#{Protocol.name_for(type)} antes del saludo")
      false
    end

    def push_inbox(type, payload)
      if @inbox.size >= INBOX_MAX
        disconnect("demasiados mensajes sin procesar (#{INBOX_MAX})")
        return
      end
      @inbox << [type, payload]
    end

    def on_app(type, values)
      return unless app_allowed?(type)
      push_inbox(type, values)
    end

    # Reensambla un blob. Todo lo que no cuadra corta la sesion: con un
    # transporte fiable y ordenado un trozo raro solo puede venir de un
    # peer roto o malicioso.
    def on_bulk_data(values)
      return unless app_allowed?(Protocol::BULK_DATA)
      id = values["id"].to_i
      kind = values["kind"].to_i
      total = values["total"].to_i
      offset = values["offset"].to_i
      piece = Protocol.binary(values["data"])
      unless Protocol.bulk_type?(kind)
        return disconnect("blob de tipo no registrado: #{Protocol.name_for(kind)}")
      end
      if total < 0 || total > BULK_MAX
        return disconnect("blob de #{total} B: el maximo es #{BULK_MAX}")
      end
      entry = @bulk_in[id]
      if entry.nil?
        return disconnect("blob #{id} empieza a mitad (#{offset})") if offset != 0
        if @bulk_in.size >= BULK_OPEN_MAX
          return disconnect("demasiados blobs a medias (#{BULK_OPEN_MAX})")
        end
        entry = { :kind => kind, :total => total, :data => Protocol.binary("") }
        @bulk_in[id] = entry
      end
      if entry[:kind] != kind || entry[:total] != total
        return disconnect("blob #{id} cambia de tipo o tamano a mitad")
      end
      if offset != entry[:data].size
        return disconnect("blob #{id}: trozo en #{offset}, se esperaba #{entry[:data].size}")
      end
      if piece.size > BULK_CHUNK || (piece.empty? && total > 0)
        return disconnect("blob #{id}: trozo de #{piece.size} B no valido")
      end
      if offset + piece.size > total
        return disconnect("blob #{id}: mas datos que los anunciados (#{total} B)")
      end
      entry[:data] << piece
      return if entry[:data].size < total
      @bulk_in.delete(id)
      @stats[:bulk_received] += 1
      log("blob #{Protocol.name_for(kind)} recibido: #{total} B")
      push_inbox(kind, entry[:data])
    end

    def on_bulk_abort(values)
      return unless app_allowed?(Protocol::BULK_ABORT)
      id = values["id"].to_i
      if @bulk_in.delete(id)
        @stats[:bulk_dropped] += 1
        log("blob #{id} cancelado por el otro: #{values['reason']}")
      end
    end

    # Lo que estaba a medias no se entrega nunca: un blob cortado no vale.
    def drop_partial_bulks(reason)
      return if @bulk_in.nil? || @bulk_in.empty?
      count = @bulk_in.size
      @stats[:bulk_dropped] += count
      @bulk_in = {}
      log("#{count} blob(s) a medias descartados: #{reason}")
    end

    def send_hello
      emit(Protocol::HELLO, @identity)
    end

    def send_welcome
      emit(Protocol::WELCOME, @identity)
    end

    def send_reject(reason)
      emit(Protocol::REJECT,
        "reason" => reason,
        "protocol" => @identity["protocol"],
        "game" => @identity["game"])
    end

    def emit(type, values)
      # Transporte ya cerrado: no hay a quien contestar y el motivo del corte
      # lo pone update.
      return false if @draining
      @transport.send_frame(Protocol.encode_message(type, values))
      return true
    rescue Exception => error
      disconnect("error enviando #{Protocol.name_for(type)}: #{error.message}")
      return false
    end

    def disconnect(reason)
      return if @state == :disconnected || @state == :closed
      @last_error = reason
      @state = :disconnected
      log("desconectado: #{reason}")
      drop_partial_bulks("desconexion")
      begin
        @transport.close
      rescue Exception
      end
    end

    def log(message)
      return unless @log
      line = "P2P Session [#{@role}] #{message}"
      if @log.respond_to?(:call)
        @log.call(line)
      elsif @log.respond_to?(:puts)
        @log.puts(line)
      elsif @log.respond_to?(:<<)
        @log << line
      end
    end
  end
end
