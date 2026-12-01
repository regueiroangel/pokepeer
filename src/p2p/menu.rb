# PokePeer Online - menu "Online" (Ruby 1.8.7 compatible)
# El modelo es logica pura y se prueba en Linux; la escena RGSS solo se define
# cuando el juego ya cargo Window_Command / Scene_Map.
module P2P
  # Pegar con Ctrl+V en la caja de texto del juego.
  #
  # Kernel.pbMessageFreeText (054 - TextEntry.rb:816) abre
  # Window_TextEntry_Keyboard, cuyo update (054 - TextEntry.rb:754-785) solo
  # atiende flechas, retroceso, Intro/Esc y el texto de Input.gets. En
  # mkxp-z 1.3.0 Input.gets es el buffer de eventos SDL_TEXTINPUT
  # (src/eventthread.cpp:269-271, binding/input-binding.cpp:252) y Ctrl+V no
  # genera ningun SDL_TEXTINPUT: pegar no hacia nada. Mientras esta abierta
  # una caja nuestra (active?) se engancha ese update para que Ctrl+V o
  # Mayus+Insert lean el portapapeles y pongan el codigo ya limpio.
  # Las demas cajas del juego (motes, regalo misterioso...) no cambian.
  module Paste
    class << self
      attr_reader :kind, :note
      # Objeto con pressex?/triggerex? (por defecto ::Input; los tests lo
      # sustituyen).
      attr_accessor :keys
    end

    # Abre una sesion de pegado para una caja que espera un codigo de tipo
    # kind (LinkCode::HOST o GUEST). runtime da pick_code/own_code?.
    def self.start(kind, clipboard, runtime = nil, log = nil)
      @kind = kind
      @clipboard = clipboard
      @runtime = runtime
      @log = log
      @note = nil
      @pastes = 0
    end

    # Cierra la sesion y devuelve [nota, veces_que_se_pego].
    def self.finish
      result = [@note, @pastes || 0]
      @kind = nil
      @clipboard = nil
      @runtime = nil
      @note = nil
      result
    end

    def self.active?
      !@kind.nil?
    end

    def self.log(message)
      @log.call("pegar: " + message.to_s) if @log
    rescue Exception
    end

    # Elige el codigo del tipo esperado en text. [codigo, nil] o
    # [nil, motivo]. Usa Runtime#pick_code si existe (mismos mensajes que al
    # aceptar el codigo).
    def self.pick(text, kind, runtime = nil)
      if text.nil?
        return [nil, "no se pudo leer el portapapeles" +
                (P2P::Clipboard.last_error ? " (#{P2P::Clipboard.last_error})" : "") +
                ". Copia otra vez el codigo de tu amigo"]
      end
      if text.to_s.strip.empty?
        return [nil, "el portapapeles esta vacio. Copia otra vez el codigo de tu amigo " +
                     "(entero) y vuelve a pulsar Ctrl+V"]
      end
      if runtime && runtime.respond_to?(:pick_code)
        code, info, problem = runtime.pick_code(text, kind)
        return [code, nil] if code
        if P2P::LinkCode.scan(text).empty?
          return [nil, "lo copiado no tiene ningun codigo de PokePeer " +
                       "(#{text.to_s.size} caracteres). Copia el codigo entero: " +
                       "8 grupos de 4 letras y cifras"]
        end
        return [nil, problem]
      end
      found = P2P::LinkCode.scan(text)
      found.each { |code, info| return [code, nil] if info[:kind] == kind }
      return [nil, "lo copiado no tiene ningun codigo de PokePeer"] if found.empty?
      [nil, "ese codigo no es del tipo que se pide aqui"]
    end

    # Lee el portapapeles y lo pone en la caja. Devuelve el codigo o nil.
    def self.paste_into(window)
      @pastes = (@pastes || 0) + 1
      text = @clipboard ? @clipboard.read : nil
      code, problem = pick(text, @kind, @runtime)
      if code
        apply(window, code)
        @note = nil
        log("Ctrl+V: codigo pegado (#{code[0, 4]}-...)")
        return code
      end
      @note = "Ctrl+V: " + problem.to_s
      log(@note + " | leido: " + (text.nil? ? "nil" : P2P::LinkCode.preview(text)))
      nil
    rescue Exception => error
      @note = "Ctrl+V: error al pegar (#{error.class})"
      log("ERROR al pegar: #{error.class}: #{error.message} | " +
          (error.backtrace || []).first(4).join(" | "))
      nil
    end

    # Sustituye el texto de la caja y deja el cursor al final
    # (CharacterEntryHelper#text= no mueve el cursor, 054 - TextEntry.rb:72).
    def self.apply(window, code)
      window.text = code
      helper = window.instance_variable_get("@helper")
      helper.cursor = code.length if helper && helper.respond_to?(:cursor=)
      code
    end

    # Ctrl+V o Mayus+Insert. En mkxp-z 1.3.0 pressex?/triggerex? con entero
    # son codigos virtuales de Windows: 0x11 = Input::Ctrl, 0x10 = Shift
    # (src/input.cpp:751-757), 0x56 = V y 0x2D = Insert (src/input.cpp:107 y
    # :88). El juego usa la misma forma (054 - TextEntry.rb:616).
    def self.key_triggered?(input = nil)
      input ||= @keys || (defined?(::Input) ? ::Input : nil)
      return false unless input && input.respond_to?(:pressex?) && input.respond_to?(:triggerex?)
      return true if ex(input, :pressex?, 0x11) && ex(input, :triggerex?, 0x56)
      return true if ex(input, :pressex?, 0x10) && ex(input, :triggerex?, 0x2D)
      false
    end

    def self.ex(input, name, key)
      !!input.send(name, key)
    rescue Exception
      false
    end

    # Engancha Window_TextEntry_Keyboard#update una sola vez. Fuera de una
    # caja nuestra llama al update original sin tocar nada.
    def self.install_hook(klass = nil)
      klass ||= (defined?(::Window_TextEntry_Keyboard) ? ::Window_TextEntry_Keyboard : nil)
      return false unless klass && klass.method_defined?(:update)
      return true if klass.method_defined?(:p2p_update_without_paste)
      klass.class_eval do
        alias_method :p2p_update_without_paste, :update
        define_method(:update) do
          if P2P::Paste.active? && P2P::Paste.key_triggered?
            P2P::Paste.paste_into(self)
          else
            p2p_update_without_paste
          end
        end
      end
      log("Window_TextEntry_Keyboard#update enganchado (Ctrl+V)")
      true
    rescue Exception => error
      log("no se pudo enganchar Ctrl+V: #{error.class}: #{error.message}")
      false
    end
  end

  class MenuModel
    # Menu principal: dos actividades y salir. La conexion ya no es una
    # opcion mas: si no hay sesion, Combatir/Intercambiar abren primero el
    # submenus de conexion (CONNECT_OPTIONS) y siguen solos al conectar.
    COMMANDS = ["Combatir", "Intercambiar", "Salir"] unless const_defined?(:COMMANDS)
    CONNECT_OPTIONS = ["Crear sala online", "Unirse online", "Crear sala LAN",
                       "Unirse por IP:puerto", "Volver"] unless const_defined?(:CONNECT_OPTIONS)
    HOST_OPTIONS = ["Pegar codigo de vuelta", "Crear sala nueva",
                    "Copiar mi codigo otra vez", "Cancelar"] unless const_defined?(:HOST_OPTIONS)
    # Regla de niveles del combate (docs/combate.md): quien reta elige y la
    # eleccion viaja en el reto. El nombre manda, nunca la posicion.
    # "No retar" va la ultima: cancelar (X) devuelve la ultima opcion, y antes
    # eso era "Todos a nivel 100" y mandaba el reto sin querer.
    # "Aleatorio": cada uno combate con 6 Pokemon al azar a nivel 50, todos
    # en su ultima evolucion (random_team.rb; docs/combate.md).
    LEVEL_OPTIONS = ["Como estan", "Todos a nivel 50", "Todos a nivel 100",
                     "Aleatorio", "No retar"] unless const_defined?(:LEVEL_OPTIONS)
    LEVEL_BY_NAME = { "Como estan" => 0, "Todos a nivel 50" => 50,
                      "Todos a nivel 100" => 100,
                      "Aleatorio" => :random } unless const_defined?(:LEVEL_BY_NAME)

    attr_reader :status

    # opts:
    #   :prompt    proc { |mensaje, texto_inicial| texto }  (entrada de texto)
    #   :show      proc { |mensaje| }  (dialogo que el jugador debe leer)
    #   :clipboard objeto con read / write (P2P::Clipboard en el juego)
    #   :on_message proc { |estado| }  (notificacion, opcional)
    #   :choose    proc { |mensaje, opciones| indice } (opcional)
    #   :trade     proc { texto } que hace el intercambio (trade_ui.rb)
    #   :random_team proc { {:blob, :names} o nil } que genera un equipo
    #              aleatorio (BattleGame.random_team en el juego)
    #   :log       proc { |linea| } para P2P\p2p.log (opcional)
    def initialize(runtime, opts = {})
      @runtime = runtime
      @prompt = opts[:prompt] || proc { "" }
      @show = opts[:show] || proc { |message| }
      @clipboard = opts[:clipboard]
      @on_message = opts[:on_message] || proc { |message| }
      @log = opts[:log] || proc { |message| }
      @choose = opts[:choose]
      @trade = opts[:trade]
      @random_team = opts[:random_team]
      @status = ""
    end

    def choose(index)
      case COMMANDS[index.to_i]
      when "Combatir"
        if connect_first("combatir")
          battle_challenge
          @on_message.call(@status)
          return @status
        end
      when "Intercambiar"
        if connect_first("intercambiar")
          @status = @trade ? @trade.call.to_s : "Intercambiar no esta disponible"
          @on_message.call(@status)
          return @status
        end
      when "Salir"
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

    # Hay una sesion conectada ahora mismo.
    def connected?
      session = @runtime.respond_to?(:session) ? @runtime.session : nil
      !!(session && session.connected?)
    end

    # Controlador del combate de la sesion actual (battle.rb), o nil.
    def battle_link
      return nil unless defined?(P2P::BattleNet)
      link = P2P::BattleNet.link
      session = @runtime.respond_to?(:session) ? @runtime.session : nil
      return nil unless link && session && link.session.equal?(session)
      link
    end

    private

    # Devuelve true si ya hay sesion conectada. Si no, abre el submenus de
    # conexion (crear sala / unirse, online o LAN) y, si conecta, devuelve
    # true para seguir con la actividad pedida (combatir o intercambiar).
    def connect_first(actividad)
      return true if connected?
      unless @choose
        @status = "Para #{actividad}, conectate antes con otro jugador " +
                  "(recepcionista del Centro Pokemon)."
        return false
      end
      opcion = CONNECT_OPTIONS[@choose.call(
        "Para #{actividad} necesitas estar conectado. Como quieres conectar?",
        CONNECT_OPTIONS).to_i]
      case opcion
      when "Crear sala online" then online_host
      when "Unirse online" then online_join
      when "Crear sala LAN"
        @status = @runtime.host ? @runtime.status : @runtime.last_error.to_s
      when "Unirse por IP:puerto"
        address = @prompt.call("IP:puerto (ej. 192.168.1.10:45690)", "").to_s.strip
        if address.empty?
          @status = "direccion vacia"
        elsif @runtime.join(address)
          @status = @runtime.status
        else
          @status = @runtime.last_error.to_s
        end
      else
        # "Volver" (o cancelar): sin conectar. La sala queda esperando en
        # segundo plano si se llego a abrir; se puede volver luego.
        @status = "Sin conectar. Elige Combatir o Intercambiar cuando quieras."
        return false
      end
      connected?
    end

    # "Combatir": reta al otro jugador (o cancela el reto si ya hay uno).
    # Si acepta, el menu se cierra solo y el combate empieza en el mapa.
    def battle_challenge
      session = @runtime.respond_to?(:session) ? @runtime.session : nil
      link = battle_link
      if !session || !session.connected? || !link
        @status = "Para combatir, conectate antes con otro jugador " +
                  "(Crear sala / Unirse)."
        return
      end
      if defined?(P2P::BattleTeam) && !P2P::BattleTeam.available?
        @status = "Falta la base comun de PokePeer para mandar el equipo. " +
                  "Actualiza el mod."
        return
      end
      if link.state == :challenging
        if @choose && @choose.call("Ya retaste a #{link.peer_name}. " +
                                   "\302\277Cancelar el reto?", ["Si", "No"]).to_i == 0
          link.cancel!("#{link.peer_name} retiro el reto.")
          @status = "Reto cancelado."
        else
          @status = link.status_text.to_s
        end
        return
      end
      link.release!
      nivel = p2p_ask_level
      if nivel.nil?
        @status = "No se envio ningun reto."
        return
      end
      return battle_challenge_random(link) if nivel == :random
      if link.challenge!(nivel)
        @status = "Reto enviado a #{link.peer_name}" +
                  (nivel.to_i > 0 ? " (todos a nivel #{nivel})" : "") +
                  ". Esperando respuesta...\nSi acepta, el combate empieza solo."
      else
        @status = link.result ? link.result[:text].to_s : "no se pudo retar"
      end
    end

    # Reto aleatorio: primero se genera el equipo al azar (puede tardar unos
    # segundos; el proveedor ensena el progreso) y despues se reta con el.
    def battle_challenge_random(link)
      team = nil
      begin
        team = random_team
      rescue Exception => error
        @log.call("equipo aleatorio: #{error.class}: #{error.message}")
        team = nil
      end
      if team.nil? || team[:blob].to_s.empty?
        @status = "No se pudo generar el equipo aleatorio. No se envio ningun reto."
        return
      end
      if link.challenge!(P2P::BattleLink::RANDOM_LEVEL, :random_team => team[:blob])
        names = (team[:names] || []).join(", ")
        @status = "Reto aleatorio enviado a #{link.peer_name} (nivel " +
                  "#{P2P::BattleLink::RANDOM_LEVEL}). Esperando respuesta..." +
                  (names.empty? ? "" : "\nTu equipo: #{names}")
      else
        @status = link.result ? link.result[:text].to_s : "no se pudo retar"
      end
    end

    def random_team
      return @random_team.call if @random_team
      return P2P::BattleGame.random_team if defined?(P2P::BattleGame) &&
                                             P2P::BattleGame.respond_to?(:random_team)
      nil
    end

    # "Como estan", "todos al mismo nivel" (50/100) o :random (modo
    # aleatorio). Se elige por nombre y la eleccion viaja en el reto
    # (BATTLE_CHALLENGE rules); el invitado la ve en el aviso de aceptacion.
    # Sin elegir (no hay menus) queda 0.
    # nil = "No retar" (o cancelar): no se manda nada.
    def p2p_ask_level
      return 0 unless @choose
      nombre = P2P::MenuModel::LEVEL_OPTIONS[@choose.call(
        "\302\277Como quereis combatir? (equipos curados, sin objetos)",
        P2P::MenuModel::LEVEL_OPTIONS).to_i]
      return nil unless P2P::MenuModel::LEVEL_BY_NAME.has_key?(nombre)
      P2P::MenuModel::LEVEL_BY_NAME[nombre]
    end

    # Anfitrion: crea la sala, ensena y copia el codigo y pide el de vuelta.
    # Si ya hay una sala esperando, solo pide el codigo de vuelta.
    # Si la sala ya esta abierta se pregunta que hacer: antes solo se podia
    # pegar el codigo de vuelta y, si pegar fallaba, "Crear sala online" no
    # dejaba hacer nada mas (ni ver el codigo ni crear otra sala).
    def online_host
      waiting = @runtime.respond_to?(:link_waiting_code?) && @runtime.link_waiting_code?
      if waiting && @choose
        mine = @runtime.link ? @runtime.link.code.to_s : ""
        option = @choose.call("Tu sala sigue abierta. Tu codigo:\n#{mine}",
                              HOST_OPTIONS).to_i
        case option
        when 1
          waiting = false
        when 2
          copied = clipboard_write(mine)
          @status = "Sala abierta. Tu codigo" + (copied ? " (copiado otra vez)" : "") +
                    ":\n#{mine}"
          return
        when 0
        else
          @status = "Sala abierta. Tu codigo:\n#{mine}"
          return
        end
      end
      if !waiting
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
      text = ask_code("Codigo de vuelta de tu amigo (Ctrl+V para pegar)",
                      P2P::LinkCode::GUEST)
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
      text = ask_code("Codigo de sala de tu amigo (Ctrl+V para pegar)",
                      P2P::LinkCode::HOST)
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

    # Codigo del tipo esperado que haya en el portapapeles (solo o dentro
    # de un mensaje), ya limpio, o "". Nunca el propio.
    def clipboard_code(kind)
      return "" unless @clipboard
      text = @clipboard.read
      return "" if text.nil? || text.to_s.strip.empty?
      code, problem = P2P::Paste.pick(text, kind, @runtime)
      code ? code : ""
    rescue Exception => error
      @log.call("portapapeles: error leyendo: #{error.class}: #{error.message}")
      ""
    end

    # Pide un codigo. La caja sale rellena si el portapapeles ya tiene el
    # codigo del amigo; mientras esta abierta, Ctrl+V lo pega (Paste). Si
    # se acepta vacia pero el portapapeles tiene el codigo (copiado con la
    # caja abierta y Ctrl+V sin efecto), se usa ese. Si se pego y fallo,
    # se explica por que.
    def ask_code(message, kind)
      prefill = clipboard_code(kind)
      P2P::Paste.start(kind, @clipboard, @runtime, @log)
      text = ""
      begin
        text = @prompt.call(message, prefill, kind).to_s.strip
      ensure
        note, pastes = P2P::Paste.finish
      end
      return text unless text.empty?
      late = clipboard_code(kind)
      unless late.empty?
        @log.call("pegar: caja vacia; se usa el codigo del portapapeles (#{late[0, 4]}-...)")
        return late
      end
      @show.call(note) if note
      ""
    end
  end
