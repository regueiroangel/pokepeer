# PokePeer Online - runtime de la sesion (Ruby 1.8.7 compatible)
# Logica pura: no referencia clases RGSS, asi se puede probar fuera del juego.
begin
  require "zlib"
rescue Exception
end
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

    # Extensiones sobre la sesion (combate, intercambio...): objetos con
    # attach(runtime, session), llamado con cada sesion nueva, y
    # update(runtime), llamado en cada frame. Un fallo queda en el log.
    def self.extensions
      @extensions ||= []
    end

    def self.register_extension(extension)
      extensions << extension unless extensions.include?(extension)
      extension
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
      # Secretos de los codigos que ha generado este juego: sirven para
      # avisar de "ese es tu propio codigo" aunque el enlace ya se cerrara.
      @own_secrets = []
    end

    # FNV-1a de 32 bits: estable entre dos instalaciones iguales.
    def hash_string(text)
      value = 2166136261
      binary(text).each_byte do |byte|
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
      end
      value.to_s(16)
    end

    # CRC32 (o FNV si el runtime no trae Zlib) de un contenido en binario.
    def content_digest(data)
      if defined?(Zlib) && Zlib.respond_to?(:crc32)
        return sprintf("%08x", Zlib.crc32(data))
      end
      value = 2166136261
      binary(data).each_byte do |byte|
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
      end
      value.to_s(16)
    end

    # Misma idea que games::scripts_hash de Rust: si Scripts.rxdata no existe
    # o es un cargador diminuto (< 4096 B), se hashea la carpeta entera
    # (Data/Scripts o Data/export) con rutas relativas ordenadas.
    def folder_digest(folder)
      base = folder.sub(/\/+\z/, "")
      entries = Dir.glob(File.join(base, "**", "*")).sort
      parts = []
      entries.each do |path|
        next unless File.file?(path)
        rel = path.sub(/\A#{Regexp.escape(base)}\/?/, "").gsub("\\", "/")
        data = ""
        begin
          File.open(path, "rb") { |file| data = file.read }
        rescue Exception
        end
        parts << "#{rel}\0#{data.size}\0#{content_digest(data)}\0"
      end
      hash_string(parts.join)
    end

    def data_hash
      return @data_hash if @data_hash
      source = P2P::Game.version.to_s
      begin
        path = @scripts_path.to_s
        size = File.exist?(path) ? File.size(path) : nil
        folder = nil
        if size.nil? || size < 4096
          data_dir = File.dirname(path)
          ["Scripts", "export"].each do |sub|
            candidate = File.join(data_dir, sub)
            if File.directory?(candidate)
              folder = candidate
              break
            end
          end
        end
        if folder
          source += "\0folder:" + folder_digest(folder)
        elsif size
          data = ""
          File.open(path, "rb") { |file| data = file.read }
          source += "\0file:#{size}:#{content_digest(data)}"
        end
      rescue Exception
      end
      @data_hash = hash_string(source)
    end

    def identity
      trainer = nil
      begin
        trainer = P2P::Game.trainer if defined?(P2P::Game)
      rescue Exception
      end
      P2P::Protocol.normalize_identity(
        "protocol" => P2P::Protocol::VERSION,
        "game" => P2P::Game.version,
        "hash" => data_hash,
        "name" => trainer ? trainer.name.to_s : "Jugador",
        "trainer_id" => trainer ? trainer.id.to_i : 0,
        "trainertype" => P2P::Game.trainer_type_id(trainer),
        "gender" => P2P::Game.gender(trainer),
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
      write_log("sala creada en el puerto #{@port}")
      true
    rescue Exception => error
      @last_error = "no se pudo crear la sala: #{error.message}"
      write_log(@last_error)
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
      write_log("conectado a #{host}:#{remote_port}, esperando WELCOME")
      true
    rescue Exception => error
      begin
        connection.close if connection && !connection.closed?
      rescue Exception
      end
      @last_error = "no se pudo unir: #{error.message}"
      write_log(@last_error)
      false
    end

    # --- Enlace directo por codigo (link.rb) ---------------------------------

    # "Crear sala online": abre el enlace, pregunta al STUN y devuelve el
    # codigo para pasar por chat, o false (motivo en last_error).
    def link_host
      close_link("se crea una sala nueva") if @link
      reset_all
      write_log("crear sala online: abriendo enlace")
      begin
        @link = P2P::Link.new(:host, link_options).start
      rescue Exception => error
        return link_error("no se pudo abrir el enlace: #{error.message}")
      end
      @mode = :link_host
      wait_link { @link.code || @link.closed? }
      return link_error(@link.last_error || "sin respuesta de STUN") unless @link.code
      write_log("sala online creada (#{@link.nat_info})")
      remember_own(@link.code)
      @link.code
    end

    def link_waiting_code?
      !!(@link && @mode == :link_host && @link.waiting_code?)
    end

    # Anfitrion: pega el codigo de vuelta y empieza el hole punching.
    # Acepta el codigo solo o dentro de un mensaje (ver LinkCode.scan).
    def link_accept(text)
      return link_error("no hay ninguna sala online abierta") unless link_waiting_code?
      code, _, problem = pick_code(text, P2P::LinkCode::GUEST)
      return link_error(problem) unless code
      return link_error(@link.last_error) unless @link.accept_peer_code(code)
      @last_error = nil
      true
    end

    # "Unirse online": codigo del anfitrion -> devuelve el codigo de vuelta.
    def link_join(text)
      code, info, problem = pick_code(text, P2P::LinkCode::HOST)
      return link_error(problem) unless code
      version = P2P::LinkCode.version_error(info)
      return link_error(version) if version
      if @link && @mode == :link_host
        close_link("se une a otra sala; la sala propia que esperaba el codigo de vuelta se cancela")
      end
      reset_all
      write_log("unirse online: abriendo enlace")
      begin
        @link = P2P::Link.new(:guest, link_options.merge(:peer_code => info)).start
      rescue Exception => error
        return link_error("no se pudo abrir el enlace: #{error.message}")
      end
      @mode = :link_guest
      wait_link { @link.code || @link.closed? }
      return link_error(@link.last_error || "sin respuesta de STUN") unless @link.code
      write_log("codigo de vuelta listo (#{@link.nat_info})")
      remember_own(@link.code)
      @link.code
    end

    # Verdadero si el codigo lo ha generado este mismo juego.
    def own_code?(info)
      return false unless info && info[:secret]
      @own_secrets.include?(info[:secret])
    end

    # Elige en el texto el codigo del tipo esperado que no sea propio.
    # Devuelve [codigo, info, nil] o [nil, nil, motivo legible]. El motivo
    # distingue: nada pegado, ningun codigo, tu propio codigo y el tipo
    # equivocado (sala en vez de vuelta o al reves).
    def pick_code(text, expected)
      sala = expected == P2P::LinkCode::HOST
      raw = text.to_s
      if raw.strip.empty?
        return [nil, nil, sala ? "codigo vacio" : "codigo de vuelta vacio"]
      end
      found = P2P::LinkCode.scan(raw)
      if found.empty?
        write_log("codigo rechazado: ninguno valido en #{raw.size} caracteres " +
            "(#{P2P::LinkCode.preview(raw)})")
        return [nil, nil, sala ? "codigo de sala no valido (copialo entero)" :
                               "codigo de vuelta no valido (revisa que este completo)"]
      end
      mine = nil
      other = nil
      found.each do |code, info|
        if own_code?(info)
          mine ||= [code, info]
        elsif info[:kind] == expected
          write_log("codigo aceptado: #{code[0, 4]}-... (#{found.size} en el texto)") if found.size > 1
          return [code, info, nil]
        else
          other ||= [code, info]
        end
      end
      if mine
        write_log("codigo rechazado: es el propio (#{mine[0][0, 4]}-...)")
        return [nil, nil, "ese es tu propio codigo, no el de tu amigo. Copia el " +
                          "que te mando el por el chat y pegalo otra vez"]
      end
      write_log("codigo rechazado: tipo #{other[1][:kind]} y se esperaba #{expected}")
      if sala
        [nil, nil, "ese es un codigo de VUELTA (lo da quien se une). Para unirte " +
                   "necesitas el codigo de SALA de tu amigo"]
      else
        [nil, nil, "ese es un codigo de SALA, no de vuelta. Pega el codigo de " +
                   "vuelta que te mando tu amigo al unirse"]
      end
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
          write_log("sala abierta de nuevo tras: #{@last_error}")
          @session = nil
        end
        if @mode == :host && !@session && @server
          connection = @server.poll
          if connection
            start_session(connection, :host)
            write_log("conexion entrante aceptada")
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
        each_extension { |extension| extension.update(self) }
      rescue Exception => error
        @last_error = "error en update: #{error.class}: #{error.message}"
        write_log(@last_error)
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
      write_log("sesion cerrada")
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
      write_log(message)
      false
    end

    def remember_own(code)
      info = P2P::LinkCode.decode(code)
      return unless info
      @own_secrets << info[:secret]
      @own_secrets.shift while @own_secrets.size > 16
    end

    # Cierra el enlace y deja en el log cual y en que estado estaba: antes
    # "Unirse online" cerraba en silencio la sala propia que esperaba el
    # codigo de vuelta.
    def close_link(reason = nil)
      if @link
        write_log("enlace #{@link.role} cerrado (estado #{@link.state})" +
            (reason ? ": #{reason}" : "")) if @link.respond_to?(:state)
        @link.close
      end
      @link = nil
    end

    public

    # Una linea para el log con lo que queda vivo (al salir del menu).
    def describe
      parts = []
      if @link
        parts << "enlace #{@link.role} en estado #{@link.state}" +
                 (@link.respond_to?(:last_error) && @link.last_error ? " (#{@link.last_error})" : "")
      end
      parts << "sala LAN en el puerto #{@port}" if @server
      parts << "sesion #{@session.state}" if @session
      parts.empty? ? "nada abierto" : parts.join(", ")
    end

    private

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
      session = @session
      each_extension { |extension| extension.attach(self, session) }
      @session
    end

    def each_extension
      Runtime.extensions.each do |extension|
        begin
          yield extension
        rescue Exception => error
          write_log("error en la extension #{extension.class}: #{error.class}: #{error.message}")
        end
      end
    end

    def write_log(message)
      @log.call(message) if @log && @log.respond_to?(:call)
    end

    def binary(text)
      P2P::Protocol.binary(text)
    end
  end
end
