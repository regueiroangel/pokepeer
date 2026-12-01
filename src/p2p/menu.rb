# PokePeer Online - menu "Online" (Ruby 1.8.7 compatible)
# El modelo es logica pura y se prueba en Linux; la escena RGSS solo se define
# cuando el juego ya cargo Window_Command / Scene_Map.
module P2P
  class MenuModel
    COMMANDS = ["Crear sala online", "Unirse online", "Crear sala LAN",
                "Unirse por IP:puerto", "Salir"] unless const_defined?(:COMMANDS)

    attr_reader :status

    # opts:
    #   :prompt    proc { |mensaje, texto_inicial| texto }  (entrada de texto)
    #   :show      proc { |mensaje| }  (dialogo que el jugador debe leer)
    #   :clipboard objeto con read / write (P2P::Clipboard en el juego)
    #   :on_message proc { |estado| }  (notificacion, opcional)
    def initialize(runtime, opts = {})
      @runtime = runtime
      @prompt = opts[:prompt] || proc { "" }
      @show = opts[:show] || proc { |message| }
      @clipboard = opts[:clipboard]
      @on_message = opts[:on_message] || proc { |message| }
      @status = ""
    end

    def choose(index)
      case index.to_i
      when 0 then online_host
      when 1 then online_join
      when 2
        @status = @runtime.host ? @runtime.status : @runtime.last_error.to_s
      when 3
        address = @prompt.call("IP:puerto (ej. 192.168.1.10:45690)", "").to_s.strip
        if address.empty?
          @status = "direccion vacia"
        elsif @runtime.join(address)
          @status = @runtime.status
        else
          @status = @runtime.last_error.to_s
        end
      when 4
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

    private

    # Anfitrion: crea la sala, ensena y copia el codigo y pide el de vuelta.
    # Si ya hay una sala esperando, solo pide el codigo de vuelta.
    def online_host
      if !(@runtime.respond_to?(:link_waiting_code?) && @runtime.link_waiting_code?)
        code = @runtime.link_host
        unless code
          @status = @runtime.last_error.to_s
          return
        end
        copied = clipboard_write(code)
        @show.call("Tu codigo de sala" + (copied ? " (ya esta copiado)" : "") +
                   ":\n#{code}\nMandaselo a tu amigo por chat. " +
                   "Despues pega aqui el codigo que te devuelva.")
      end
      code = @runtime.link ? @runtime.link.code : ""
      text = @prompt.call("Codigo de vuelta de tu amigo",
                          clipboard_code(P2P::LinkCode::GUEST)).to_s.strip
      if text.empty?
        @status = "Sala abierta. Tu codigo:\n#{code}\n" +
                  "Con el codigo de vuelta, elige otra vez Crear sala online."
      elsif @runtime.link_accept(text)
        @status = @runtime.status
      else
        @status = @runtime.last_error.to_s
      end
    end

    # Invitado: pega el codigo del anfitrion y recibe el codigo de vuelta.
    def online_join
      text = @prompt.call("Codigo de sala de tu amigo",
                          clipboard_code(P2P::LinkCode::HOST)).to_s.strip
      if text.empty?
        @status = "codigo vacio"
        return
      end
      code = @runtime.link_join(text)
      unless code
        @status = @runtime.last_error.to_s
        return
      end
      copied = clipboard_write(code)
      @show.call("Tu codigo de vuelta" + (copied ? " (ya esta copiado)" : "") +
                 ":\n#{code}\nMandaselo a tu amigo. En cuanto lo pegue, " +
                 "el juego se conecta solo.")
      @status = @runtime.status
    end

    def clipboard_write(text)
      return false unless @clipboard
      !!@clipboard.write(text)
    rescue Exception
      false
    end

    # Texto del portapapeles si es un codigo del tipo esperado.
    def clipboard_code(kind)
      return "" unless @clipboard
      text = @clipboard.read.to_s.strip
      info = P2P::LinkCode.decode(text)
      (info && info[:kind] == kind) ? text : ""
    rescue Exception
      ""
    end
  end
end

