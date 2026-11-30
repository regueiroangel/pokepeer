# PokePeer Online - menu "Online" (Ruby 1.8.7 compatible)
# El modelo es logica pura y se prueba en Linux; la escena RGSS solo se define
# cuando el juego ya cargo Window_Command / Scene_Map.
module P2P
  class MenuModel
    COMMANDS = ["Crear sala", "Unirse por IP:puerto", "Salir"] unless const_defined?(:COMMANDS)

    attr_reader :status

    def initialize(runtime, opts = {})
      @runtime = runtime
      @prompt = opts[:prompt] || proc { "" }
      @on_message = opts[:on_message] || proc { |message| }
      @status = @runtime.respond_to?(:status) ? @runtime.status.to_s : ""
    end

    # Sincroniza el texto con el estado real de la sesion. No pisa un error
    # local (por ejemplo, "no se pudo unir") con el "sin conexion" generico.
    def sync_status
      text = @runtime.respond_to?(:status) ? @runtime.status.to_s : ""
      @status = text unless text == "sin conexion" && !@status.to_s.empty?
    end

    def choose(index)
      case index.to_i
      when 0
        if @runtime.host
          @status = @runtime.status
        else
          @status = @runtime.last_error.to_s
        end
      when 1
        address = @prompt.call.to_s.strip
        if address.empty?
          @status = "direccion vacia"
        elsif @runtime.join(address)
          @status = @runtime.status
        else
          @status = @runtime.last_error.to_s
        end
      when 2
        @runtime.leave
        @status = "saliendo..."
        @on_message.call(@status)
        return :exit
      else
        @status = "opcion invalida"
      end
      @on_message.call(@status)
      @status
    end
  end
end

# Escena minima: tres comandos y una ventana de estado. Se abre con F7 desde
# Scene_Map#update (parche en p2p_loader.rb). F8 está ocupado por el turbo.
# APIs verificadas en Pokemon Z v2.18:
#   Window_CommandPokemon  -> 051 - SpriteWindow.rb:3232
#   Window_UnformattedTextPokemon -> 051 - SpriteWindow.rb:3435
#   Kernel.pbMessageFreeText -> 054 - TextEntry.rb:816
#   Graphics.width/height  -> mkxp-z RGSS (usado en 051 - SpriteWindow.rb:3327)
#   Input::F7 -> 169 - PSystem_Controls.rb:31
#   Scene_Map#main/update -> 057 - Scene_Map.rb:62/100
if defined?(Window_CommandPokemon) && defined?(Window_UnformattedTextPokemon) &&
   defined?(Scene_Map) && defined?(Input)
  class P2POnlineMenu
    attr_reader :previous

    def initialize(previous = nil)
      p2p_menu_log("init start")
      @previous = previous
      @previous = $scene if @previous.nil? && defined?($scene)
      @runtime = P2P::Runtime.instance
      prompt = proc do
        # Firma real: pbMessageFreeText(message,currenttext,passwordbox,maxlength,width=240)
        Kernel.pbMessageFreeText("IP:puerto (ej. 192.168.1.10:45690)", "", false, 64)
      end
      @model = P2P::MenuModel.new(@runtime, :prompt => prompt)
      @command = Window_CommandPokemon.new(P2P::MenuModel::COMMANDS, 200)
      @command.x = Graphics.width - 200
      @command.y = 64
      @status = Window_UnformattedTextPokemon.new("")
      @status.x = 0
      @status.y = Graphics.height - 96
      @status.width = Graphics.width
      @last_status = nil
      refresh
      p2p_menu_log("init ok")
    end

    # Escena de verdad: el bucle principal hace $scene.main.
    def main
      p2p_menu_log("main start")
      begin
        loop do
          Graphics.update
          Input.update
          update
          break if $scene != self
        end
      rescue Exception => error
        p2p_menu_log("main ERROR #{error.class}: #{error.message}")
        p2p_menu_log((error.backtrace || []).first(8).join(" | "))
      ensure
        dispose
        p2p_menu_log("main end")
      end
    end

    def update
      @command.update
      @runtime.update
      @model.sync_status
      if @model.status.to_s != @last_status
        @last_status = @model.status.to_s
        refresh
      end
      if Input.trigger?(Input::B)
        return_to_previous
      elsif Input.trigger?(Input::C)
        result = @model.choose(@command.index)
        if result == :exit
          return_to_previous
        else
          refresh
        end
      end
    end

    def refresh
      @status.text = "Online - PokePeer\n" + @model.status.to_s if @status
    end

    def dispose
      @command.dispose if @command
      @status.dispose if @status
    end

    private

    def p2p_menu_log(message)
      P2P::Loader.boot_log("P2POnlineMenu: " + message.to_s) if defined?(P2P::Loader)
    rescue Exception
    end

    # Vuelve a la misma instancia de Scene_Map que estaba activa, no a una nueva.
    def return_to_previous
      scene = @previous
      scene = Scene_Map.new if !scene || scene == self
      $scene = scene
    end
  end
end
