# PokePeer Online - menu "Online" (Ruby 1.8.7 compatible)
# El modelo es logica pura y se prueba en Linux; la escena RGSS solo se define
# cuando el juego ya cargo Window_Command / Scene_Map.
module P2P
  class MenuModel
    COMMANDS = ["Crear sala", "Unirse por IP:puerto", "Salir"]

    attr_reader :status

    def initialize(runtime, opts = {})
      @runtime = runtime
      @prompt = opts[:prompt] || proc { "" }
      @on_message = opts[:on_message] || proc { |message| }
      @status = ""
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

# Escena minima: tres comandos y una ventana de estado. Se abre con F8 desde
# Scene_Map#update (parche en p2p_loader.rb).
if defined?(Window_Command) && defined?(Scene_Map) && defined?(Input)
  class P2POnlineMenu
    def initialize
      @runtime = P2P::Runtime.instance
      prompt = proc do
        Kernel.pbMessageFreeText("IP:puerto (ej. 192.168.1.10:45690)",
          "", false, 64)
      end
      @model = P2P::MenuModel.new(@runtime, :prompt => prompt)
      @command = Window_Command.new(200, P2P::MenuModel::COMMANDS)
      @command.x = Graphics.width - 200
      @command.y = 64
      @status = Window_Base.new(0, Graphics.height - 96, Graphics.width, 96)
      refresh
    end

    def update
      @command.update
      @runtime.update
      if Input.trigger?(Input::B)
        $scene = Scene_Map.new
      elsif Input.trigger?(Input::C)
        result = @model.choose(@command.index)
        if result == :exit
          $scene = Scene_Map.new
        else
          refresh
        end
      end
    end

    def refresh
      @status.contents.clear if @status && @status.contents
      @status.draw_text(8, 4, Graphics.width - 16, 24, "Online - PokePeer") if @status
      @status.draw_text(8, 32, Graphics.width - 16, 48, @model.status.to_s) if @status
    end

    def dispose
      @command.dispose if @command
      @status.dispose if @status
    end
  end
end
