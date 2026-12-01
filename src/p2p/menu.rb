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
      refresh
    end

    # Escena de verdad: el bucle principal hace $scene.main. Contrato RGSS:
    # Scene_Map#main deja Graphics.freeze al salir (057 - Scene_Map.rb:73) y
    # en mkxp-z Graphics.update no dibuja con freeze activo
    # (src/graphics.cpp:598), asi que hay que hacer transition al entrar y
    # freeze al salir, como cualquier escena del juego.
    def main
      Graphics.transition
      loop do
        Graphics.update
        Input.update
        update
        break if $scene != self
      end
      Graphics.freeze
      dispose
    end

    # El runtime se bombea desde el hook de Graphics.update del loader (asi
    # tambien late en menus, mensajes y combates); aqui solo se muestra el
    # estado en vivo cuando cambia (p. ej. "esperando" -> "connected").
    def update
      @command.update
      refresh_live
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
      @live = live_status
      @status.text = "Online - PokePeer\n" + @model.status.to_s if @status
    end

    def refresh_live
      actual = live_status
      return if actual.nil? || actual == @live
      @live = actual
      @status.text = "Online - PokePeer\n" + actual if @status
    end

    def live_status
      return nil unless @runtime.respond_to?(:status)
      @runtime.status.to_s
    end

    def dispose
      @command.dispose if @command
      @status.dispose if @status
    end

    private

    # Vuelve a la misma instancia de Scene_Map que estaba activa, no a una nueva.
    def return_to_previous
      scene = @previous
      scene = Scene_Map.new if !scene || scene == self
      $scene = scene
    end
  end
end
