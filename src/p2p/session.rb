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
    TIMEOUT = 4.5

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
      @stats = { :pings => 0, :pongs => 0, :rejects => 0 }
    end

    def start
      raise P2P::Error, "sesion ya iniciada" unless @state == :offline
      @state = :handshaking
      now = @clock.call
      @last_activity = now
      @last_ping = now
      emit(Protocol::HELLO, @identity) if @role == :guest
      log("iniciada como #{@role}, protocolo #{@identity['protocol']}, juego #{@identity['game']}")
      self
    end

    # Se llama una vez por frame. Procesa frames, late heartbeat y comprueba
    # que el peer siga respondiendo.
    def update
      return if @state == :offline || @state == :closed ||
                @state == :rejected || @state == :disconnected
      if @transport.closed?
        disconnect("transporte cerrado")
        return
      end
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
      now = @clock.call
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

    def close
      log("cerrada por el jugador")
      @state = :closed
      begin
        @transport.close
      rescue Exception
      end
    end

    private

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
      else
        disconnect("tipo no soportado: #{Protocol.name_for(type)}")
      end
    rescue P2P::Error => error
      disconnect("frame invalido: #{error.message}")
    end

    def check_identity(values)
      local = @identity
      if values["protocol"].to_i != local["protocol"].to_i
        return "version de protocolo distinta: local=#{local['protocol']} remoto=#{values['protocol']}"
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
      if reason
        send_reject(reason)
        @last_error = reason
        @state = :rejected
        log("rechazado: #{reason}")
        # REJECT ya esta en el buffer del sistema; closesocket es ordenado.
        begin
          @transport.close
        rescue Exception
        end
        return
      end
      @peer = values
      send_welcome
      @state = :connected
      @last_ping = @clock.call
      log("handshake OK con #{values['name']} (ID #{values['trainer_id']})")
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
      if reason
        disconnect(reason)
        return
      end
      @peer = values
      @state = :connected
      @last_ping = @clock.call
      log("handshake OK con #{values['name']} (ID #{values['trainer_id']})")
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
      return if moment <= 0
      measured = (@clock.call * 1000).to_i - moment
      @latency = measured if measured >= 0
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
