# PokePeer Online - loader externo (Ruby 1.8.7 compatible)
# Inyectar este unico archivo antes de Main con tools/inject_script.rb.
# Los demas .rb se cargan desde disco (carpeta P2P/ al lado de Game.exe).
module P2P
  module Loader
    FILES = ["core.rb", "protocol.rb", "transport.rb", "session.rb",
             "runtime.rb", "menu.rb"]

    def self.dir
      return $p2p_dir if defined?($p2p_dir) && $p2p_dir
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

    def self.load_all
      boot_log("cargando PokePeer desde #{dir}")
      FILES.each do |file|
        path = File.join(dir, file)
        begin
          load path
        rescue Exception => error
          boot_log("FALLO al cargar #{path}: #{error.class}: #{error.message}")
        end
      end
      boot_log("loader terminado")
      return true
    end
  end
end

P2P::Loader.load_all

# Bombeo de la sesion desde el mapa y acceso al menu con F7 (F8 es del turbo).
if defined?(Scene_Map) && defined?(Input)
  class Scene_Map
    alias p2p_update_without_online update unless method_defined?(:p2p_update_without_online)

    def update
      p2p_update_without_online
      begin
        P2P::Runtime.instance.update if defined?(P2P::Runtime)
        if defined?(P2POnlineMenu) && Input.trigger?(Input::F7)
          $scene = P2POnlineMenu.new($scene)
        end
      rescue Exception => error
        P2P::Loader.boot_log("error en Scene_Map#update: #{error.class}: #{error.message}")
      end
    end
  end
end
