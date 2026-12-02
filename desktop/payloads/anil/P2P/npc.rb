# PokePeer Online - acceso al menu Online hablando con la recepcionista de
# los Centros Pokemon (Ruby 1.8.7 compatible).
#
# La NPC: evento "Move Deleter" con el sprite Graphics/Characters/campesinaw
# (chica de pelo castano rojizo tras el mostrador, junto a las flores).
# Esta en los 23 Centros Pokemon de v2.18 en (8,6), salvo el mapa 463, con la
# misma lista de comandos:
#   101 "Hola, Aspirante! Que necesitas?" (con signos de apertura)
#   102 ["Recordar movimiento", "Niveles de los lideres", "Exportar equipo"]
# Se anade "Online" a esas opciones EN MEMORIA y solo mientras se muestran; no
# se toca Data/Map*.rxdata ni Scripts.rxdata.
#
# Enganche: Interpreter#command_101 (053 - Messages.rb:565). En Essentials el
# Show Text absorbe el Show Choices siguiente (:592-594), muestra las opciones
# con Kernel.pbMessage(message, cmdlist, commands[1]) (:640) y guarda el indice
# elegido en @branch[indent] (:641). Cada "When" (command_402,
# 039 - Interpreter.rb:644) compara ese indice: "Online" ocupa el indice 3,
# ningun When lo reclama y el evento sigue hasta su final (404, etiqueta Fin)
# sin ejecutar nada mas. El menu se abre en el siguiente Scene_Map#update,
# cuando el evento ya termino (ver P2P::Loader.request_menu).
#
# Respaldo cuando no esta la recepcionista: el interruptor 759 "NPCS
# desaparecidos" (lo enciende la historia en los mapas 460 y 461 y lo apaga
# el 502) vacia los Centros. Con el activo tienen una pagina vacia la
# recepcionista, la enfermera, la tienda y tambien el anciano del PC
# ("Move Deleter" en (15,6), que solo llama a pbPokeCenterPC,
# 145 - PScreen_Storage.rb:3103); asi que una opcion en el PC no serviria
# justo cuando hace falta. Lo que sigue ahi en 22 de los 23 Centros (todos
# menos el 463) es el Tablon de Misiones: evento "size(2,1)" en (5,5) con un
# texto y una llamada al evento comun 51 (la lista de encargos). Al leerlo
# con el 759 activo se pregunta "Abrir el menu Online?" con
# Kernel.pbConfirmMessage (053 - Messages.rb:1022). Si se elige Si, el resto
# del evento (la lista de encargos) se salta y el menu se abre al terminar.
module P2P
  module Npc
    SPRITE = "campesinaw" unless const_defined?(:SPRITE)
    LABEL = "Online" unless const_defined?(:LABEL)
    # Opciones originales que la identifican (texto ASCII, sin tildes).
    MARKERS = ["Recordar movimiento", "Exportar equipo"] unless const_defined?(:MARKERS)
    # Centros Pokemon de v2.18 segun Data/MapInfos.rxdata. Respaldo por si el
    # nombre del mapa no se puede leer o esta traducido. El Gran Hotel
    # Luminalia (mapas 405 y 429) tiene la misma NPC pero no es un Centro.
    CENTER_MAPS = [10, 18, 30, 60, 82, 104, 114, 134, 142, 164, 174, 175, 239,
                   259, 273, 295, 307, 311, 357, 394, 399, 452,
                   463] unless const_defined?(:CENTER_MAPS)
    CENTER_NAME = /Centro Pok|Pok.{1,2}mon Center/i unless const_defined?(:CENTER_NAME)
    # Respaldo (ver arriba). BOARD_ALWAYS = true lo ofreceria siempre, no
    # solo cuando falta la recepcionista.
    MISSING_SWITCH = 759 unless const_defined?(:MISSING_SWITCH)
    # ".{1,2}": en Ruby 1.8.7 sin $KCODE la "o" con tilde son dos bytes.
    BOARD_TEXT = /Tabl.{1,2}n de Misiones/ unless const_defined?(:BOARD_TEXT)
    BOARD_ALWAYS = false unless const_defined?(:BOARD_ALWAYS)
    BOARD_QUESTION = "No hay nadie en la recepcion. \302\277Abrir el menu Online " +
                     "de PokePeer?" unless const_defined?(:BOARD_QUESTION)

    class << self
      # proc { |origen| } que se llama al elegir "Online". Por defecto pide
      # el menu al loader; los tests lo sustituyen.
      attr_accessor :on_online
      # proc { |pregunta| true/false }. Por defecto Kernel.pbConfirmMessage.
      attr_accessor :confirm
    end

    def self.log(message)
      if defined?(P2P::Loader) && P2P::Loader.respond_to?(:boot_log)
        P2P::Loader.boot_log(message)
      end
    end

    def self.ivar(object, name)
      return object.instance_variable_get(name)
    end

    # Opciones de un Show Choices que son las de la recepcionista. Si ya
    # traen "Online" (lista cambiada que se quedo en una partida guardada:
    # $MapFactory se guarda con los eventos, 143 - PScreen_Save.rb:184, y se
    # carga tal cual, 142 - PScreen_Load.rb:563) tambien valen: antes se
    # descartaban y "Online" salia en pantalla pero no hacia nada.
    def self.choices_match?(choices)
      return false unless choices.is_a?(Array)
      MARKERS.each do |marker|
        return false unless choices.include?(marker)
      end
      return true
    end

    def self.center_map?(map_id)
      return true if CENTER_MAPS.include?(map_id.to_i)
      name = nil
      begin
        if defined?($game_map) && $game_map && $game_map.respond_to?(:name) &&
           (!$game_map.respond_to?(:map_id) || $game_map.map_id == map_id)
          name = $game_map.name
        end
      rescue Exception
        name = nil
      end
      return !!(name.is_a?(String) && name =~ CENTER_NAME)
    end

    def self.npc_event?(event_id)
      return false unless event_id.is_a?(Integer) && event_id > 0
      return false unless defined?($game_map) && $game_map && $game_map.respond_to?(:events)
      events = $game_map.events
      event = events ? events[event_id] : nil
      return false unless event && event.respond_to?(:character_name)
      return event.character_name.to_s == SPRITE
    end

    # Devuelve el comando Show Choices (code 102) de la recepcionista que el
    # command_101 en curso va a mostrar, o nil si no es ella.
    def self.choice_command(interpreter)
      list = ivar(interpreter, "@list")
      index = ivar(interpreter, "@index")
      return nil unless list.is_a?(Array) && index.is_a?(Integer)
      i = index + 1
      # Mismo recorrido que command_101: salta las lineas extra (401).
      while list[i] && list[i].code == 401
        i += 1
      end
      command = list[i]
      return nil unless command && command.code == 102
      params = command.parameters
      return nil unless params.is_a?(Array) && choices_match?(params[0])
      # Desde aqui son las opciones de la recepcionista: cada descarte deja
      # una linea en el log (antes no quedaba nada y no habia forma de saber
      # por que "Online" no aparecia o no hacia nada).
      cancel = params[1].to_i
      online = params[0].index(LABEL) || params[0].length
      if cancel > 0 && cancel - 1 == online
        log("recepcionista: cancelar coincide con el indice de Online; no se toca")
        return nil
      end
      unless npc_event?(ivar(interpreter, "@event_id"))
        log("recepcionista: opciones suyas pero el evento " +
            "#{ivar(interpreter, '@event_id').inspect} no es #{SPRITE}; sin Online")
        return nil
      end
      map_id = ivar(interpreter, "@map_id")
      map_id = $game_map.map_id if map_id.nil? && defined?($game_map) && $game_map
      unless center_map?(map_id)
        log("recepcionista: el mapa #{map_id.inspect} no es un Centro Pokemon; sin Online")
        return nil
      end
      return command
    end

    # Ejecuta el command_101 original con "Online" anadido a las opciones y
    # las restaura siempre, aunque el original lance una excepcion.
    def self.with_online(interpreter, command)
      params = command.parameters
      original = params[0]
      online_index = original.index(LABEL)
      if online_index
        log("recepcionista: los datos del evento ya traian Online " +
            "(indice #{online_index}); se usa ese")
      else
        online_index = original.length
        params[0] = original + [LABEL]
      end
      log("recepcionista: opcion Online ofrecida (mapa " +
          ivar(interpreter, "@map_id").to_s + ", evento " +
          ivar(interpreter, "@event_id").to_s + ")")
      result = nil
      begin
        result = yield
      ensure
        params[0] = original
      end
      # command_101 devuelve false si ya habia un mensaje abierto
      # (053 - Messages.rb:566-568): no se mostro nada y el Interpreter lo
      # repite en el siguiente frame (se vuelve a ofrecer).
      if result == false
        log("recepcionista: habia otro mensaje abierto; las opciones se " +
            "mostraran en el siguiente frame")
        return result
      end
      branch = ivar(interpreter, "@branch")
      elegido = branch.is_a?(Hash) ? branch[command.indent] : nil
      if elegido == online_index
        # Ningun When coincide: el evento acaba sin hacer nada mas.
        branch.delete(command.indent)
        log("recepcionista: Online elegido")
        chosen
      else
        log("recepcionista: se eligio otra opcion (indice #{elegido.inspect}, " +
            "Online es #{online_index})")
      end
      return result
    end

    def self.chosen(origin = "la recepcionista")
      if on_online
        on_online.call(origin)
      elsif defined?(P2P::Loader) && P2P::Loader.respond_to?(:request_menu)
        P2P::Loader.request_menu(origin)
      end
    end

    # --- respaldo: Tablon de Misiones ------------------------------------------

    def self.receptionist_missing?
      return false unless defined?($game_switches) && $game_switches
      return !!$game_switches[MISSING_SWITCH]
    rescue Exception
      return false
    end

    # Verdadero si el command_101 en curso es el texto del Tablon de Misiones
    # de un Centro Pokemon y hay que ofrecer Online.
    def self.board_command?(interpreter)
      return false unless BOARD_ALWAYS || receptionist_missing?
      list = ivar(interpreter, "@list")
      index = ivar(interpreter, "@index")
      return false unless list.is_a?(Array) && index.is_a?(Integer)
      command = list[index]
      return false unless command && command.code == 101
      text = command.parameters[0]
      return false unless text.is_a?(String) && text =~ BOARD_TEXT
      # Solo eventos del mapa (no eventos comunes ni llamadas sin evento).
      event_id = ivar(interpreter, "@event_id")
      return false unless event_id.is_a?(Integer) && event_id > 0
      map_id = ivar(interpreter, "@map_id")
      map_id = $game_map.map_id if map_id.nil? && defined?($game_map) && $game_map
      return center_map?(map_id)
    end

    def self.ask(question)
      return confirm.call(question) if confirm
      return false unless Kernel.respond_to?(:pbConfirmMessage)
      return !!Kernel.pbConfirmMessage(question)
    end

    # Tras mostrar el texto del tablon: pregunta y, si dice que si, salta el
    # resto del evento (el siguiente paso del Interpreter llega al final,
    # 039 - Interpreter.rb:291-296) y pide el menu.
    def self.offer_from_board(interpreter)
      log("tablon de misiones: sin recepcionista (interruptor #{MISSING_SWITCH}); " +
          "se ofrece Online (mapa #{ivar(interpreter, '@map_id')}, evento " +
          "#{ivar(interpreter, '@event_id')})")
      unless ask(BOARD_QUESTION)
        log("tablon de misiones: Online no elegido")
        return false
      end
      list = ivar(interpreter, "@list")
      if list.is_a?(Array) && list.size >= 2
        interpreter.instance_variable_set("@index", list.size - 2)
      end
      log("tablon de misiones: Online elegido")
      chosen("el tablon de misiones")
      return true
    end

    def self.installed?(klass = nil)
      klass ||= (defined?(::Interpreter) ? ::Interpreter : nil)
      return !!(klass && klass.method_defined?(:p2p_command_101_without_online))
    end

    # Parchea Interpreter#command_101. Idempotente.
    def self.install(klass = nil)
      klass ||= (defined?(::Interpreter) ? ::Interpreter : nil)
      unless klass && klass.method_defined?(:command_101)
        log("Interpreter#command_101 no disponible; sin acceso por la recepcionista")
        return false
      end
      klass.class_eval do
        unless method_defined?(:p2p_command_101_without_online)
          alias_method :p2p_command_101_without_online, :command_101
        end

        define_method(:command_101) do
          command = nil
          begin
            command = P2P::Npc.choice_command(self)
          rescue Exception => error
            P2P::Npc.log("error identificando a la recepcionista: " +
                         "#{error.class}: #{error.message}")
            command = nil
          end
          board = false
          if command.nil?
            begin
              board = P2P::Npc.board_command?(self)
            rescue Exception => error
              P2P::Npc.log("error con el tablon de misiones: #{error.class}: #{error.message}")
              board = false
            end
          end
          if command
            P2P::Npc.with_online(self, command) { p2p_command_101_without_online }
          elsif board
            result = p2p_command_101_without_online
            # false = habia otro mensaje abierto; el Interpreter lo repite.
            if result
              begin
                P2P::Npc.offer_from_board(self)
              rescue Exception => error
                P2P::Npc.log("error ofreciendo Online en el tablon: #{error.class}: #{error.message}")
              end
            end
            result
          else
            p2p_command_101_without_online
          end
        end
      end
      log("Interpreter#command_101 parcheado (recepcionista '#{SPRITE}' " +
          "de los Centros Pokemon = opcion #{LABEL}; respaldo en el Tablon " +
          "de Misiones con el interruptor #{MISSING_SWITCH})")
      return true
    end
  end
end
