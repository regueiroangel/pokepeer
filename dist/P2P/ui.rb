# PokePeer Online - interfaz visual del menu Online (Ruby 1.8.7 compatible).
#
# Dos partes:
#   * P2P::UI (siempre): logica pura que se prueba sin juego: textos de ayuda
#     de cada opcion, partir texto en lineas, estado del enlace para la
#     cabecera y la tarjeta, buscar el codigo de sala en un mensaje...
#   * Clases graficas (solo si existen Sprite/Bitmap/Viewport): fondo pixel
#     animado (P2P::UI::Backdrop), pantalla del menu (MenuView) y los dialogos
#     propios (Picker para elegir, Notice para leer).
#
# El arte (P2P/gfx/*.png) es propio y lo genera tools/gen_ui_art.rb. Lo que se
# reutiliza del juego son sus colores (pizarra, blanco y naranja del menu de
# pausa, Graphics/Pictures/DP Pause Menu), su fuente (pbSetSystemFont), su
# texto con sombra (pbDrawShadowText), sus sonidos y los sprites de
# personaje de cada entrenador. Si algo falla al montar la pantalla, el menu
# vuelve a las ventanas de siempre (menu.rb): nunca se queda sin menu.
module P2P
  module UI
    # Texto de ayuda (barra inferior / dialogos) de cada opcion, por NOMBRE.
    HELP = {
      "Combatir" => "Reta a tu amigo a un combate link.",
      "Intercambiar" => "Cambia Pok\303\251mon con tu amigo.",
      "Salir" => "Corta la conexi\303\263n y vuelve al juego.",
      "Crear sala online" => "Crea un c\303\263digo y p\303\241saselo a tu amigo por chat.",
      "Unirse online" => "Pega el c\303\263digo de sala que te pas\303\263 tu amigo.",
      "Crear sala LAN" => "Misma red o Tailscale: tu amigo se une por IP (puerto 45690).",
      "Unirse por IP:puerto" => "Escribe la IP del anfitri\303\263n (LAN o Tailscale).",
      "Volver" => "Sin conectar por ahora.",
      "Pegar codigo de vuelta" => "Pega el c\303\263digo que te devolvi\303\263 tu amigo.",
      "Crear sala nueva" => "Descarta este c\303\263digo y crea otro.",
      "Copiar mi codigo otra vez" => "Vuelve a copiar tu c\303\263digo al portapapeles.",
      "Cancelar" => "La sala sigue abierta esperando a tu amigo.",
      "Como estan" => "Cada Pok\303\251mon con su nivel de ahora.",
      "Todos a nivel 50" => "Equipos igualados a nivel 50.",
      "Todos a nivel 100" => "Equipos igualados a nivel 100.",
      "Aleatorio" => "6 Pok\303\251mon al azar cada uno, a nivel 50. En Z los dos equipos se generan a la vez; en A\303\261il cada jugador lleva el suyo.",
      "No retar" => "Vuelve al men\303\272 sin enviar el reto."
    } unless const_defined?(:HELP)

    # Nombre que se ensena (con tildes). El modelo sigue eligiendo por el
    # nombre interno (MenuModel::COMMANDS...), nunca por este.
    LABELS = {
      "Como estan" => "Como est\303\241n",
      "Pegar codigo de vuelta" => "Pegar c\303\263digo de vuelta",
      "Copiar mi codigo otra vez" => "Copiar mi c\303\263digo otra vez",
      "Si" => "S\303\255"
    } unless const_defined?(:LABELS)

    # Icono de cada opcion del menu principal (P2P/gfx/icon_<nombre>_a/b).
    ICONS = { "Combatir" => "battle", "Intercambiar" => "trade" } unless const_defined?(:ICONS)

    # Estado del enlace -> [texto de la cabecera, color]. Colores RGB.
    STATES = {
      :offline => ["Sin conexi\303\263n", [150, 156, 168]],
      :waiting => ["Sala abierta", [248, 192, 48]],
      :connecting => ["Conectando...", [248, 192, 48]],
      :connected => ["Conectado", [96, 224, 112]],
      :reconnecting => ["Reconectando...", [248, 160, 48]],
      :closed => ["Desconectado", [240, 88, 72]]
    } unless const_defined?(:STATES)

    # Codigo de sala (8 grupos de 4, alfabeto de LinkCode).
    CODE_RE = /[0-9A-Z]{4}(?:-[0-9A-Z]{4}){7}/ unless const_defined?(:CODE_RE)

    def self.help(name)
      HELP[name.to_s]
    end

    def self.label(name)
      LABELS[name.to_s] || name.to_s
    end

    # Ruta de un grafico propio: P2P/gfx/<nombre>.png (relativa al juego, como
    # la del preload; mkxp-z abre los graficos desde la carpeta del juego).
    def self.gfx_path(name)
      dir = (defined?(P2P::Loader) && P2P::Loader.respond_to?(:dir)) ? P2P::Loader.dir : "P2P"
      File.join(dir, "gfx", name.to_s + ".png")
    end

    # Graficos imprescindibles: sin ellos no se monta la pantalla nueva.
    REQUIRED = ["sky", "mountains", "city", "icon_logo"] unless const_defined?(:REQUIRED)

    def self.missing_gfx
      REQUIRED.reject { |name| File.exist?(gfx_path(name)) }
    end

    # Se puede montar la pantalla nueva (clases graficas + arte en su sitio).
    def self.available?
      return false unless defined?(P2P::UI::MenuView)
      return false unless defined?(::Sprite) && defined?(::Bitmap) && defined?(::Viewport)
      missing_gfx.empty?
    end

    # Caracteres UTF-8 (Ruby 1.8.7 no tiene String#chars con codificacion).
    def self.chars(text)
      text.to_s.scan(/./mu)
    end

    # Parte text en lineas que midan como mucho width segun measure (bloque
    # que devuelve el ancho de una cadena). Respeta los "\n" y corta una
    # palabra que no cabe ni sola (un codigo largo, una IP...).
    def self.wrap(text, width)
      lines = []
      text.to_s.split("\n", -1).each do |para|
        current = ""
        para.split(" ").each do |word|
          candidate = current.empty? ? word : current + " " + word
          if yield(candidate) <= width
            current = candidate
            next
          end
          lines << current unless current.empty?
          current = ""
          if yield(word) <= width
            current = word
          else
            piece = ""
            chars(word).each do |ch|
              if !piece.empty? && yield(piece + ch) > width
                lines << piece
                piece = ""
              end
              piece << ch
            end
            current = piece
          end
        end
        lines << current
      end
      lines.pop while lines.size > 1 && lines.last.empty?
      lines
    end

    # Recorta con "..." para que quepa en width.
    def self.ellipsis(text, width)
      text = text.to_s
      return text if yield(text) <= width
      out = ""
      chars(text).each do |ch|
        break if yield(out + ch + "...") > width
        out << ch
      end
      out + "..."
    end

    # Primer codigo de sala de un mensaje y el mensaje sin esa linea:
    # [codigo, resto] o [nil, texto].
    def self.split_code(text)
      text = text.to_s
      code = text[CODE_RE]
      return [nil, text] unless code
      rest = text.split("\n").map { |line| line.strip == code ? nil : line.sub(code, "").rstrip }
      [code, rest.compact.join("\n")]
    end

    # Codigo en dos lineas de 4 grupos (cabe grande en el dialogo).
    def self.code_lines(code)
      groups = code.to_s.split("-")
      return [code.to_s] if groups.size < 2
      half = (groups.size + 1) / 2
      [groups[0, half].join("-"), groups[half..-1].join("-")]
    end

    # Estado del enlace a partir del runtime (sin RGSS): :offline, :waiting,
    # :connecting, :connected, :reconnecting o :closed.
    def self.link_state(runtime)
      return :offline unless runtime
      session = runtime.respond_to?(:session) ? runtime.session : nil
      link = runtime.respond_to?(:link) ? runtime.link : nil
      if session
        return :reconnecting if link && link.respond_to?(:reconnecting?) && link.reconnecting?
        case session.state
        when :connected then return :connected
        when :handshaking then return :connecting
        else return :closed
        end
      end
      if link
        state = link.respond_to?(:state) ? link.state : nil
        return :waiting if state == :wait_code
        return :closed if state == :failed || state == :closed
        return :reconnecting if state == :reconnecting
        return :connecting
      end
      mode = runtime.respond_to?(:mode) ? runtime.mode : nil
      server = runtime.respond_to?(:server) ? runtime.server : nil
      return :waiting if mode == :host && server
      :offline
    end

    # El mensaje de la barra es una foto del momento en que se puso. Si se puso
    # sin conexion ("esperando jugador", "saludando al otro jugador...") deja de
    # ser verdad al conectar, y si era de una espera, tambien al cortarse. Los
    # mensajes puestos ya conectado (un reto enviado, p. ej.) se quedan.
    def self.message_expired?(set_in, now)
      case now
      when :connected then set_in != :connected && set_in != :reconnecting
      when :closed then set_in == :waiting || set_in == :connecting
      else false
      end
    end

    # Datos del otro jugador para la tarjeta de enlace (o nil).
    def self.peer_info(runtime)
      session = runtime && runtime.respond_to?(:session) ? runtime.session : nil
      return nil unless session && session.respond_to?(:peer) && session.peer
      peer = session.peer
      {
        :name => peer["name"].to_s,
        :trainertype => peer["trainertype"].to_i,
        :gender => peer["gender"].to_i,
        :mod => peer["mod"].to_s,
        :latency => session.respond_to?(:latency) ? session.latency : nil,
        :via => (runtime.respond_to?(:link) && runtime.link) ? "enlace directo" : "LAN/IP"
      }
    end

    # Tildes y signos en lo que se ensena. Los textos del modelo y del
    # runtime van sin tildes (los tests y el log los buscan asi); la pantalla
    # los muestra en buen castellano.
    PRETTY = [
      [/\bcodigo/, "c\303\263digo"], [/\bCodigo/, "C\303\263digo"],
      [/\bconexion/, "conexi\303\263n"], [/\bConexion/, "Conexi\303\263n"],
      [/\bdireccion/, "direcci\303\263n"], [/\bopcion/, "opci\303\263n"],
      [/\bDespues\b/, "Despu\303\251s"], [/\bdespues\b/, "despu\303\251s"],
      [/\bMandaselo\b/, "M\303\241ndaselo"], [/\bconectate\b/, "con\303\251ctate"],
      [/\bPokemon\b/, "Pok\303\251mon"], [/\baqui\b/, "aqu\303\255"],
      [/\btodavia\b/, "todav\303\255a"], [/\btambien\b/, "tambi\303\251n"],
      [/\besta copiado\b/, "est\303\241 copiado"], [/\bretiro el reto\b/, "retir\303\263 el reto"],
      [/\bpublica\b/, "p\303\272blica"], [/\bUltimo\b/, "\303\232ltimo"],
      [/\bquereis\b/, "quer\303\251is"], [/\302\277Como\b/, "\302\277C\303\263mo"],
      [/(\A|\. |\n)Como quieres/, "\\1\302\277C\303\263mo quieres"],
      [/\bComo estan\b/, "Como est\303\241n"],
      [/\bNo se envio ningun\b/, "No se envi\303\263 ning\303\272n"]
    ] unless const_defined?(:PRETTY)

    def self.pretty(text)
      out = text.to_s.dup
      PRETTY.each { |re, rep| out = out.gsub(re, rep) }
      out
    end

    # Texto corto encima del enlace entre los dos entrenadores.
    def self.stage_label(state, info = nil)
      case state
      when :connected
        info && info[:latency] ? "#{info[:latency]} ms" : "midiendo..."
      when :waiting then "esperando"
      when :connecting then "conectando..."
      when :reconnecting then "reconectando..."
      when :closed then "sin enlace"
      else ""
      end
    end

    # Barras de cobertura (0-4) segun la latencia en ms.
    def self.signal_bars(latency)
      return 0 if latency.nil?
      ms = latency.to_i
      return 4 if ms < 60
      return 3 if ms < 120
      return 2 if ms < 220
      1
    end

    # Texto del candado: [cifrada?, texto], o nil sin conexion. Solo el enlace
    # por codigos va cifrado; por LAN o IP:puerto los datos viajan tal cual.
    def self.security_label(runtime, state = nil)
      state ||= link_state(runtime)
      return nil if state == :offline || state == :closed
      if runtime.respond_to?(:link) && runtime.link
        [true, "Conexi\303\263n directa y cifrada"]
      else
        [false, "LAN/IP: conexi\303\263n sin cifrar"]
      end
    end

    # Lineas de detalle de la tarjeta de enlace segun el estado.
    def self.link_lines(runtime, state = nil)
      state ||= link_state(runtime)
      info = peer_info(runtime)
      case state
      when :connected
        lines = []
        if info
          lines << (info[:latency] ? "Latencia: #{info[:latency]} ms" : "Latencia: midiendo...")
          lines << "V\303\255a: #{info[:via]}"
          # La version no se repite: la de los dos es la misma (el saludo
          # rechaza otra) y ya sale en la cabecera del menu.
        end
        lines
      when :offline
        ["Elige Combatir o Intercambiar y te ayudo a conectar."]
      else
        text = runtime && runtime.respond_to?(:status) ? runtime.status.to_s : ""
        # Quitar el prefijo tecnico "online: " de los estados del enlace.
        text.split("\n").map { |line| line.sub(/\Aonline: /, "").sub(/\AEstado: /, "") }
      end
    end
  end
