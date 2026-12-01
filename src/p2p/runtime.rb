# PokePeer Online - runtime de la sesion (Ruby 1.8.7 compatible)
# Logica pura: no referencia clases RGSS, asi se puede probar fuera del juego.
module P2P
  # Log en P2P/p2p.log. Sin gems y con rutas explicitas (Ruby 1.8.7).
  class Log
    def initialize(path = "P2P/p2p.log")
      @path = path
      begin
        dir = File.dirname(path)
        Dir.mkdir(dir) if dir != "." && !File.exist?(dir)
        @file = File.open(path, "a")
        @file.sync = true if @file.respond_to?(:sync=)
      rescue Exception
        @file = nil
      end
    end

    def call(message)
      line = Time.now.strftime("%Y-%m-%d %H:%M:%S") + " " + message.to_s
      puts line if $DEBUG
      begin
        if @file
          @file.puts(line)
          @file.flush
        end
      rescue Exception
      end
      line
    end

    def close
      @file.close if @file
      @file = nil
    end
  end

  class Runtime
    DEFAULT_PORT = 45690

    attr_reader :session, :server, :mode, :port, :last_error, :log, :link
    # Callback que se llama mientras connect espera (el loader pone
    # Graphics.update para que la ventana no se congele hasta 5 s).
    attr_accessor :pump

    def self.instance
      @instance ||= new
    end

    def initialize(opts = {})
      @log = opts[:log]
      @log = Log.new(opts[:log_path] || "P2P/p2p.log") unless @log
      @pump = opts[:pump] || proc { }
      @updating = false
      @port = opts[:port] || DEFAULT_PORT
      @scripts_path = opts[:scripts_path] || "Data/Scripts.rxdata"
      @session = nil
      @server = nil
      @link = nil
      @link_opts = opts[:link_opts] || {}
      @link_wait = opts[:link_wait] || 8.0
      @mode = :offline
      @last_error = nil
      @data_hash = nil
    end

    # FNV-1a de 32 bits: estable entre dos instalaciones iguales.
    def hash_string(text)
      value = 2166136261
      binary(text).each_byte do |byte|
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
      end
      value.to_s(16)
    end

    def data_hash
      return @data_hash if @data_hash
      source = P2P::Protocol::GAME_VERSION.to_s
      begin
        source += File.size(@scripts_path).to_s if File.exist?(@scripts_path)
      rescue Exception
      end
      @data_hash = hash_string(source)
    end

    def identity
      trainer = nil
      begin
        trainer = $Trainer if defined?($Trainer)
      rescue Exception
      end
      P2P::Protocol.normalize_identity(
        "protocol" => P2P::Protocol::VERSION,
        "game" => P2P::Protocol::GAME_VERSION,
        "hash" => data_hash,
        "name" => trainer ? trainer.name.to_s : "Jugador",
        "trainer_id" => trainer ? trainer.id.to_i : 0,
        "trainertype" => trainer ? trainer.trainertype.to_i : 0,
        "gender" => trainer ? trainer.gender.to_i : 0,
        "mod" => P2P::MOD_VERSION
      )
    end

    # "Crear sala": abre el servidor no bloqueante y espera al invitado.
    def host(port = nil)
      port = @port if port.nil? || port.to_i == 0
      @session.close if @session
      close_link
      @server.close if @server
      @server = P2P::Server.new(port.to_i, "0.0.0.0")
      @port = @server.port
      @session = nil
      @mode = :host
      @last_error = nil
      log("sala creada en el puerto #{@port}")
      true
    rescue Exception => error
      @last_error = "no se pudo crear la sala: #{error.message}"
      log(@last_error)
      false
    end

    # "Unirse": acepta IP o IP:puerto. El callback de bombeo evita congelar
    # el juego mientras connect espera con select.
    def join(address, port = nil)
      host, remote_port = split_address(address, port)
      # Unirse cierra la sesion o la sala anteriores (no quedan sockets vivos).
      @session.close if @session
      @session = nil
      close_link
      @server.close if @server
      @server = nil
      @mode = :offline
      pump = proc { @pump.call if @pump }
      connection = P2P::Connection.connect(host, remote_port, 5.0, nil, pump)
      start_session(connection, :guest)
      @mode = :guest
      @last_error = nil
      log("conectado a #{host}:#{remote_port}, esperando WELCOME")
      true
    rescue Exception => error
      begin
        connection.close if connection && !connection.closed?
      rescue Exception
      end
      @last_error = "no se pudo unir: #{error.message}"
      log(@last_error)
      false
    end

    # --- Enlace directo por codigo (link.rb) ---------------------------------

    # "Crear sala online": abre el enlace, pregunta al STUN y devuelve el
    # codigo para pasar por chat, o false (motivo en last_error).
    def link_host
      reset_all
      log("crear sala online: abriendo enlace")
      begin
        @link = P2P::Link.new(:host, link_options).start
      rescue Exception => error
        return link_error("no se pudo abrir el enlace: #{error.message}")
      end
      @mode = :link_host
      wait_link { @link.code || @link.closed? }
      return link_error(@link.last_error || "sin respuesta de STUN") unless @link.code
      log("sala online creada (#{@link.nat_info})")
      @link.code
    end

    def link_waiting_code?
      !!(@link && @mode == :link_host && @link.waiting_code?)
    end

    # Anfitrion: pega el codigo de vuelta y empieza el hole punching.
    def link_accept(text)
      return link_error("no hay ninguna sala online abierta") unless link_waiting_code?
      return link_error(@link.last_error) unless @link.accept_peer_code(text)
      @last_error = nil
      true
    end

    # "Unirse online": codigo del anfitrion -> devuelve el codigo de vuelta.
    def link_join(text)
      info = P2P::LinkCode.decode(text)
      if info.nil? || info[:kind] != P2P::LinkCode::HOST
        return link_error("codigo de sala no valido (copialo entero)")
      end
      version = P2P::LinkCode.version_error(info)
      return link_error(version) if version
      reset_all
      log("unirse online: abriendo enlace")
      begin
        @link = P2P::Link.new(:guest, link_options.merge(:peer_code => info)).start
      rescue Exception => error
        return link_error("no se pudo abrir el enlace: #{error.message}")
      end
      @mode = :link_guest
      wait_link { @link.code || @link.closed? }
      return link_error(@link.last_error || "sin respuesta de STUN") unless @link.code
      log("codigo de vuelta listo (#{@link.nat_info})")
      @link.code
    end

    TERMINAL_STATES = [:disconnected, :rejected, :closed]

    # Se llama una vez por frame desde el hook de Graphics.update (todos los
    # bucles del juego pasan por ahi: mapa, menus, mensajes y combates).
    # No reentra: el bombeo de connect vuelve a llamar a Graphics.update.
    def update
      return if @updating
      @updating = true
      begin
        # La sala sigue abierta tras una sesion fallida: se descarta la
        # sesion terminada (su motivo queda en last_error) y se vuelve a
        # aceptar. Si no, el siguiente invitado se quedaba en el backlog.
        if @mode == :host && @session && @server &&
           TERMINAL_STATES.include?(@session.state)
          @last_error = @session.last_error
          log("sala abierta de nuevo tras: #{@last_error}")
          @session = nil
        end
        if @mode == :host && !@session && @server
          connection = @server.poll
          if connection
            start_session(connection, :host)
            log("conexion entrante aceptada")
          end
        end
        if @link
          @link.update
          if @link.connected? && !@session
            start_session(@link, @link.role)
          elsif @link.closed? && !@session && @link.last_error
            @last_error = @link.last_error
          end
        end
        @session.update if @session && @session.state != :closed
      rescue Exception => error
        @last_error = "error en update: #{error.class}: #{error.message}"
        log(@last_error)
      ensure
        @updating = false
      end
    end

    def leave
      @session.close if @session
      @session = nil
      close_link
      @server.close if @server
      @server = nil
      @mode = :offline
      @last_error = nil
      log("sesion cerrada")
      true
    end

    # Estado para la ventana del menu: como mucho 4 lineas cortas (la
    # ventana mide 192 px, 5 lineas, y la primera es el titulo con la
    # version del mod). Sin tildes: texto ASCII como el resto del mod.
    def status
      if @session
        session_status
      elsif @link
        text = @link.status_text
        text += "\n" + @link.nat_info.to_s if @link.nat_info && !@link.connected?
        text
      elsif @mode == :host && @server
        text = "Sala LAN (puerto #{@port}): esperando jugador"
        text += "\nUltimo intento: #{@last_error}" if @last_error
        text
      else
        "sin conexion"
      end
    end

    def session_status
      s = @session
      via = @link ? "enlace directo" : "LAN/IP"
      reconnecting = @link && @link.reconnecting? && !TERMINAL_STATES.include?(s.state)
      lines = []
      if reconnecting
        lines << "Estado: reconectando... (#{@link.reconnect_seconds.to_i}s de " +
                 "#{P2P::Link::RECONNECT_WINDOW.to_i})"
      elsif s.state == :connected
        lines << "Estado: conectado (#{via})"
      elsif s.state == :handshaking
        lines << "Estado: saludando al otro jugador..."
      elsif s.state == :rejected
        lines << "Rechazado:"
      else
        lines << "Desconectado:"
      end
      if TERMINAL_STATES.include?(s.state)
        # El motivo puede ocupar hasta 3 lineas (la ventana las parte).
        reason = s.last_error.to_s.sub(/\Atransporte cerrado: /, "")
        lines << (reason.empty? ? "cerrada" : reason)
        return lines.join("\n")
      end
      peer = s.peer
      lines << "Entrenador: #{peer['name']} (ID #{peer['trainer_id']})" if peer
      if s.state == :connected
        if reconnecting
          lines << "Latencia: --"
        else
          lines << (s.latency ? "Latencia: #{s.latency} ms" : "Latencia: midiendo...")
        end
      end
      lines << "Su PokePeer: #{peer['mod']}" if peer && !peer["mod"].to_s.empty?
      lines.join("\n")
    end

    def split_address(address, port = nil)
      text = address.to_s.strip
      if text.include?(":")
        pieces = text.split(":")
        host = pieces[0]
        remote_port = pieces[1].to_i
      else
        host = text
        remote_port = port.to_i
      end
      host = "127.0.0.1" if host == "" || host.downcase == "localhost"
      remote_port = DEFAULT_PORT if remote_port <= 0
      [host, remote_port]
    end

    private

    def link_options
      { :log => @log }.merge(@link_opts)
    end

    def link_error(message)
      @last_error = message
      log(message)
      false
    end

    def close_link
      @link.close if @link
      @link = nil
    end

    def reset_all
      @session.close if @session
      @session = nil
      close_link
      @server.close if @server
      @server = nil
      @mode = :offline
      @last_error = nil
    end

    # Espera con bombeo (Graphics.update en el juego) hasta que cond sea cierta.
    def wait_link
      limit = Time.now.to_f + @link_wait
      loop do
        @pump.call if @pump
        update
        break if yield
        break if Time.now.to_f > limit
      end
    end

    # Acepta una P2P::Connection (TCP) o un transporte ya hecho (Link).
    def start_session(connection, role)
      adapter = connection.respond_to?(:poll_frames) ?
        P2P::Transport::ConnectionAdapter.new(connection) : connection
      @session = P2P::Session.new(adapter, identity,
        :role => role, :logger => @log)
      @session.start
      @session
    end

    def log(message)
      @log.call(message) if @log && @log.respond_to?(:call)
    end

    def binary(text)
      P2P::Protocol.binary(text)
    end
  end
end
