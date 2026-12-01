# PokePeer Online - equipos aleatorios del combate (Ruby 1.8.7 compatible)
#
# Modo "Aleatorio" del combate link (docs/combate.md, «Modo aleatorio»): cada
# jugador recibe 6 Pokemon al azar, todos a nivel 50 y en su ultima evolucion
# (si la especie evoluciona); fuera de eso puede salir cualquier especie del
# juego, con sus objetos, naturaleza, EVs y movimientos al azar.
#
# No se inventa ningun generador: se usa el de la Fabrica de Batalla del
# propio juego (Pokemon Essentials v16 dentro de Pokemon Z v2.18):
#   pbBattleFactoryRules(false, true)  157 - PBattle_OrgBattleRules.rb:1425
#     nivel abierto (100; ver game_generator), sin Unown (solo tiene Poder
#     Oculto), clausula de especie y de objeto. Despues se baja a nivel 50.
#   pbRandomPokemonFromRule(rule, trainer)  158 - PBattle_OrgBattleGenerator.rb:318
#     especie (con preferencia por las de estadisticas altas), naturaleza,
#     EVs, objeto equipado y 4 movimientos de los que puede aprender
#     (pbGetLegalMoves2 :72: por nivel, MT y huevo), y crea el Pokemon con
#     PBPokemon#createPokemon (156 - PBattle_OrgBattle.rb:193, IVs 31).
#   pbGetEvolvedFormData(species)  127 - Pokemon_Evolution.rb:71
#     vacio = la especie ya no evoluciona: es una ultima evolucion.
#
# Lo unico propio es el bucle que pide Pokemon al generador hasta tener el
# equipo: descarta los que aun evolucionan y aplica las clausulas de equipo
# del juego (SpeciesClause / ItemClause, 157:574/:639), y entre intento e
# intento llama a `tick` para que la pantalla (y con ella la sesion, que se
# bombea desde Graphics.update) no se congele.
#
# El generador usa el `rand` normal del juego: cada jugador genera SU equipo
# en su PC y lo manda por la red como cualquier otro equipo (BATTLE_TEAM).
# A partir de ahi el combate es el de siempre, con las copias decodificadas
# de los dos blobs, y el lockstep no depende de como se genero.
#
# Reto aleatorio de Z (248 - RandomMain.rb): con su interruptor encendido
# (RandomizedChallenge::SWITCH, el 409) PokeBattle_Pokemon.new cambia la
# especie por otra al azar (:1010-1014) y resetea los movimientos. Mientras se
# genera el equipo el interruptor se apaga y luego se deja como estaba, para
# que lo que sale sea lo que el generador eligio.
module P2P
  module RandomTeam
    SIZE = 6 unless const_defined?(:SIZE)
    LEVEL = 50 unless const_defined?(:LEVEL)
    # Intentos (Pokemon pedidos al generador) para un equipo. Mas o menos la
    # mitad de las especies del juego son ultimas evoluciones y el generador
    # prefiere las fuertes, asi que lo normal son 8-10. A partir de
    # RELAX_AFTER se deja de exigir la clausula de objeto (la de especie
    # nunca).
    MAX_ATTEMPTS = 150 unless const_defined?(:MAX_ATTEMPTS)
    RELAX_AFTER = 60 unless const_defined?(:RELAX_AFTER)
    # PokeBattle_Pokemon::EVSTATLIMIT (123 - PokeBattle_Pokemon.rb:59). El
    # generador reparte EVLIMIT (510) entre las estadisticas marcadas y con
    # una sola marca le daria 510 a una (el codec no admite mas de 255).
    EV_STAT_LIMIT = 252 unless const_defined?(:EV_STAT_LIMIT)

    @final_cache = {}

    class << self
      # proc { |linea| } para el log (opcional).
      attr_accessor :log
    end

    # ¿Estan en este juego las funciones de la Fabrica de Batalla?
    def self.available?
      !!(defined?(pbRandomPokemonFromRule) && defined?(pbBattleFactoryRules) &&
         defined?(pbGetEvolvedFormData))
    end

    # Equipo nuevo (Array de Pokemon). opts:
    #   :size, :level          por defecto 6 y 50
    #   :tick                  proc { |hechos, total| } antes de cada intento
    #   :generator             proc { pokemon } (por defecto el del juego)
    #   :fully_evolved         proc { |especie| true/false } (por defecto el del juego)
    # Lanza P2P::Error si no consigue el equipo.
    def self.generate(opts = {})
      size = (opts[:size] || SIZE).to_i
      level = (opts[:level] || LEVEL).to_i
      generator = opts[:generator] || game_generator(level)
      final = opts[:fully_evolved] || proc { |species| fully_evolved?(species) }
      tick = opts[:tick]
      team = []
      attempts = 0
      while team.size < size
        attempts += 1
        if attempts > MAX_ATTEMPTS
          raise P2P::Error, "no se pudo generar el equipo aleatorio " +
                            "(#{team.size} de #{size} tras #{MAX_ATTEMPTS} intentos)"
        end
        tick.call(team.size, size) if tick
        pkmn = generator.call
        next unless pkmn && pkmn.respond_to?(:species)
        next unless final.call(pkmn.species)
        next unless team_ok?(team, pkmn, attempts > RELAX_AFTER)
        finish(pkmn, level)
        team << pkmn
      end
      note("equipo aleatorio generado en #{attempts} intentos: " +
           team.map { |p| describe(p) }.join(", "))
      team
    end

    # Equipo nuevo ya listo para mandar: { :team, :blob, :names }. Apaga el
    # interruptor del reto aleatorio de Z mientras genera (ver cabecera).
    def self.build(opts = {})
      team = without_randomizer { generate(opts) }
      blob = P2P::BattleTeam.encode(team, opts[:codec])
      { :team => team, :blob => blob, :names => team.map { |p| name_of(p) } }
    end

    # Clausulas de equipo de la Fabrica: sin especies repetidas y (salvo
    # relajado) sin objetos repetidos. Usa las clases del juego si estan.
    # OJO: dentro de Pokemon Z `Array#+` MODIFICA el array de la izquierda
    # (`a + [x]` deja `a` con x y devuelve el mismo objeto; comprobado en el
    # juego con tools/ingame_random_test.rb). Con `team + [pkmn]` cada
    # candidato acababa dentro del equipo aunque se rechazara. Copia y push.
    def self.team_ok?(team, pkmn, relaxed = false)
      candidate = team.dup.push(pkmn)
      if defined?(::SpeciesClause)
        return false unless ::SpeciesClause.new.isValid?(candidate)
      else
        return false if team.any? { |p| p.species == pkmn.species }
      end
      return true if relaxed
      if defined?(::ItemClause) && pkmn.respond_to?(:hasItem?)
        return false unless ::ItemClause.new.isValid?(candidate)
      else
        item = item_of(pkmn)
        return false if item > 0 && team.any? { |p| item_of(p) == item }
      end
      true
    end

    # Retoques sobre lo que da el generador: EVs dentro del limite del juego,
    # el nivel pedido, estadisticas recalculadas y PS llenos.
    def self.finish(pkmn, level)
      ev = pkmn.respond_to?(:ev) ? pkmn.ev : nil
      if ev.is_a?(Array)
        limit = ev_stat_limit
        ev.each_index { |i| ev[i] = limit if ev[i].to_i > limit }
      end
      pkmn.level = level if pkmn.respond_to?(:level=) && pkmn.level != level
      pkmn.calcStats if pkmn.respond_to?(:calcStats)
      pkmn.heal if pkmn.respond_to?(:heal)
      pkmn
    end

    # ¿Es una ultima evolucion (o una especie sin evoluciones)? Datos del
    # juego (127 - Pokemon_Evolution.rb:71), con cache por especie.
    def self.fully_evolved?(species)
      return @final_cache[species] if @final_cache.has_key?(species)
      @final_cache[species] = pbGetEvolvedFormData(species).empty?
    end

    # El generador del juego con las reglas de la Fabrica de nivel abierto
    # (100). Con las de nivel 50 el generador descarta las especies que no se
    # pueden tener a ese nivel (`level < minimumLevel`, 158:335, con
    # pbGetMinimumLevel 127:151): Dragonite, Tyranitar o Hydreigon (55),
    # Dragapult (60)... A nivel 100 sale cualquiera, con movimientos de toda
    # su lista, y `finish` lo deja a nivel 50 (como el nivel de la regla).
    def self.game_generator(level = LEVEL)
      raise P2P::Error, "este juego no tiene el generador de la Fabrica de Batalla" unless available?
      rule = pbBattleFactoryRules(false, true)
      trainer = (defined?($Trainer) && $Trainer) ? $Trainer : nil
      proc { pbRandomPokemonFromRule(rule, trainer) }
    end

    # Interruptor del reto aleatorio de Z (248 - RandomMain.rb:6), o nil.
    def self.randomizer_switch
      return nil unless defined?(::RandomizedChallenge)
      return nil unless ::RandomizedChallenge.const_defined?(:SWITCH)
      ::RandomizedChallenge::SWITCH
    rescue Exception
      nil
    end

    def self.without_randomizer
      switches = defined?($game_switches) ? $game_switches : nil
      id = randomizer_switch
      was_on = false
      if switches && id
        was_on = switches[id] ? true : false
        switches[id] = false if was_on
      end
      yield
    ensure
      switches[id] = true if switches && id && was_on
    end

    def self.ev_stat_limit
      if defined?(::PokeBattle_Pokemon) && ::PokeBattle_Pokemon.const_defined?(:EVSTATLIMIT)
        return ::PokeBattle_Pokemon::EVSTATLIMIT
      end
      EV_STAT_LIMIT
    rescue Exception
      EV_STAT_LIMIT
    end

    def self.item_of(pkmn)
      pkmn.respond_to?(:item) ? pkmn.item.to_i : 0
    end

    def self.name_of(pkmn)
      if defined?(::PBSpecies) && ::PBSpecies.respond_to?(:getName)
        name = ::PBSpecies.getName(pkmn.species) rescue nil
        return name.to_s if name && !name.to_s.empty?
      end
      pkmn.respond_to?(:name) ? pkmn.name.to_s : "##{pkmn.species}"
    end

    def self.describe(pkmn)
      "#{name_of(pkmn)} (especie #{pkmn.species}, objeto #{item_of(pkmn)})"
    end

    def self.note(message)
      return unless @log
      @log.call("P2P Combate " + message.to_s)
    rescue Exception
    end
  end
end
