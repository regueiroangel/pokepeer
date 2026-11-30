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
    PURE_FILES = ["core.rb", "protocol.rb", "transport.rb", "session.rb",
                  "runtime.rb"]
    # UI: menu.rb define MenuModel siempre y solo crea la escena si el juego
    # ya cargo las clases de ventana; por eso es seguro cargarlo en preload.
    UI_FILES = ["menu.rb"]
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
      boot_log("loader terminado")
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

    def self.menu_triggered?
      begin
        # F7 no es un ButtonCode valido (BUTTON_CODE_COUNT=26); hay que usar
        # el scancode/vkey. Probamos simbolo y codigo virtual, y Ctrl+O como
        # alternativa por si el entorno intercepta F7.
        return true if Input.respond_to?(:triggerex?) && Input.triggerex?(:F7)
        return true if Input.respond_to?(:triggerex?) && Input.triggerex?(0x76)
        if Input.respond_to?(:pressex?) && Input.respond_to?(:triggerex?) &&
           Input.pressex?(0x11) && Input.triggerex?(:O)
          return true
        end
        # Fallback para stubs de test o builds que sí enlacen Input::F7.
        return true if defined?(Input::F7) && Input.respond_to?(:trigger?) &&
                       Input.trigger?(Input::F7)
      rescue Exception
      end
      return false
    end

    def self.install
      return if @installed
      # Marcar antes de trabajar: si algo falla, no se reintentan parches
      # a medias (evita recursion desde el wrapper de Graphics.update).
      @installed = true
      @deferred = false
      begin
        if game_ready? && !defined?(P2POnlineMenu)
          # Con las clases de ventana ya cargadas, el guard de menu.rb crea
          # la escena P2POnlineMenu.
          load File.join(dir, "menu.rb")
        end
        if defined?(Scene_Map)
          Scene_Map.class_eval do
            unless method_defined?(:p2p_update_without_online)
              alias_method :p2p_update_without_online, :update
            end

            define_method(:update) do
              p2p_update_without_online
              # La tecla va primero: un fallo de red no debe impedir abrir el menu.
              begin
                if defined?(P2POnlineMenu) && P2P::Loader.menu_triggered?
                  P2P::Loader.boot_log("menu Online abierto por tecla")
                  $scene = P2POnlineMenu.new($scene)
                  P2P::Loader.boot_log("menu Online creado")
                  return
                end
              rescue Exception => error
                P2P::Loader.boot_log(
                  "error abriendo menu: #{error.class}: #{error.message}")
              end
              begin
                P2P::Runtime.instance.update if defined?(P2P::Runtime)
              rescue Exception => error
                P2P::Loader.boot_log(
                  "error en Runtime#update: #{error.class}: #{error.message}")
              end
            end
          end
          boot_log("Scene_Map#update parcheado (Ctrl+O/F7 = menu Online)")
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
    # Dejar nuestro wrapper en la cadena es equivalente al update nativo y,
    # tras instalar, solo cuesta una comprobacion booleana por frame.

    def self.defer_install
      if game_ready?
        install
        return
      end
      if defined?(Graphics) && Graphics.respond_to?(:update)
        if !@deferred
          @deferred = true
          begin
            class << Graphics
              unless method_defined?(:p2p_update_without_defer)
                alias_method :p2p_update_without_defer, :update
              end

              define_method(:update) do
                p2p_update_without_defer
                if !P2P::Loader.installed? && P2P::Loader.game_ready?
                  P2P::Loader.install
                end
              end
            end
            boot_log("instalacion diferida pendiente de Graphics.update")
          rescue Exception => error
            boot_log("FALLO al diferir install: #{error.class}: #{error.message}")
          end
        end
      else
        boot_log("sin Graphics.update; instalacion diferida no disponible")
      end
    end

    def self.boot
      load_all
      if game_ready?
        boot_log("modo inyeccion (instalacion inmediata)")
        install
      else
        boot_log("modo preload (instalacion diferida)")
        defer_install
      end
    end
  end
end

P2P::Loader.boot
