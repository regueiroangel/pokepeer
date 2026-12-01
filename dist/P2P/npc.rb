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
    CENTER_NAME = /Centro Pok|Pok.mon Center/i unless const_defined?(:CENTER_NAME)

    class << self
      # proc { } que se llama al elegir "Online". Por defecto pide el menu
      # al loader; los tests lo sustituyen.
      attr_accessor :on_online
    end

    def self.log(message)
      if defined?(P2P::Loader) && P2P::Loader.respond_to?(:boot_log)
        P2P::Loader.boot_log(message)
      end
    end

    def self.ivar(object, name)
      return object.instance_variable_get(name)
    end

    # Opciones de un Show Choices que son las de la recepcionista.
    def self.choices_match?(choices)
      return false unless choices.is_a?(Array)
      return false if choices.include?(LABEL)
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
      # Si cancelar devolviera el mismo indice que "Online", no tocar nada.
      cancel = params[1].to_i
      return nil if cancel > 0 && cancel - 1 == params[0].length
      return nil unless npc_event?(ivar(interpreter, "@event_id"))
      map_id = ivar(interpreter, "@map_id")
      map_id = $game_map.map_id if map_id.nil? && defined?($game_map) && $game_map
      return nil unless center_map?(map_id)
      return command
    end

    # Ejecuta el command_101 original con "Online" anadido a las opciones y
    # las restaura siempre, aunque el original lance una excepcion.
    def self.with_online(interpreter, command)
      params = command.parameters
      original = params[0]
      online_index = original.length
      params[0] = original + [LABEL]
      log("recepcionista: opcion Online ofrecida (mapa " +
          ivar(interpreter, "@map_id").to_s + ", evento " +
          ivar(interpreter, "@event_id").to_s + ")")
      result = nil
      begin
        result = yield
      ensure
        params[0] = original
      end
      branch = ivar(interpreter, "@branch")
      if branch.is_a?(Hash) && branch[command.indent] == online_index
        # Ningun When coincide: el evento acaba sin hacer nada mas.
        branch.delete(command.indent)
        log("recepcionista: Online elegido")
        chosen
      end
      return result
    end

    def self.chosen
      if on_online
        on_online.call
      elsif defined?(P2P::Loader) && P2P::Loader.respond_to?(:request_menu)
        P2P::Loader.request_menu("recepcionista")
      end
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
          if command
            P2P::Npc.with_online(self, command) { p2p_command_101_without_online }
          else
            p2p_command_101_without_online
          end
        end
      end
      log("Interpreter#command_101 parcheado (recepcionista '#{SPRITE}' " +
          "de los Centros Pokemon = opcion #{LABEL})")
      return true
    end
  end
end