end

# Escena del menu Online. Se abre hablando con la recepcionista del Centro
# Pokemon y eligiendo "Online" (npc.rb); el loader la crea en
# Scene_Map#update. F7 solo con $DEBUG. F8 está ocupado por el turbo.
# Con el arte de P2P/gfx se dibuja la pantalla de ui.rb (fondo pixel animado,
# tarjetas, tarjeta de enlace y dialogos propios); si no, comandos y una
# ventana de estado con las ventanas del juego.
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
    # Altura minima de la ventana de estado cuando el resto de la pantalla
    # no alcanza (la normal es todo lo que sobra bajo los comandos).
    STATUS_HEIGHT = 96
    attr_reader :previous

    def initialize(previous = nil)
      p2p_menu_log("init start")
      @previous = previous
      @previous = $scene if @previous.nil? && defined?($scene)
      @runtime = P2P::Runtime.instance
      # Ruby 1.8.7 no admite parámetros opcionales en un bloque y un proc
      # con 2 parámetros lanza ArgumentError si se llama con 3 (MenuModel
      # pasa el tipo de código en ask_code). El splat acepta 2 o 3.
      prompt = proc do |message, prefill, *resto|
        p2p_free_text(message, prefill)
      end
      # Con la pantalla nueva (ui.rb) los dialogos son los suyos: el fondo
      # sigue animado detras. Sin ella, los del juego como siempre.
      # 053 - Messages.rb:996 Kernel.pbMessage(message, ...)
      ticker = proc { @view.update(false) if @view }
      show = proc do |message|
        if @view
          P2P::UI::Notice.run(message, ticker)
        elsif Kernel.respond_to?(:pbMessage)
          Kernel.pbMessage(message)
        end
      end
      # Misma funcion con opciones: devuelve el indice; cancelar = ultima.
      choose = proc do |message, options|
        if @view
          P2P::UI::Picker.run(message, options, ticker)
        else
          Kernel.respond_to?(:pbMessage) ?
            Kernel.pbMessage(message, options, options.length) : 0
        end
      end
      log = proc { |message| p2p_menu_log(message) }
      if defined?(P2P::Clipboard) && P2P::Clipboard.respond_to?(:log=)
        P2P::Clipboard.log = log
      end
      # Intercambiar (trade_ui.rb): el flujo usa las pantallas del juego.
      trade = proc { p2p_trade }
      random_team = proc do
        defined?(P2P::BattleGame) ? P2P::BattleGame.random_team(ticker) : nil
      end
      @model = P2P::MenuModel.new(@runtime, :prompt => prompt, :show => show,
                                  :log => log, :choose => choose, :trade => trade,
                                  :random_team => random_team,
                                  :clipboard => (defined?(P2P::Clipboard) ? P2P::Clipboard : nil))
      # Pantalla nueva con fondo pixel animado (ui.rb). Si no se puede montar
      # (falta el arte, otra version del motor...) se explica en el log y se
      # usan las ventanas de siempre: el menu nunca se queda sin abrir.
      @view = p2p_build_view
      if @view
        refresh
        p2p_menu_log("init ok (pantalla nueva)")
        return
      end
      # Menu a pantalla completa: la lista de comandos ocupa todo el ancho
      # arriba (Window_CommandPokemon.new acepta ancho fijo,
      # 051 - SpriteWindow.rb:3233) y la ventana de estado llena el resto
      # por debajo. Antes los comandos iban a la derecha y el estado abajo,
      # y con ventanas grandes uno tapaba al otro.
      @command = Window_CommandPokemon.new(P2P::MenuModel::COMMANDS, Graphics.width)
      @command.x = 0
      @command.y = 0
      # El estado empieza donde acaban los comandos y llega hasta el fondo:
      # no hay hueco ni solape posible pase lo que pase con el texto.
      alto = Graphics.height - @command.height.to_i
      alto = STATUS_HEIGHT if alto < STATUS_HEIGHT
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
        # Antes volvia al mapa sin decir nada: parecia que "Online" no hacia
        # nada. Ahora se explica en pantalla.
        begin
          Kernel.pbMessage("El menu Online se cerro por un error " +
                           "(#{error.class}: #{error.message}). Detalles en P2P/p2p.log.") if Kernel.respond_to?(:pbMessage)
        rescue Exception
        end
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
      if @view
        @view.update
      else
        @command.update
      end
      # Reto recibido o combate listo: se sigue en el mapa (battle_engine.rb).
      link = @model.respond_to?(:battle_link) ? @model.battle_link : nil
      if link && (link.ready? || link.incoming?)
        p2p_menu_log("combate #{link.state}: se cierra el menu y sigue en el mapa")
        return_to_previous
        return
      end
      refresh_live
      p2p_trade_tick
      if Input.trigger?(Input::B)
        P2P::UI.play(:cancel) if @view
        return_to_previous
      elsif Input.trigger?(Input::C) || (@view && @view.clicked?)
        return if @view && !@view.ready?
        index = current_index
        P2P::UI.play(:decision) if @view
        # Combatir/Intercambiar pueden tener que conectar primero (STUN
        # tarda 1-4 s): que se vea que esta trabajando.
        if (index == 0 || index == 1) && @model.respond_to?(:connected?) && !@model.connected?
          p2p_show_status("Preparando la conexion...")
          Graphics.update
        end
        begin
          p2p_menu_log("opcion #{index}")
          result = @model.choose(index)
        rescue Exception => error
          p2p_menu_log("opcion #{index} ERROR #{error.class}: #{error.message} | " +
                       (error.backtrace || []).first(6).join(" | "))
          p2p_show_status("Error: #{error.message}")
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
      p2p_show_status(@model.status.to_s)
    end

    # Opcion con el cursor (pantalla nueva o ventana de comandos).
    def current_index
      @view ? @view.index : @command.index
    end

    # Mensaje del menu: en la pantalla nueva va a la barra de abajo (la
    # tarjeta de enlace ya ensena el estado en vivo); si no, a la ventana.
    def p2p_show_status(text)
      if @view
        @view.message = text
      elsif @status
        @status.text = p2p_title + text.to_s
      end
    end

    def refresh_live
      return if @view
      actual = live_status
      return if actual.nil? || actual == @live
      @live = actual
      @status.text = p2p_title + actual if @status
    end

    def live_status
      return nil unless @runtime.respond_to?(:status)
      text = @runtime.status.to_s
      # Linea del combate en lugar de la ultima (la ventana tiene 4 libres).
      link = @model.respond_to?(:battle_link) ? @model.battle_link : nil
      battle = link ? link.status_text : nil
      if battle
        lines = text.split("\n")[0, 3]
        text = (lines + [battle]).join("\n")
      end
      text
    end

    # Primera linea de la ventana de estado: version del mod.
    def p2p_title
      "Online - PokePeer #{P2P::MOD_VERSION}\n"
    end

    def dispose
      @view.dispose if @view
      @view = nil
      @command.dispose if @command
      @status.dispose if @status
    end

    attr_reader :view

    private

    def p2p_build_view
      return nil unless defined?(P2P::UI) && P2P::UI.respond_to?(:available?)
      unless P2P::UI.available?
        faltan = P2P::UI.respond_to?(:missing_gfx) ? P2P::UI.missing_gfx : []
        p2p_menu_log("pantalla nueva no disponible" +
                     (faltan.empty? ? "" : " (faltan P2P/gfx: #{faltan.join(', ')})") +
                     "; se usan las ventanas")
        return nil
      end
      P2P::UI::MenuView.new(P2P::MenuModel::COMMANDS, @runtime, P2P::MOD_VERSION)
    rescue Exception => error
      p2p_menu_log("pantalla nueva fallo (#{error.class}: #{error.message}) | " +
                   (error.backtrace || []).first(4).join(" | ") + "; se usan las ventanas")
      nil
    end

    # Caja de texto del juego. Firma real:
    # pbMessageFreeText(message,currenttext,passwordbox,maxlength,width=240)
    # (054 - TextEntry.rb:816). Ademas:
    #   * Ctrl+V: engancha Window_TextEntry_Keyboard (P2P::Paste).
    #   * Input.text_input = true mientras esta abierta: si esta en false,
    #     mkxp-z para la entrada de texto de SDL (src/eventthread.cpp:468-475)
    #     y Input.gets (054 - TextEntry.rb:780) no recibe nada, ni teclear.
    #     El buscador de la mochila lo deja en false al cerrar
    #     (234 - DP Scripting Utilities.rb:80-84; lo usa 237 - BagSearcher.rb:17),
    #     y desde ahi la caja salia pero no se podia escribir. Se restaura
    #     el valor anterior al cerrar.
    #   * 48 caracteres: el codigo con guiones mide 39.
    def p2p_free_text(message, prefill)
      P2P::Paste.install_hook
      previous = nil
      changed = false
      begin
        if Input.respond_to?(:text_input=)
          previous = Input.respond_to?(:text_input) ? Input.text_input : nil
          Input.text_input = true
          changed = true
        end
      rescue Exception => error
        p2p_menu_log("Input.text_input no disponible: #{error.class}: #{error.message}")
      end
      begin
        Kernel.pbMessageFreeText(message.to_s, prefill.to_s, false, 48,
                                 Graphics.width - 64)
      ensure
        begin
          Input.text_input = previous if changed && !previous.nil?
        rescue Exception
        end
      end
    end

    def p2p_trade
      return "Intercambiar no esta disponible (falta trade_ui.rb)" unless defined?(P2P::Trade::Flow)
      P2P::Trade::Flow.new(@runtime, P2P::Trade::GameUi.new, P2P::Trade::GameAdapter.new).run
    end

    # Intercambios pendientes con el jugador conectado y avisos de ofertas.
    def p2p_trade_tick
      return unless defined?(P2P::Trade) && P2P::Trade.respond_to?(:menu_tick)
      P2P::Trade.menu_tick(@runtime, P2P::Trade::GameAdapter.new,
                           proc { |text| Kernel.pbMessage(text) if Kernel.respond_to?(:pbMessage) })
    rescue Exception => error
      p2p_menu_log("intercambio: #{error.class}: #{error.message}")
    end

    def p2p_menu_log(message)
      P2P::Loader.boot_log("P2POnlineMenu: " + message.to_s) if defined?(P2P::Loader)
    rescue Exception
    end

    # Vuelve a la misma instancia de Scene_Map que estaba activa, no a una nueva.
    def return_to_previous
      # Lo que queda abierto sigue vivo a proposito (la sala espera el codigo
      # de vuelta aunque se cierre el menu; el runtime se bombea desde
      # Graphics.update). Se registra para que el log lo diga.
      begin
        if @runtime.respond_to?(:describe)
          p2p_menu_log("al salir sigue en segundo plano: #{@runtime.describe}")
        end
      rescue Exception
      end
      @view.outro if @view
      scene = @previous
      scene = Scene_Map.new if !scene || scene == self
      $scene = scene
    end
  end
end
