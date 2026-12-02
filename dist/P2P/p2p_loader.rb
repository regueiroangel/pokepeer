# PokePeer Online - loader (Ruby 1.8.7 compatible)
# Dos formas de entrada:
#   * preloadScript de mkxp.json -> P2P/p2p_preload.rb carga este archivo antes
#     de ejecutar los scripts del juego; la instalacion se diferencia hasta
#     que existan Scene_Map y las ventanas (ver defer_install).
#   * inyeccion en Scripts.rxdata -> este archivo se ejecuta despues de los
#     scripts del juego; game_ready? es verdadero y la instalacion es inmediata.
module P2P
  module Loader
    # Logica pura: no depende de clases RGSS, se puede cargar en preload.
    # npc.rb solo define P2P::Npc; el parche de Interpreter se aplica en install.
    # battle_hud.rb solo usa clases graficas al montarse en un combate, asi
    # que tambien se puede cargar en preload.
    PURE_FILES = ["game.rb", "core.rb", "crypto.rb", "link.rb", "core_anil.rb", "protocol.rb",
                  "transport.rb", "session.rb", "runtime.rb", "npc.rb",
                  "pokemon_codec.rb", "trade.rb", "trade_ui.rb",
                  "battle.rb", "random_team.rb", "random_anil.rb", "battle_engine.rb", "battle_anil.rb",
                  "battle_hud.rb", "anil.rb"]
    # UI: menu.rb define MenuModel siempre y solo crea la escena si el juego
    # ya cargo las clases de ventana; por eso es seguro cargarlo en preload.
    # ui.rb (pantalla con fondo pixel, P2P/gfx) solo necesita Sprite/Bitmap,
    # que mkxp-z ya tiene en el preload; va antes que menu.rb.
    UI_FILES = ["ui.rb", "menu.rb"]
    # Conservar la constante publica anterior por compatibilidad.
    FILES = PURE_FILES + UI_FILES

    def self.dir
      if defined?($p2p_dir) && $p2p_dir
        return $p2p_dir
      end
      # __FILE__ puede ser una ruta absoluta, relativa ("P2P/p2p_loader.rb")
      # o el nombre de una seccion de Scripts.rxdata ("P2P Loader").
      if __FILE__ =~ /\.rb$/
        return File.dirname(__FILE__)
      end
      return "P2P"
    end

    def self.boot_log(message)
      begin
        path = dir
        Dir.mkdir(path) if !File.exist?(path)
        File.open(File.join(path, "p2p.log"), "a") do |file|
          file.puts(Time.now.strftime("%Y-%m-%d %H:%M:%S") + " " + message.to_s)
        end
      rescue Exception
      end
    end

    def self.load_files(list)
      list.each do |file|
        path = File.join(dir, file)
        begin
          load path
        rescue Exception => error
          boot_log("FALLO al cargar #{path}: #{error.class}: #{error.message}")
        end
      end
      return true
    end

    def self.load_all
      boot_log("cargando PokePeer desde #{dir}")
      load_files(PURE_FILES + UI_FILES)
      version = defined?(P2P::MOD_VERSION) ? P2P::MOD_VERSION : "?"
      boot_log("loader terminado (PokePeer #{version})")
      return true
    end

    def self.game_ready?
      return !!(defined?(Scene_Map) && defined?(Input) &&
                defined?(Window_CommandPokemon) &&
                defined?(Window_UnformattedTextPokemon))
    end

    def self.installed?
      return !!@installed
    end

    def self.deferred?
      return !!@deferred
    end

    # Motivo por el que el menu no debe abrirse ahora, o nil si es seguro.
    # Mismas condiciones con las que el juego deja abrir su menu de pausa
    # (057 - Scene_Map.rb:136-141) mas los estados de transicion/mensaje en
    # los que Scene_Map#update sale antes (057 - Scene_Map.rb:116-131).
    # Con desde_npc no se mira menu_disabled: el jugador lo ha pedido
    # hablando con la recepcionista, no con el boton de menu.
    def self.menu_blocked_reason(scene, desde_npc = false)
      return "la escena activa no es el mapa" unless $scene.equal?(scene)
      if $game_temp
        if $game_temp.respond_to?(:message_window_showing) && $game_temp.message_window_showing
          return "hay un mensaje abierto"
        end
        if $game_temp.respond_to?(:player_transferring) && $game_temp.player_transferring
          return "cambio de mapa en curso"
        end
        if $game_temp.respond_to?(:transition_processing) && $game_temp.transition_processing
          return "transicion en curso"
        end
        if $game_temp.respond_to?(:to_title) && $game_temp.to_title
          return "volviendo al titulo"
        end
      end
      if respond_to?(:pbMapInterpreterRunning?, true) && pbMapInterpreterRunning?
        return "hay un evento en curso"
      end
      if $game_player && $game_player.respond_to?(:moving?) && $game_player.moving?
        return "el jugador se esta moviendo"
      end
      if !desde_npc && $game_system && $game_system.respond_to?(:menu_disabled) &&
         $game_system.menu_disabled
        return "el juego tiene el menu desactivado"
      end
      return nil
    end

    # En Pokemon Z el acceso normal es la recepcionista (npc.rb) y F7/Ctrl+O
    # solo funciona con $DEBUG activo, para pruebas. En Pokemon Anil no hay
    # recepcionista: F7 abre el menu Online siempre (game.rb).
    def self.debug_key_enabled?
      return true if defined?(P2P::Game) && P2P::Game.menu_key_always?
      return !!(defined?($DEBUG) && $DEBUG)
    end

    # Tecla del menu (solo depuracion). Input.trigger?(Input::F7) es valido en mkxp-z 1.3.0
    # (src/input.cpp:602 y :611-623), pero se prueban tambien triggerex?
    # (scancode y vkey 0x76) y Ctrl+O por si una build o el entorno lo
    # intercepta (aportacion de main, 885178f).
    def self.menu_triggered?
      begin
        return true if Input.respond_to?(:triggerex?) && Input.triggerex?(:F7)
      rescue Exception
      end
      begin
        return true if Input.respond_to?(:triggerex?) && Input.triggerex?(0x76)
        if Input.respond_to?(:pressex?) && Input.respond_to?(:triggerex?) &&
           Input.pressex?(0x11) && Input.triggerex?(:O)
          return true
        end
      rescue Exception
      end
      begin
        return true if defined?(Input::F7) && Input.trigger?(Input::F7)
      rescue Exception
      end
      return false
    end

    def self.open_menu(scene)
      return false unless defined?(P2POnlineMenu)
      reason = menu_blocked_reason(scene)
      if reason
        boot_log("F7 ignorado: #{reason}")
        return false
      end
      boot_log("menu Online abierto por tecla (depuracion)")
      $scene = P2POnlineMenu.new(scene)
      boot_log("menu Online creado")
      return true
    end

    # Frames que se reintenta abrir el menu pedido por la recepcionista si
    # algo transitorio lo impide (mensaje, evento, jugador moviendose).
    PENDING_FRAMES = 120 unless const_defined?(:PENDING_FRAMES)

    # Lo llama P2P::Npc al elegir "Online", aun dentro del evento
    # (Interpreter#command_101). No se cambia $scene ahi: se abre en el
    # siguiente Scene_Map#update, con el evento ya terminado.
    def self.request_menu(origin)
      if @pending_menu
        boot_log("menu Online: ya habia un pedido sin abrir (#{@pending_menu}); se renueva")
      end
      @pending_menu = origin.to_s
      @pending_frames = PENDING_FRAMES
      boot_log("menu Online pedido desde #{@pending_menu}")
      return true
    end

    def self.menu_pending?
      return !!@pending_menu
    end

    # Abre el menu pedido o, si no puede, lo dice EN PANTALLA ademas de en
    # P2P\p2p.log: antes, al elegir "Online" sin que el menu llegara a
    # abrirse (caducaba, faltaba la escena o P2POnlineMenu.new lanzaba y el
    # rescue de Scene_Map#update se lo tragaba) no pasaba nada visible.
    def self.open_pending_menu(scene)
      origin = @pending_menu
      return false unless origin
      if !defined?(P2POnlineMenu)
        @pending_menu = nil
        boot_log("menu Online no disponible (P2POnlineMenu sin definir)")
        tell("No se pudo abrir el menu Online: el mod no termino de cargar. " +
             "Mira P2P/p2p.log.")
        return false
      end
      reason = menu_blocked_reason(scene, true)
      if reason
        @pending_frames = (@pending_frames || 0) - 1
        if @pending_frames <= 0
          @pending_menu = nil
          boot_log("menu Online descartado (#{origin}): #{reason}")
          tell("No se pudo abrir el menu Online (#{reason}). Vuelve a hablar " +
               "con la recepcionista.") if $scene.equal?(scene)
        end
        return false
      end
      @pending_menu = nil
      boot_log("menu Online abierto desde #{origin}")
      begin
        menu = P2POnlineMenu.new(scene)
      rescue Exception => error
        boot_log("menu Online NO creado: #{error.class}: #{error.message} | " +
                 (error.backtrace || []).first(6).join(" | "))
        tell("No se pudo abrir el menu Online (#{error.class}: #{error.message}). " +
             "Detalles en P2P/p2p.log.")
        return false
      end
      $scene = menu
      boot_log("menu Online creado")
      return true
    end

    # Mensaje en pantalla con el helper del perfil (Kernel en v16, Object en
    # v21), que se puede llamar desde Scene_Map#update. Si no existe o falla,
    # solo queda el log.
    def self.tell(message)
      boot_log("aviso en pantalla: " + message.to_s)
      resultado = if defined?(P2P::Game)
                    P2P::Game.call(:pbMessage, message.to_s)
                  elsif Kernel.respond_to?(:pbMessage)
                    Kernel.pbMessage(message.to_s)
                  end
      return !resultado.nil?
    rescue Exception => error
      boot_log("no se pudo mostrar el aviso: #{error.class}: #{error.message}")
      return false
    end

    # Se llama en cada Graphics.update (hook). Todos los bucles del juego
    # pasan por ahi: mapa, menu de pausa, mensajes (pbMessage solo llama a
    # Scene_Map#miniupdate, 053 - Messages.rb:142-145), combates y
    # transiciones. Bombear aqui evita que el otro jugador corte la sesion
    # por timeout (4 s) mientras este lee un dialogo o esta en un menu.
    def self.frame
      if !@installed
        install if game_ready?
        return
      end
      return if !defined?(P2P::Runtime)
      begin
        P2P::Runtime.instance.update
      rescue Exception => error
        boot_log("error bombeando la sesion: #{error.class}: #{error.message}")
      end
    end

    def self.install
      return if @installed
      # Marcar antes de trabajar: si algo falla, no se reintentan parches
      # a medias (evita recursion desde el wrapper de Graphics.update).
      @installed = true
      @deferred = false
      begin
        if !defined?(P2P::UI::MenuView) && defined?(Sprite) && defined?(Bitmap)
          # Por si en el preload aun no habia clases graficas.
          load File.join(dir, "ui.rb")
        end
        if game_ready? && !defined?(P2POnlineMenu)
          # Con las clases de ventana ya cargadas, el guard de menu.rb crea
          # la escena P2POnlineMenu.
          load File.join(dir, "menu.rb")
        end
        # Adaptadores del perfil (codec, trade, UI y combate) ya con las
        # clases del juego cargadas. Solo hacen algo en Pokemon Anil.
        if defined?(P2P::Game) && P2P::Game.modern? &&
           defined?(P2P::Anil) && P2P::Anil.respond_to?(:install_adapters)
          P2P::Anil.install_adapters
        end
        # Combate link: P2PLinkBattle y rand del combate (battle_engine.rb).
        # Solo se engancha en juegos con la API de batalla de Essentials v16.
        if defined?(P2P::BattleGame) && (!defined?(P2P::Game) || P2P::Game.battle_supported?)
          P2P::BattleGame.install
        end
        if defined?(P2P::Npc) && (!defined?(P2P::Game) || P2P::Game.receptionist?)
          P2P::Npc.install
        elsif defined?(P2P::Game) && P2P::Game.menu_key_always?
          boot_log("sin recepcionista (#{P2P::Game.name}): menu Online solo con F7")
        else
          boot_log("P2P::Npc no cargado; sin acceso por la recepcionista")
        end
        if defined?(P2P::Runtime) && defined?(Graphics)
          # connect espera hasta 5 s con select: que la ventana siga viva.
          P2P::Runtime.instance.pump = proc { Graphics.update }
        end
        if defined?(Scene_Map)
          Scene_Map.class_eval do
            unless method_defined?(:p2p_update_without_online)
              alias_method :p2p_update_without_online, :update
            end

            # Abre el menu pedido por la recepcionista (o F7 con $DEBUG).
            # La sesion se bombea desde Graphics.update (frame).
            define_method(:update) do
              p2p_update_without_online
              begin
                if P2P::Loader.menu_pending?
                  P2P::Loader.open_pending_menu(self)
                elsif P2P::Loader.debug_key_enabled? && P2P::Loader.menu_triggered?
                  P2P::Loader.open_menu(self)
                elsif defined?(P2P::BattleGame) &&
                      (!defined?(P2P::Game) || P2P::Game.battle_supported?)
                  # Retos recibidos y combate listo para empezar.
                  P2P::BattleGame.map_update(self)
                end
              rescue Exception => error
                P2P::Loader.boot_log(
                  "error en Scene_Map#update: #{error.class}: #{error.message}")
              end
            end
          end
          boot_log("Scene_Map#update parcheado (menu Online desde la " +
                   "recepcionista; F7/Ctrl+O solo con $DEBUG)")
        else
          boot_log("Scene_Map no disponible; update no parcheado")
        end
      rescue Exception => error
        boot_log("FALLO en install: #{error.class}: #{error.message}")
      end
    end

    # NO se restaura Graphics.update a proposito. El juego hace alias y
    # redefine Graphics.update despues del preload:
    #   062 - Transitions.rb:11  alias update_KGC_SpecialTransition update
    #   229 - TurboNuevo.rb:40   alias fast_forward_update update
    #   229 - TurboNuevo.rb:43   def self.update (primer wrapper)
    #   229 - TurboNuevo.rb:54   def update (wrapper final del singleton)
    # Si restauraramos el metodo original borrariamos el wrapper del turbo.
    # Ademas el hook es el que bombea la sesion en cada frame (ver frame).
    def self.hook_graphics
      return true if @hooked
      if !(defined?(Graphics) && Graphics.respond_to?(:update))
        boot_log("sin Graphics.update; no se puede enganchar el bucle")
        return false
      end
      @hooked = true
      begin
        class << Graphics
          unless method_defined?(:p2p_update_without_defer)
            alias_method :p2p_update_without_defer, :update
          end

          define_method(:update) do
            p2p_update_without_defer
            P2P::Loader.frame
          end
        end
        return true
      rescue Exception => error
        boot_log("FALLO al enganchar Graphics.update: #{error.class}: #{error.message}")
        return false
      end
    end

    def self.defer_install
      if game_ready?
        install
        hook_graphics
        return
      end
      if !@deferred && hook_graphics
        @deferred = true
        boot_log("instalacion diferida pendiente de Graphics.update")
      end
    end

    def self.boot
      load_all
      if game_ready?
        boot_log("modo inyeccion (instalacion inmediata)")
        install
        hook_graphics
      else
        boot_log("modo preload (instalacion diferida)")
        defer_install
      end
    end
  end
end

P2P::Loader.boot