# Escena minima: cinco comandos y una ventana de estado. Se abre hablando con
# la recepcionista del Centro Pokemon y eligiendo "Online" (npc.rb); el loader
# la crea en Scene_Map#update. F7 solo con $DEBUG. F8 está ocupado por el turbo.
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
    STATUS_HEIGHT = 192
    attr_reader :previous

    def initialize(previous = nil)
      p2p_menu_log("init start")
      @previous = previous
      @previous = $scene if @previous.nil? && defined?($scene)
      @runtime = P2P::Runtime.instance
      prompt = proc do |message, prefill|
        # Firma real: pbMessageFreeText(message,currenttext,passwordbox,maxlength,width=240)
        Kernel.pbMessageFreeText(message.to_s, prefill.to_s, false, 48,
                                 Graphics.width - 64)
      end
      # 053 - Messages.rb:996 Kernel.pbMessage(message, ...)
      show = proc do |message|
        Kernel.pbMessage(message) if Kernel.respond_to?(:pbMessage)
      end
      @model = P2P::MenuModel.new(@runtime, :prompt => prompt, :show => show,
                                  :clipboard => (defined?(P2P::Clipboard) ? P2P::Clipboard : nil))
      # Sin ancho fijo: Window_CommandPokemon calcula el ancho por el texto
      # (051 - SpriteWindow.rb:3235-3240). Con 220 fijos se cortaba.
      @command = Window_CommandPokemon.new(P2P::MenuModel::COMMANDS)
      ancho = @command.width.to_i > 0 ? @command.width.to_i : 220
      @command.x = [Graphics.width - ancho, 0].max
      @command.y = 32
      # Window_UnformattedTextPokemon.new("") se ajusta al texto vacio (33x33)
      # y no crece despues: el estado salia en una barra vacia. Se crea con
      # tamano fijo para 5 lineas en la parte de abajo.
      alto = STATUS_HEIGHT
      if Window_UnformattedTextPokemon.respond_to?(:newWithSize)
        @status = Window_UnformattedTextPokemon.newWithSize("", 0,
          Graphics.height - alto, Graphics.width, alto)
      else
        @status = Window_UnformattedTextPokemon.new("")
        @status.x = 0
        @status.y = Graphics.height - alto
        @status.width = Graphics.width
      end
      refresh
      p2p_menu_log("init ok")
    end

    # Escena de verdad: el bucle principal hace $scene.main. Contrato RGSS:
    # Scene_Map#main deja Graphics.freeze al salir (057 - Scene_Map.rb:73) y
    # en mkxp-z Graphics.update no dibuja con freeze activo
    # (src/graphics.cpp:598), asi que hay que hacer transition al entrar y
    # freeze al salir, como cualquier escena del juego.
    def main
      p2p_menu_log("main start")
      Graphics.transition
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
        return_to_previous if $scene.equal?(self)
      ensure
        Graphics.freeze
        dispose
        p2p_menu_log("main end")
      end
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
        index = @command.index
        if index == 0 || index == 1
          # STUN tarda 1-4 s: que se vea que esta trabajando.
          @status.text = p2p_title + "Preparando la conexion..." if @status
          Graphics.update
        end
        begin
          p2p_menu_log("opcion #{index}")
          result = @model.choose(index)
        rescue Exception => error
          p2p_menu_log("opcion #{index} ERROR #{error.class}: #{error.message} | " +
                       (error.backtrace || []).first(6).join(" | "))
          @status.text = p2p_title + "Error: #{error.message}" if @status
          return
        end
        if result == :exit
          return_to_previous
        else
          refresh
        end
      end
    end

    def refresh
      @live = live_status
      @status.text = p2p_title + @model.status.to_s if @status
    end

    def refresh_live
      actual = live_status
      return if actual.nil? || actual == @live
      @live = actual
      @status.text = p2p_title + actual if @status
    end

    def live_status
      return nil unless @runtime.respond_to?(:status)
      @runtime.status.to_s
    end

    # Primera linea de la ventana de estado: version del mod.
    def p2p_title
      "Online - PokePeer #{P2P::MOD_VERSION}\n"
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