end

if defined?(Sprite) && defined?(Bitmap) && defined?(Viewport) && defined?(Color)
  module P2P
    module UI
      # Colores del menu de pausa del juego (DP Pause Menu, medidos).
      SLATE    = [49, 59, 71, 220] unless const_defined?(:SLATE)
      SLATE_HI = [70, 84, 100, 236] unless const_defined?(:SLATE_HI)
      INK      = [24, 28, 36, 236] unless const_defined?(:INK)
      GREY     = [82, 82, 82, 255] unless const_defined?(:GREY)
      WHITE    = [255, 255, 255, 255] unless const_defined?(:WHITE)
      ORANGE   = [255, 107, 16, 255] unless const_defined?(:ORANGE)
      TEXT     = [250, 250, 250, 255] unless const_defined?(:TEXT)
      SHADOW   = [75, 75, 75, 255] unless const_defined?(:SHADOW)
      SOFT     = [198, 210, 226, 255] unless const_defined?(:SOFT)
      SOFT_SH  = [36, 42, 54, 255] unless const_defined?(:SOFT_SH)
      Z_BASE   = 90000 unless const_defined?(:Z_BASE)

      def self.color(rgba)
        Color.new(rgba[0], rgba[1], rgba[2], rgba[3] || 255)
      end

      def self.clear_color
        Color.new(0, 0, 0, 0)
      end

      def self.load_bitmap(name)
        path = gfx_path(name)
        return nil unless File.exist?(path)
        Bitmap.new(path)
      rescue Exception => error
        log("no se pudo cargar #{path}: #{error.class}: #{error.message}")
        nil
      end

      def self.log(message)
        P2P::Loader.boot_log("UI: " + message.to_s) if defined?(P2P::Loader)
      rescue Exception
      end

      # Fuente del sistema del juego (Power Green); la pequena para detalles.
      def self.font(bitmap, kind = :normal)
        if kind == :small
          if defined?(pbSetSmallFont)
            pbSetSmallFont(bitmap)
          else
            bitmap.font.size = 20
          end
        elsif defined?(pbSetSystemFont)
          pbSetSystemFont(bitmap)
        else
          bitmap.font.size = 26
        end
      rescue Exception
      end

      def self.width_of(bitmap, text)
        bitmap.text_size(text.to_s).width
      rescue Exception
        text.to_s.size * 10
      end

      # Texto con la sombra del juego (pbDrawShadowText, 051 - SpriteWindow).
      def self.text(bitmap, str, x, y, w, base = TEXT, shadow = SHADOW, align = 0)
        h = 32
        begin
          h = bitmap.text_size(str.to_s).height + 4
        rescue Exception
        end
        if defined?(pbDrawShadowText)
          pbDrawShadowText(bitmap, x, y, w, h, str.to_s, color(base), shadow ? color(shadow) : nil, align)
        else
          if shadow
            bitmap.font.color = color(shadow)
            bitmap.draw_text(x + 2, y + 2, w, h, str.to_s, align)
          end
          bitmap.font.color = color(base)
          bitmap.draw_text(x, y, w, h, str.to_s, align)
        end
      end

      # Panel del juego: borde gris por fuera, blanco por dentro, esquinas
      # recortadas de 2 px y relleno pizarra translucido.
      def self.panel(bitmap, x, y, w, h, fill = SLATE, inner = WHITE)
        bitmap.fill_rect(x + 2, y, w - 4, h, color(GREY))
        bitmap.fill_rect(x, y + 2, w, h - 4, color(GREY))
        bitmap.fill_rect(x + 4, y + 2, w - 8, h - 4, color(inner))
        bitmap.fill_rect(x + 2, y + 4, w - 4, h - 8, color(inner))
        bitmap.fill_rect(x + 4, y + 4, w - 8, h - 8, color(fill))
      end

      # Marco naranja del selector del juego (4 px, esquinas recortadas).
      def self.selector_bitmap(w, h)
        b = Bitmap.new(w, h)
        b.fill_rect(2, 0, w - 4, h, color(ORANGE))
        b.fill_rect(0, 2, w, h - 4, color(ORANGE))
        b.fill_rect(4, 4, w - 8, h - 8, clear_color)
        # Brillo de 2 px arriba a la izquierda: se lee como pieza de DS.
        b.fill_rect(4, 2, w / 3, 2, color([255, 170, 96, 255]))
        b
      end

      # Circulo pixelado (LED de estado, sombras).
      def self.disc(bitmap, cx, cy, r, rgba)
        c = color(rgba)
        (-r).upto(r) do |dy|
          half = Math.sqrt([r * r - dy * dy, 0].max).round
          bitmap.fill_rect(cx - half, cy + dy, half * 2, 1, c)
        end
      end

      def self.play(kind)
        case kind
        when :cursor then pbPlayCursorSE if defined?(pbPlayCursorSE)
        when :decision then pbPlayDecisionSE if defined?(pbPlayDecisionSE)
        when :cancel then pbPlayCancelSE if defined?(pbPlayCancelSE)
        when :buzzer then pbPlayBuzzerSE if defined?(pbPlayBuzzerSE)
        end
      rescue Exception
      end

      def self.repeat?(button)
        Input.respond_to?(:repeat?) ? Input.repeat?(button) : Input.trigger?(button)
      end

      def self.button(name)
        Input.const_defined?(name) ? Input.const_get(name) : nil
      end

      def self.pressed?(name)
        b = button(name)
        b ? repeat?(b) : false
      end

      def self.triggered?(name)
        b = button(name)
        b ? Input.trigger?(b) : false
      end

      # Raton del juego ($mouse del menu de pausa), si lo hay.
      def self.mouse_in?(x, y, w, h)
        return false unless defined?($mouse) && $mouse && $mouse.respond_to?(:inArea?)
        $mouse.inArea?(x, y, w, h)
      rescue Exception
        false
      end

      def self.mouse_click?
        return false unless defined?($mouse) && $mouse && $mouse.respond_to?(:click?)
        $mouse.click?
      rescue Exception
        false
      end

      # Charset de caminar del entrenador de este jugador (como la pantalla
      # de nombre, 054 - TextEntry.rb:882-888) o el del mapa.
      def self.own_charset
        begin
          if defined?(pbGetMetadata) && defined?(MetadataPlayerA) && $PokemonGlobal
            meta = pbGetMetadata(0, MetadataPlayerA + $PokemonGlobal.playerID)
            if meta
              name = defined?(pbGetPlayerCharset) ? pbGetPlayerCharset(meta, 1) : meta[1]
              return name if name && !name.to_s.empty?
            end
          end
        rescue Exception
        end
        begin
          return $game_player.character_name if $game_player && !$game_player.character_name.to_s.empty?
        rescue Exception
        end
        nil
      end

      # Charset del otro jugador por su tipo de entrenador (viaja en HELLO):
      # el de la entrada PlayerX de metadata.txt con ese tipo.
      def self.charset_for(trainertype)
        data = P2P::Game.player_metadata_for(trainertype)
        return data.walk_charset if data && !data.walk_charset.to_s.empty?
        return nil unless defined?(pbGetMetadata) && defined?(MetadataPlayerA)
        8.times do |i|
          meta = nil
          begin
            meta = pbGetMetadata(0, MetadataPlayerA + i)
          rescue Exception
          end
          next unless meta && meta[0]
          return meta[1] if meta[0].to_i == trainertype.to_i && !meta[1].to_s.empty?
        end
        nil
      end

      def self.character_bitmap(name)
        return nil if name.nil? || name.to_s.empty?
        path = "Graphics/Characters/" + name.to_s
        path = pbResolveBitmap(path) if defined?(pbResolveBitmap)
        return nil unless path
        Bitmap.new(path)
      rescue Exception => error
        log("charset #{name}: #{error.class}: #{error.message}")
        nil
      end

      # -----------------------------------------------------------------------
      # Fondo animado: cielo, estrellas que parpadean, nubes, montanas y ciudad
      # con parallax, ondas en la antena y alguna estrella fugaz.
      # -----------------------------------------------------------------------
      class Backdrop
        def initialize(viewport)
          @viewport = viewport
          @bitmaps = {}
          @sprites = []
          @strips = []
          @frame = 0
          w = Graphics.width
          h = Graphics.height
          @sky = sprite("sky", 0, 0, 0)
          if @sky && @sky.bitmap && (@sky.bitmap.width < w || @sky.bitmap.height < h)
            @sky.zoom_x = w / @sky.bitmap.width.to_f
            @sky.zoom_y = h / @sky.bitmap.height.to_f
          end
          @stars = []
          ["stars_a", "stars_b", "stars_c"].each_with_index do |name, i|
            s = sprite(name, 0, 0, 1)
            @stars << [s, i * 40] if s
          end
          @sparkles = []
          [[96, 40, 0], [300, 74, 70], [44, 150, 140], [430, 160, 30]].each do |x, y, phase|
            s = sprite("sparkle", x, y, 2)
            next unless s
            s.ox = s.bitmap.width / 2
            s.oy = s.bitmap.height / 2
            @sparkles << [s, phase]
          end
          strip("clouds", 128, 0.25, 3, 200)
          strip("mountains", h - 160, 0.12, 4)
          @city = strip("city", h - 144, 0.4, 5)
          @waves = sprite("waves", 0, 0, 6)
          if @waves
            @waves.src_rect.set(0, 0, @waves.bitmap.width / 3, @waves.bitmap.height)
            @waves.ox = @waves.bitmap.width / 6
            @waves.oy = @waves.bitmap.height - 4
          end
          @shoot = sprite("shooting", -80, 0, 2)
          @shoot.opacity = 0 if @shoot
        end

        def bitmap(name)
          @bitmaps[name] = P2P::UI.load_bitmap(name) unless @bitmaps.has_key?(name)
          @bitmaps[name]
        end

        def sprite(name, x, y, z)
          b = bitmap(name)
          return nil unless b
          s = Sprite.new(@viewport)
          s.bitmap = b
          s.x = x
          s.y = y
          s.z = z
          @sprites << s
          s
        end

        # Capa que se repite en horizontal: dos sprites que se van turnando.
        def strip(name, y, speed, z, opacity = 255)
          b = bitmap(name)
          return nil unless b
          pair = []
          2.times do
            s = Sprite.new(@viewport)
            s.bitmap = b
            s.y = y
            s.z = z
            s.opacity = opacity
            @sprites << s
            pair << s
          end
          entry = { :sprites => pair, :speed => speed, :offset => 0.0, :width => b.width }
          @strips << entry
          entry
        end

        def update
          @frame += 1
          @strips.each do |st|
            st[:offset] = (st[:offset] + st[:speed]) % st[:width]
            x = -st[:offset].to_i
            st[:sprites][0].x = x
            st[:sprites][1].x = x + st[:width]
          end
          @stars.each do |s, phase|
            t = (@frame + phase) % 120
            s.opacity = 150 + (105 * (1 + Math.sin(t * Math::PI / 60.0)) / 2).to_i
          end
          @sparkles.each do |s, phase|
            t = (@frame + phase) % 180
            if t < 30
              v = Math.sin(t * Math::PI / 30.0)
              s.opacity = (255 * v).to_i
              s.zoom_x = s.zoom_y = 0.5 + v * 0.5
            else
              s.opacity = 0
            end
          end
          update_waves
          update_shooting
        end

        # Ondas sobre la baliza de la torre (x 128 del arte = 256 en pantalla).
        def update_waves
          return unless @waves && @city
          x = 256 - @city[:offset].to_i
          x += @city[:width] if x < -40
          @waves.x = x
          @waves.y = @city[:sprites][0].y
          f = (@frame / 14) % 4
          if f == 3
            @waves.opacity = 0
          else
            @waves.opacity = 230
            fw = @waves.bitmap.width / 3
            @waves.src_rect.set(f * fw, 0, fw, @waves.bitmap.height)
          end
        end

        def update_shooting
          return unless @shoot
          t = @frame % 420
          if t == 300
            @shoot.x = 40 + (@frame / 420 * 97) % 260
            @shoot.y = 70 + (@frame / 420 * 31) % 50
          end
          if t >= 300 && t < 330
            @shoot.x += 7
            @shoot.y -= 3
            @shoot.opacity = t < 318 ? 255 : (330 - t) * 21
          else
            @shoot.opacity = 0
          end
        end

        def dispose
          @sprites.each { |s| s.dispose unless s.disposed? }
          @sprites = []
          @bitmaps.each_value { |b| b.dispose if b && !b.disposed? }
          @bitmaps = {}
        end
      end

      # -----------------------------------------------------------------------
      # Personaje que camina en el sitio (charset de 4x4 del juego).
      # dir: 0 abajo, 1 izquierda, 2 derecha, 3 arriba (filas del charset).
      # -----------------------------------------------------------------------
      class Walker
        attr_reader :sprite

        def initialize(viewport, charset, dir, z)
          @bitmap = P2P::UI.character_bitmap(charset)
          @sprite = Sprite.new(viewport)
          @sprite.z = z
          @dir = dir
          @frame = 0
          @walking = false
          if @bitmap
            @sprite.bitmap = @bitmap
            @fw = @bitmap.width / 4
            @fh = @bitmap.height / 4
            @sprite.ox = @fw / 2
            @sprite.oy = @fh
            set_frame(0)
          end
        end

        def ok?
          !@bitmap.nil?
        end

        def walking=(value)
          @walking = value
        end

        def set_frame(i)
          return unless @bitmap
          @sprite.src_rect.set(i * @fw, @dir * @fh, @fw, @fh)
        end

        def update
          return unless @bitmap
          @frame += 1
          set_frame(@walking ? (@frame / 8) % 4 : 0)
        end

        def dispose
          @sprite.dispose unless @sprite.disposed?
          @bitmap.dispose if @bitmap && !@bitmap.disposed?
        end
      end

      # -----------------------------------------------------------------------
      # Pantalla del menu Online
      #
      #   +--------------------------------------------------------------+
      #   | (logo) Online  PokePeer x.y.z               ( * Conectado )   |
      #   +--------------------------------------------------------------+
      #   | [##] Combatir             |  Enlace                          |
      #   |      Combate link         |   (Tu) --o--o--o-- (amigo)       |
      #   | [<>] Intercambiar         |   Angel        Serena            |
      #   |      Cambia Pokemon       |  ------------------------------  |
      #   | [<-] Salir                |  Latencia: 32 ms         ||||    |
      #   |      Corta la conexion    |  Via: enlace directo             |
      #   |  ...  franja de fondo pixel: montanas, ciudad y torre  ...    |
      #   | [ descripcion de la opcion o mensaje del menu ]               |
      #   | candado y tipo de conexion                 [C] Aceptar [X] .. |
      #   +--------------------------------------------------------------+
      # Los paneles son translucidos: el cielo y la ciudad se ven a traves.
      # -----------------------------------------------------------------------
      class MenuView
        attr_reader :index, :viewport, :backdrop

        HEADER_H = 42
        CARD_X = 16
        CARD_Y = 54
        CARD_H = 64
        CARD_GAP = 8
        INTRO_FRAMES = 18
        # Pies de los entrenadores dentro de la tarjeta de enlace.
        FEET = 100
        # Paneles algo mas translucidos que los del menu de pausa: se ve el fondo.
        CARD_FILL = [49, 59, 71, 186]
        CARD_FILL_HI = [70, 84, 100, 214]
        # Subtitulo corto de cada tarjeta (la ayuda completa va abajo).
        SUBTITLES = {
          "Combatir" => "Combate link",
          "Intercambiar" => "Cambia Pok\303\251mon",
          "Salir" => "Corta la conexi\303\263n"
        }

        # commands: nombres internos (MenuModel::COMMANDS).
        def initialize(commands, runtime, version = "")
          @commands = commands
          @runtime = runtime
          @version = version.to_s
          @index = 0
          @frame = 0
          @clicked = false
          @message = nil
          @intro = 0
          @w = Graphics.width
          @h = Graphics.height
          @card_w = (@w * 0.53).to_i
          @link_x = CARD_X + @card_w + 12
          @link_w = @w - 16 - @link_x
          @sprites = {}
          @bitmaps = []
          @viewport = Viewport.new(0, 0, @w, @h)
          @viewport.z = Z_BASE
          begin
            @backdrop = Backdrop.new(@viewport)
            build_header
            build_cards
            build_link_card
            build_message
            build_hints
            refresh_link(true)
            update_layout
          rescue Exception
            # Que no quede nada a medias en pantalla: menu.rb usara las
            # ventanas de siempre.
            begin
              dispose
            rescue Exception
            end
            raise
          end
        end

        # Ya termino la entrada animada (antes no se aceptan pulsaciones).
        def ready?
          @intro >= INTRO_FRAMES
        end

        def own_bitmap(w, h)
          b = Bitmap.new(w, h)
          @bitmaps << b
          b
        end

        def add(key, bitmap, x, y, z)
          s = Sprite.new(@viewport)
          s.bitmap = bitmap
          s.x = x
          s.y = y
          s.z = z
          @sprites[key] = s
          s
        end

        def card_y(i)
          CARD_Y + i * (CARD_H + CARD_GAP)
        end

        def cards_bottom
          card_y(@commands.size - 1) + CARD_H
        end

        # --- cabecera ---------------------------------------------------------
        def build_header
          b = own_bitmap(@w, HEADER_H)
          b.fill_rect(0, 0, @w, HEADER_H - 4, P2P::UI.color([26, 30, 46, 214]))
          b.fill_rect(0, HEADER_H - 4, @w, 2, P2P::UI.color(WHITE))
          b.fill_rect(0, HEADER_H - 2, @w, 2, P2P::UI.color(GREY))
          logo = P2P::UI.load_bitmap("icon_logo")
          if logo
            b.blt(8, (HEADER_H - 4 - logo.height) / 2, logo, logo.rect)
            logo.dispose
          end
          P2P::UI.font(b)
          P2P::UI.text(b, "Online", 54, 2, 120, TEXT, SHADOW)
          tw = P2P::UI.width_of(b, "Online")
          P2P::UI.font(b, :small)
          P2P::UI.text(b, "PokePeer " + @version, 54 + tw + 12, 8, 170, SOFT, SOFT_SH)
          add(:header, b, 0, 0, 20)
          # Pastilla de estado (se redibuja al cambiar) y su LED (parpadea).
          @pill = own_bitmap(176, 28)
          add(:pill, @pill, @w - 176 - 10, 6, 21)
          add(:led, own_bitmap(14, 14), 0, 0, 22)
        end

        def draw_pill(state)
          label, rgb = P2P::UI::STATES[state] || P2P::UI::STATES[:offline]
          b = @pill
          b.clear
          P2P::UI.font(b, :small)
          tw = P2P::UI.width_of(b, label)
          pw = [tw + 42, b.width].min
          px = b.width - pw
          b.fill_rect(px + 2, 0, pw - 4, b.height, P2P::UI.color(GREY))
          b.fill_rect(px, 2, pw, b.height - 4, P2P::UI.color(GREY))
          b.fill_rect(px + 2, 2, pw - 4, b.height - 4, P2P::UI.color(INK))
          P2P::UI.text(b, label, px + 30, 1, pw - 34, TEXT, SHADOW)
          led = @sprites[:led].bitmap
          led.clear
          P2P::UI.disc(led, 7, 7, 6, [rgb[0] / 3, rgb[1] / 3, rgb[2] / 3, 255])
          P2P::UI.disc(led, 7, 7, 5, rgb + [255])
          led.fill_rect(4, 4, 3, 2, P2P::UI.color([255, 255, 255, 200]))
          @led_dx = px + 10
          @led_blink = (state == :waiting || state == :connecting || state == :reconnecting)
        end

        # --- tarjetas de opciones ----------------------------------------------
        def build_cards
          @cards = []
          @icons = []
          @commands.each_with_index do |name, i|
            b = own_bitmap(@card_w, CARD_H)
            add("card#{i}", b, CARD_X, card_y(i), 10)
            @cards << b
            icon = Sprite.new(@viewport)
            icon.z = 12
            @sprites["icon#{i}"] = icon
            a, s = load_icons(name)
            @icons << [icon, a, s]
          end
          @selector = P2P::UI.selector_bitmap(@card_w + 8, CARD_H + 8)
          @bitmaps << @selector
          add(:selector, @selector, CARD_X - 4, CARD_Y - 4, 11)
          @sel_y = (CARD_Y - 4).to_f
          draw_cards
        end

        # [gris, color] del icono de una opcion: los propios (P2P/gfx) o, para
        # Salir, el del menu de pausa del juego (DP Pause Menu/exitA/exitB).
        def load_icons(name)
          key = P2P::UI::ICONS[name]
          pair = []
          if key
            pair = [P2P::UI.load_bitmap("icon_#{key}_a"), P2P::UI.load_bitmap("icon_#{key}_b")]
          elsif name == "Salir"
            pair = [game_picture("DP Pause Menu/exitA"), game_picture("DP Pause Menu/exitB")]
          end
          pair.each { |b| @bitmaps << b if b }
          [pair[0], pair[1]]
        end

        def game_picture(name)
          path = "Graphics/Pictures/" + name
          path = pbResolveBitmap(path) if defined?(pbResolveBitmap)
          return nil unless path
          Bitmap.new(path)
        rescue Exception
          nil
        end

        def draw_cards
          @commands.each_with_index do |name, i|
            b = @cards[i]
            b.clear
            selected = (i == @index)
            P2P::UI.panel(b, 0, 0, b.width, b.height, selected ? CARD_FILL_HI : CARD_FILL)
            P2P::UI.font(b)
            P2P::UI.text(b, P2P::UI.label(name), 62, 4, b.width - 70, TEXT, SHADOW)
            sub = SUBTITLES[name]
            if sub
              P2P::UI.font(b, :small)
              sub = P2P::UI.ellipsis(sub, b.width - 74) { |s| P2P::UI.width_of(b, s) }
              P2P::UI.text(b, sub, 62, 34, b.width - 70, selected ? [255, 200, 150, 255] : SOFT, SOFT_SH)
            end
            icon, a, s = @icons[i]
            bm = selected ? (s || a) : (a || s)
            icon.bitmap = bm
            if bm
              icon.ox = bm.width / 2
              icon.oy = bm.height / 2
            end
            icon.angle = 0
            icon.zoom_x = icon.zoom_y = 1.0
          end
          @wobble = 0
          @pop = 0
        end

        # --- tarjeta de enlace ------------------------------------------------
        def build_link_card
          @link_h = cards_bottom - CARD_Y
          @link_bitmap = own_bitmap(@link_w, @link_h)
          add(:link, @link_bitmap, @link_x, CARD_Y, 10)
          @me = Walker.new(@viewport, P2P::UI.own_charset, 2, 13)
          @peer = nil
          @dots = own_bitmap(@link_w, 12)
          add(:dots, @dots, @link_x, 0, 13)
          q = own_bitmap(24, 30)
          P2P::UI.font(q)
          P2P::UI.text(q, "?", 0, -2, 24, TEXT, SHADOW, 1)
          add(:question, q, 0, 0, 14)
        end

        def ensure_peer(info)
          own = P2P::UI.charset_for(info[:trainertype]) if info
          charset = own || P2P::UI.own_charset
          silhouette = own.nil?
          key = [charset, silhouette, !info.nil?]
          return if @peer && @peer_key == key
          @peer.dispose if @peer
          @peer = Walker.new(@viewport, charset, 1, 13)
          @peer_key = key
          @peer.sprite.color = Color.new(22, 20, 44, 255) if silhouette
        end

        def peer_alpha
          return 255 unless @peer_key && @peer_key[1]
          @peer_key[2] ? 230 : 150
        end

        def refresh_link(force = false)
          state = P2P::UI.link_state(@runtime)
          info = P2P::UI.peer_info(@runtime)
          lines = P2P::UI.link_lines(@runtime, state).map { |l| P2P::UI.pretty(l) }
          sig = [state, info ? [info[:name], info[:latency], info[:trainertype]] : nil, lines]
          return if !force && sig == @link_sig
          @link_sig = sig
          @state = state
          draw_lock if @lock_bitmap
          live = (state == :connected || state == :reconnecting) ? info : nil
          draw_pill(state)
          ensure_peer(live)
          @sprites[:question].visible = live.nil?
          @me.walking = (state == :connected)
          @peer.walking = (state == :connected) if @peer
          draw_link_card(state, info, live, lines)
        end

        def draw_link_card(state, info, live, lines)
          b = @link_bitmap
          b.clear
          P2P::UI.panel(b, 0, 0, b.width, b.height, CARD_FILL)
          P2P::UI.font(b, :small)
          P2P::UI.text(b, "Enlace", 12, 3, b.width - 24, SOFT, SOFT_SH)
          b.fill_rect(10, 28, b.width - 20, 2, P2P::UI.color([255, 255, 255, 60]))
          # Sombra bajo cada entrenador.
          [b.width / 4, b.width * 3 / 4].each do |cx|
            b.fill_rect(cx - 16, FEET - 3, 32, 4, P2P::UI.color([0, 0, 0, 80]))
            b.fill_rect(cx - 12, FEET - 5, 24, 8, P2P::UI.color([0, 0, 0, 50]))
          end
          me = "T\303\272"
          begin
            me = $Trainer.name.to_s if defined?($Trainer) && $Trainer && !$Trainer.name.to_s.empty?
          rescue Exception
          end
          other = live && !live[:name].empty? ? live[:name] : "???"
          half = b.width / 2 - 8
          [[me, 4], [other, b.width / 2 + 4]].each do |name, x|
            n = P2P::UI.ellipsis(name, half) { |s| P2P::UI.width_of(b, s) }
            P2P::UI.text(b, n, x, FEET + 1, half, TEXT, SHADOW, 1)
          end
          top = FEET + 30
          b.fill_rect(10, top, b.width - 20, 2, P2P::UI.color([255, 255, 255, 60]))
          y = top + 4
          wrapped = []
          lines.each do |line|
            P2P::UI.wrap(line, b.width - 24) { |s| P2P::UI.width_of(b, s) }.each { |l| wrapped << l }
          end
          max = [((b.height - y - 4) / 22).to_i, 1].max
          wrapped[0, max].each_with_index do |line, i|
            P2P::UI.text(b, line, 12, y + i * 22, b.width - 24,
                         i == 0 ? TEXT : SOFT, i == 0 ? SHADOW : SOFT_SH)
          end
          if state == :connected && info
            draw_bars(b, b.width - 36, y + 3, P2P::UI.signal_bars(info[:latency]))
          end
        end

        def draw_bars(b, x, y, n)
          4.times do |i|
            h = 4 + i * 4
            c = i < n ? [96, 224, 112, 255] : [255, 255, 255, 60]
            b.fill_rect(x + i * 6, y + 16 - h, 4, h, P2P::UI.color(c))
          end
        end

        # Puntos animados entre los dos entrenadores.
        def draw_dots
          b = @dots
          b.clear
          rgb = (P2P::UI::STATES[@state] || P2P::UI::STATES[:offline])[1]
          n = 5
          gap = 10
          x0 = (b.width - (n - 1) * gap - 6) / 2
          n.times do |i|
            on = case @state
                 when :connected
                   pos = (@frame / 5) % (n * 2 - 2)
                   pos = n * 2 - 2 - pos if pos >= n
                   i == pos
                 when :waiting, :reconnecting, :connecting
                   ((@frame / 10) + i) % 3 == 0
                 else
                   false
                 end
            c = on ? rgb + [255] : [rgb[0] / 2 + 30, rgb[1] / 2 + 30, rgb[2] / 2 + 30, 200]
            size = on ? 6 : 4
            off = on ? 0 : 1
            b.fill_rect(x0 + i * gap + off, 3 + off, size, size, P2P::UI.color(c))
          end
          if @state == :offline || @state == :closed
            cx = b.width / 2
            red = P2P::UI.color([240, 88, 72, 255])
            5.times do |k|
              b.fill_rect(cx - 5 + k * 2, 1 + k * 2, 2, 2, red)
              b.fill_rect(cx + 3 - k * 2, 1 + k * 2, 2, 2, red)
            end
          end
        end

        # --- barra inferior: ayuda de la opcion o mensaje del menu ------------
        def build_message
          @msg_h = 58
          @msg_y = @h - 32 - @msg_h
          @message_bitmap = own_bitmap(@w - 32, @msg_h)
          add(:message, @message_bitmap, 16, @msg_y, 10)
          draw_message
        end

        def message=(text)
          text = text.to_s
          text = nil if text.strip.empty?
          @message_state = P2P::UI.link_state(@runtime)
          return if text == @message
          @message = text
          draw_message
        end

        def message
          @message
        end

        # Mensaje del menu, combate en curso o ayuda de la opcion elegida.
        def main_line
          return @message if @message
          battle = battle_line
          return battle if battle
          P2P::UI.help(@commands[@index]).to_s
        end

        def battle_line
          return nil unless defined?(P2P::BattleNet) && P2P::BattleNet.respond_to?(:link)
          link = P2P::BattleNet.link
          session = @runtime.respond_to?(:session) ? @runtime.session : nil
          return nil unless link && session && link.session.equal?(session)
          link.status_text
        rescue Exception
          nil
        end

        def draw_message
          b = @message_bitmap
          b.clear
          P2P::UI.panel(b, 0, 0, b.width, b.height, INK)
          P2P::UI.font(b, :small)
          tw = b.width - 28
          lines = P2P::UI.wrap(P2P::UI.pretty(main_line), tw) { |s| P2P::UI.width_of(b, s) }
          if lines.size > 2
            lines = lines[0, 2]
            lines[-1] = P2P::UI.ellipsis(lines[-1] + " ...", tw) { |s| P2P::UI.width_of(b, s) }
          end
          top = (b.height - lines.size * 22) / 2 - 3
          lines.each_with_index do |line, i|
            P2P::UI.text(b, line, 14, top + i * 22, tw, TEXT, SHADOW)
          end
          @drawn_main = main_line
        end

        def build_hints
          b = own_bitmap(@w, 28)
          P2P::UI.font(b, :small)
          x = @w - 16
          [["X", "Volver"], ["C", "Aceptar"]].each do |key, label|
            lw = P2P::UI.width_of(b, label)
            x -= lw
            P2P::UI.text(b, label, x, 1, lw + 4, TEXT, SHADOW)
            x -= 26
            P2P::UI.panel(b, x, 3, 22, 22, [235, 235, 240, 255], [255, 255, 255, 255])
            P2P::UI.text(b, key, x, 1, 22, [40, 40, 48, 255], nil, 1)
            x -= 16
          end
          add(:hints, b, 0, @h - 30, 10)
          @lock_bitmap = own_bitmap(260, 28)
          add(:lock, @lock_bitmap, 16, @h - 30, 11)
          draw_lock
        end

        # Candado cerrado (cifrada) o abierto (LAN/IP); nada sin conexion.
        def draw_lock
          label = P2P::UI.security_label(@runtime)
          return if @lock_drawn == [label]
          @lock_drawn = [label]
          b = @lock_bitmap
          b.clear
          return unless label
          lock = P2P::UI.color(SOFT)
          b.fill_rect(4, 13, 12, 9, lock)
          b.fill_rect(6, 7, 2, 6, lock)
          b.fill_rect(12, 7, 2, label[0] ? 6 : 3, lock)
          b.fill_rect(6, 6, 8, 2, lock)
          b.fill_rect(9, 16, 2, 3, P2P::UI.color(INK))
          P2P::UI.font(b, :small)
          P2P::UI.text(b, label[1], 22, 1, 236, SOFT, SOFT_SH)
        end

        # --- bucle -------------------------------------------------------------
        def clicked?
          c = @clicked
          @clicked = false
          c
        end

        # input = false en los dialogos: solo anima.
        def update(input = true)
          @frame += 1
          @backdrop.update
          handle_input if input && ready?
          animate
          refresh_link
          @message = nil if @message && P2P::UI.message_expired?(@message_state, @state)
          draw_message if main_line != @drawn_main
          update_layout
        end

        def handle_input
          old = @index
          if P2P::UI.pressed?(:DOWN)
            @index = (@index + 1) % @commands.size
          elsif P2P::UI.pressed?(:UP)
            @index = (@index - 1) % @commands.size
          end
          @commands.size.times do |i|
            if P2P::UI.mouse_in?(CARD_X, card_y(i), @card_w, CARD_H)
              @index = i if i != @index
              @clicked = true if P2P::UI.mouse_click?
            end
          end
          select(@index, old) if @index != old
        end

        def select(index, old = nil)
          @index = index
          P2P::UI.play(:cursor) if old
          @message = nil
          draw_cards
          draw_message
        end

        def animate
          # Selector: se desliza hasta la tarjeta y respira.
          target = card_y(@index) - 4
          @sel_y += (target - @sel_y) * 0.4
          @sel_y = target.to_f if (target - @sel_y).abs < 0.5
          @sprites[:selector].opacity = 200 + (55 * (1 + Math.sin(@frame * Math::PI / 30.0)) / 2).to_i
          # Icono elegido: pequeno salto y balanceo, como el menu de pausa.
          icon = @icons[@index] ? @icons[@index][0] : nil
          if icon
            @pop += 1
            if @pop <= 4
              icon.zoom_x = icon.zoom_y = 1.0 + 0.05 * @pop
            elsif @pop <= 8
              icon.zoom_x = icon.zoom_y = 1.2 - 0.05 * (@pop - 4)
            else
              @wobble = (@wobble + 1) % 24
              icon.angle = case @wobble
                           when 0..5 then -2 * (@wobble + 1)
                           when 6..17 then -12 + 2 * (@wobble - 5)
                           else 12 - 2 * (@wobble - 17)
                           end
            end
          end
          @me.update
          @peer.update if @peer
          draw_dots if @frame % 5 == 0 || @dots_state != @state
          @dots_state = @state
          led = @sprites[:led]
          led.opacity = @led_blink ? (140 + (115 * (1 + Math.sin(@frame * Math::PI / 20.0)) / 2).to_i) : 255
          @bob = (Math.sin(@frame * Math::PI / 30.0) * 3).to_i
          @intro += 1 if @intro < INTRO_FRAMES
        end

        # Entrada: la cabecera baja, las tarjetas entran por la izquierda (una
        # tras otra), la tarjeta de enlace por la derecha y la barra sube.
        def ease(delay = 0)
          t = [[(@intro - delay) / (INTRO_FRAMES - 8).to_f, 0.0].max, 1.0].min
          1 - (1 - t) ** 3
        end

        def update_layout
          e = ease
          hy = ((e - 1) * HEADER_H).to_i
          @sprites[:header].y = hy
          @sprites[:pill].y = 6 + hy
          if @led_dx
            @sprites[:led].x = @sprites[:pill].x + @led_dx
            @sprites[:led].y = @sprites[:pill].y + 7
          end
          @commands.each_with_index do |name, i|
            k = ease(i * 2)
            x = CARD_X + ((k - 1) * (@card_w + 40)).to_i
            card = @sprites["card#{i}"]
            card.x = x
            card.opacity = (255 * k).to_i
            icon = @sprites["icon#{i}"]
            icon.x = x + 32
            icon.y = card.y + CARD_H / 2
            icon.opacity = card.opacity
          end
          sel = @sprites[:selector]
          sel.x = @sprites["card#{@index}"].x - 4
          sel.y = @sel_y.to_i
          sel.visible = ease(4) >= 1
          k = ease(3)
          alpha = (255 * k).to_i
          lx = @link_x + ((1 - k) * (@link_w + 40)).to_i
          @sprites[:link].x = lx
          @sprites[:link].opacity = alpha
          feet = CARD_Y + FEET
          @me.sprite.x = lx + @link_w / 4
          @me.sprite.y = feet
          @me.sprite.opacity = alpha
          if @peer
            @peer.sprite.x = lx + @link_w * 3 / 4
            @peer.sprite.y = feet
            @peer.sprite.opacity = [alpha, peer_alpha].min
          end
          @sprites[:dots].x = lx
          @sprites[:dots].y = feet - 40
          @sprites[:dots].opacity = alpha
          q = @sprites[:question]
          q.x = lx + @link_w * 3 / 4 - 12
          q.y = feet - 78 + (@bob || 0)
          q.opacity = alpha
          m = ease(6)
          @sprites[:message].y = @msg_y + ((1 - m) * 40).to_i
          @sprites[:message].opacity = (255 * m).to_i
          @sprites[:hints].opacity = (255 * m).to_i
          @sprites[:lock].opacity = (255 * m).to_i
        end

        # Fundido de salida antes de volver al mapa.
        def outro
          6.times do
            @frame += 1
            @backdrop.update
            @sprites.each_value { |s| s.opacity -= 45 unless s.disposed? }
            @me.sprite.opacity -= 45
            @peer.sprite.opacity -= 45 if @peer
            Graphics.update
          end
        rescue Exception
        end

        def dispose
          @me.dispose if @me
          @peer.dispose if @peer
          @me = @peer = nil
          @sprites.each_value { |s| s.dispose unless s.disposed? }
          @sprites = {}
          @bitmaps.each { |b| b.dispose unless b.disposed? }
          @bitmaps = []
          @backdrop.dispose if @backdrop
          @viewport.dispose if @viewport && !@viewport.disposed?
        end
      end

      # -----------------------------------------------------------------------
      # Dialogos propios por encima del menu. ticker: proc que anima el fondo
      # mientras estan abiertos (MenuView#update(false)).
      # -----------------------------------------------------------------------
      class Modal
        def initialize(ticker)
          @ticker = ticker
          @w = Graphics.width
          @h = Graphics.height
          @viewport = Viewport.new(0, 0, @w, @h)
          @viewport.z = Z_BASE + 500
          @dim = Sprite.new(@viewport)
          @dim.bitmap = Bitmap.new(@w, @h)
          @dim.bitmap.fill_rect(0, 0, @w, @h, Color.new(8, 8, 24, 150))
          @dim.opacity = 0
          @frame = 0
        end

        def tick
          Graphics.update
          Input.update
          @frame += 1
          @ticker.call if @ticker
        end

        # Aparece subiendo y con fundido (8 frames).
        def appear(sprites, base_y)
          @dim.opacity = [@frame * 40, 255].min
          k = [@frame / 8.0, 1.0].min
          e = 1 - (1 - k) ** 3
          sprites.each do |s, dy|
            s.y = base_y + dy + ((1 - e) * 24).to_i
            s.opacity = (255 * e).to_i
          end
          k >= 1
        end

        def dispose
          @dim.bitmap.dispose
          @dim.dispose
          @viewport.dispose
        end
      end

      # Elegir una opcion: devuelve el indice. X/Esc devuelve la ultima, como
      # Kernel.pbMessage(texto, opciones, opciones.length) del juego.
      class Picker < Modal
        ROW_H = 40

        def self.run(message, options, ticker = nil, index = 0)
          picker = new(message, options, ticker, index)
          begin
            return picker.main
          ensure
            picker.dispose
          end
        end

        def initialize(message, options, ticker, index)
          super(ticker)
          @options = options.map { |o| o.to_s }
          @index = [[index.to_i, 0].max, @options.size - 1].min
          @pw = [@w - 96, 400].min
          @px = (@w - @pw) / 2
          probe = Bitmap.new(8, 8)
          P2P::UI.font(probe, :small)
          code, rest = P2P::UI.split_code(message)
          rest = P2P::UI.pretty(rest)
          @title = P2P::UI.wrap(rest, @pw - 40) { |s| P2P::UI.width_of(probe, s) }
          @title = @title[0, 4]
          @code = code
          probe.dispose
          @title_h = 18 + @title.size * 22 + (@code ? 34 : 0)
          @help_h = 50
          @ph = @title_h + @options.size * ROW_H + @help_h + 18
          @py = [(@h - @ph) / 2, 8].max
          @panel = Sprite.new(@viewport)
          @panel.bitmap = Bitmap.new(@pw, @ph)
          @panel.x = @px
          @panel.z = 1
          @sel = Sprite.new(@viewport)
          @sel.bitmap = P2P::UI.selector_bitmap(@pw - 16, ROW_H)
          @sel.x = @px + 8
          @sel.z = 2
          @sel_y = row_y(@index).to_f
          draw
        end

        def row_y(i)
          @title_h + 6 + i * ROW_H
        end

        def draw
          b = @panel.bitmap
          b.clear
          P2P::UI.panel(b, 0, 0, b.width, b.height)
          P2P::UI.font(b, :small)
          @title.each_with_index do |line, i|
            P2P::UI.text(b, line, 20, 10 + i * 22, b.width - 40, SOFT, SOFT_SH)
          end
          if @code
            y = 12 + @title.size * 22
            b.fill_rect(16, y, b.width - 32, 28, P2P::UI.color(INK))
            P2P::UI.text(b, @code, 16, y + 1, b.width - 32, [255, 214, 124, 255], SHADOW, 1)
          end
          b.fill_rect(12, @title_h, b.width - 24, 2, P2P::UI.color([255, 255, 255, 70]))
          P2P::UI.font(b)
          @options.each_with_index do |opt, i|
            y = row_y(i)
            if i == @index
              b.fill_rect(10, y + 2, b.width - 20, ROW_H - 4, P2P::UI.color(SLATE_HI))
              # Flecha de seleccion (selarrow del juego, en pixeles propios).
              arrow = P2P::UI.color(ORANGE)
              6.times { |k| b.fill_rect(22 + k * 2, y + 10 + k * 2, 2, 20 - k * 4, arrow) }
            end
            P2P::UI.text(b, P2P::UI.label(opt), 44, y + 2, b.width - 60, TEXT, SHADOW)
          end
          hy = b.height - @help_h - 8
          b.fill_rect(12, hy - 4, b.width - 24, 2, P2P::UI.color([255, 255, 255, 70]))
          P2P::UI.font(b, :small)
          help = P2P::UI.help(@options[@index]).to_s
          lines = P2P::UI.wrap(help, b.width - 40) { |s| P2P::UI.width_of(b, s) }[0, 2]
          lines.each_with_index do |line, i|
            P2P::UI.text(b, line, 20, hy + 2 + i * 22, b.width - 40, SOFT, SOFT_SH)
          end
        end

        def main
          loop do
            tick
            ready = appear([[@panel, 0]], @py)
            target = row_y(@index)
            @sel_y += (target - @sel_y) * 0.45
            @sel_y = target.to_f if (target - @sel_y).abs < 0.5
            @sel.y = @panel.y + @sel_y.to_i
            @sel.opacity = (@panel.opacity * (0.8 + 0.2 * Math.sin(@frame * Math::PI / 30.0))).to_i
            next unless ready
            old = @index
            if P2P::UI.pressed?(:DOWN)
              @index = (@index + 1) % @options.size
            elsif P2P::UI.pressed?(:UP)
              @index = (@index - 1) % @options.size
            end
            clicked = false
            @options.size.times do |i|
              if P2P::UI.mouse_in?(@px, @panel.y + row_y(i), @pw, ROW_H)
                @index = i
                clicked = P2P::UI.mouse_click?
              end
            end
            if @index != old
              P2P::UI.play(:cursor)
              draw
            end
            if P2P::UI.triggered?(:C) || clicked
              P2P::UI.play(:decision)
              return @index
            end
            if P2P::UI.triggered?(:B)
              P2P::UI.play(:cancel)
              return @options.size - 1
            end
          end
        end

        def dispose
          @panel.bitmap.dispose
          @panel.dispose
          @sel.bitmap.dispose
          @sel.dispose
          super
        end
      end

      # Mensaje para leer. Si trae un codigo de sala lo ensena grande en dos
      # lineas, con la marca "Copiado" si ya esta en el portapapeles.
      class Notice < Modal
        def self.run(message, ticker = nil)
          notice = new(message, ticker)
          begin
            notice.main
          ensure
            notice.dispose
          end
        end

        def initialize(message, ticker)
          super(ticker)
          @pw = [@w - 64, 448].min
          @px = (@w - @pw) / 2
          code, rest = P2P::UI.split_code(message)
          @code = code
          @copied = !!(message.to_s =~ /copiad/i)
          rest = P2P::UI.pretty(rest.sub(/\s*\(ya esta copiado\)/, ""))
          probe = Bitmap.new(8, 8)
          P2P::UI.font(probe)
          @lines = P2P::UI.wrap(rest, @pw - 44) { |s| P2P::UI.width_of(probe, s) }
          @lines = @lines[0, 7]
          probe.dispose
          @code_h = @code ? 86 : 0
          @ph = 22 + @lines.size * 30 + @code_h + 40
          @py = [(@h - @ph) / 2, 8].max
          @panel = Sprite.new(@viewport)
          @panel.bitmap = Bitmap.new(@pw, @ph)
          @panel.x = @px
          @panel.z = 1
          draw
        end

        def draw
          b = @panel.bitmap
          b.clear
          P2P::UI.panel(b, 0, 0, b.width, b.height)
          P2P::UI.font(b)
          y = 12
          code_after = @code ? [@lines.size, 1].min : 0
          @lines.each_with_index do |line, i|
            if @code && i == code_after
              draw_code(b, y)
              y += @code_h
            end
            P2P::UI.text(b, line, 22, y, b.width - 44, TEXT, SHADOW)
            y += 30
          end
          if @code && code_after >= @lines.size
            draw_code(b, y)
            y += @code_h
          end
          P2P::UI.font(b, :small)
          P2P::UI.panel(b, b.width - 40, b.height - 32, 22, 22, [235, 235, 240, 255], [255, 255, 255, 255])
          P2P::UI.text(b, "C", b.width - 40, b.height - 33, 22, [40, 40, 48, 255], nil, 1)
        end

        def draw_code(b, y)
          x = 18
          w = b.width - 36
          b.fill_rect(x, y + 4, w, @code_h - 12, P2P::UI.color(ORANGE))
          b.fill_rect(x + 2, y + 6, w - 4, @code_h - 16, P2P::UI.color(INK))
          P2P::UI.font(b)
          P2P::UI.code_lines(@code).each_with_index do |line, i|
            P2P::UI.text(b, line, x, y + 10 + i * 30, w, [255, 226, 140, 255], SHADOW, 1)
          end
          if @copied
            P2P::UI.font(b, :small)
            label = "Copiado"
            lw = P2P::UI.width_of(b, label) + 16
            bx = x + w - lw - 6
            b.fill_rect(bx, y - 6, lw, 22, P2P::UI.color([56, 168, 80, 255]))
            b.fill_rect(bx + 2, y - 4, lw - 4, 18, P2P::UI.color([88, 208, 104, 255]))
            P2P::UI.text(b, label, bx, y - 8, lw, TEXT, [30, 90, 40, 255], 1)
          end
        end

        def main
          loop do
            tick
            ready = appear([[@panel, 0]], @py)
            next unless ready
            if P2P::UI.triggered?(:C) || P2P::UI.triggered?(:B) || P2P::UI.mouse_click?
              P2P::UI.play(:decision)
              return true
            end
          end
        end

        def dispose
          @panel.bitmap.dispose
          @panel.dispose
          super
        end
      end
    end
  end
end
