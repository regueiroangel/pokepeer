# PokePeer Online - combate link sobre PokeBattle_Battle (Ruby 1.8.7 compatible)
#
# P2P::LinkBattle es un modulo con los metodos que cambian en un combate
# link. Se incluye en P2PLinkBattle < PokeBattle_Battle (BattleGame.install,
# solo con el juego cargado) y, en los tests, en una batalla falsa que imita
# la API de Essentials. Este archivo se puede cargar sin el juego.
#
# Referencias (Pokemon Z v2.18, scripts extraidos):
#   pbRandom / pbAIRandom = rand global   085 - PokeBattle_Battle.rb:264-270
#   rand global redefinido                207 - Menu Mejorado.rb:1102-1121
#   rand suelto en un movimiento          084 - PokeBattle_MoveEffects.rb:10158
#   pbCommandPhase                        085 - PokeBattle_Battle.rb:2996-3136
#   pbSwitch (cambios tras debilitarse)   085 - PokeBattle_Battle.rb:1417-1491
#   pbSwitchInBetween / pbSwitchPlayer    085 - PokeBattle_Battle.rb:1756-1774
#     (los llama Battler para Boton Escape, Mudar, Ida y Vuelta... 081:3764/3786)
#   pbEndOfBattle (dinero, Pokerus, $Trainer.party) 085 - PokeBattle_Battle.rb:4408-4553
#   pbGainEXP (EXP y evolucion)           085:2151, 203 - RepExp.rb:519
#   pbHasMegaRing ($PokemonBag)           085 - PokeBattle_Battle.rb:687-694
#   escena: pbCommandMenu/pbFightMenu/pbSwitch 088 - PokeBattle_Scene.rb:2331/2402/2649
#   PBDebug.logonerr traga StandardError  043 - PBDebug.rb:2-15 (por eso aqui
#     todo fallo propio se convierte en pbAbort, que es Exception).
module P2P
  module LinkBattle
    attr_reader :p2p_link, :p2p_rng, :p2p_local, :p2p_seq, :p2p_outcome

    # opts: :seed, :local_index (0 anfitrion / 1 invitado), :names
    # ({0 => nombre, 1 => nombre}), :clock, :turn_limit, :turn_warn, :end_wait
    def p2p_setup(link, opts = {})
      @p2p_link = link
      @p2p_local = opts[:local_index].to_i
      @p2p_rng = P2P::BattleRng.new(opts[:seed])
      @p2p_seq = 0
      @p2p_clock = opts[:clock] || proc { Time.now.to_f }
      @p2p_names = opts[:names] || {}
      @p2p_turn_limit = (opts[:turn_limit] || P2P::BattleLink::TURN_LIMIT).to_f
      @p2p_turn_warn = (opts[:turn_warn] || P2P::BattleLink::TURN_WARN).to_f
      @p2p_end_wait = (opts[:end_wait] || P2P::BattleLink::END_WAIT).to_f
      @p2p_outcome = nil
      @p2p_ui_side = nil
      self
    end

    def p2p_local?(index)
      (index.to_i & 1) == @p2p_local
    end

    def p2p_remote_name
      name = @p2p_names[1 - @p2p_local].to_s
      name.empty? ? "el otro jugador" : name
    end

    # --- PRNG compartido -----------------------------------------------------

    def pbRandom(x)
      @p2p_rng.rand(x)
    end

    # La IA no decide por nadie en un combate link, pero si algo la llama
    # tambien usa el PRNG compartido (mismo resultado en los dos).
    def pbAIRandom(x)
      @p2p_rng.rand(x)
    end

    # --- Sin efectos permanentes ---------------------------------------------

    # Sin experiencia, sin aprender movimientos y sin evolucion.
    def pbGainEXP
    end

    # Huir = rendirse; se trata en la fase de comandos. Nunca se escapa.
    def pbRun(idxPokemon, duringBattle = false)
      0
    end

    # Mega Aro: solo cuenta la mochila del jugador local para su indice; el
    # del otro lo comprobo su juego (la eleccion llega ya decidida).
    def pbHasMegaRing(battlerIndex)
      return true unless p2p_local?(battlerIndex)
      rings = defined?(PokeBattle_Battle::MEGARINGS) ? PokeBattle_Battle::MEGARINGS : []
      return false unless defined?($PokemonBag) && $PokemonBag
      rings.each do |ring|
        next if defined?(hasConst?) && !hasConst?(PBItems, ring)
        return true if $PokemonBag.pbQuantity(ring) > 0
      end
      false
    end

    # La pantalla de equipo de la escena usa party1order (088:2651) aunque
    # el indice sea del otro lado; mientras el invitado elige se le da el
    # orden de su equipo (party2). La logica usa @party1order directamente.
    def party1order
      @p2p_ui_side == 1 ? @party2order : @party1order
    end

    # --- Fase de comandos ----------------------------------------------------

    def pbCommandPhase
      @scene.pbBeginCommandPhase
      @scene.pbResetCommandIndices
      skip = p2p_effect(:SkipTurn)
      for i in 0...4
        @battlers[i].effects[skip] = false if skip
        if pbCanShowCommands?(i) || @battlers[i].isFainted?
          @choices[i][0] = 0
          @choices[i][1] = 0
          @choices[i][2] = nil
          @choices[i][3] = -1
        end
      end
      for i in 0...2
        for j in 0...@megaEvolution[i].length
          @megaEvolution[i][j] = -1 if @megaEvolution[i][j] >= 0
        end
      end
      p2p_guard do
        p2p_send_turn_hash
        p2p_check_stop
        seq = p2p_next_seq
        needed = (0...4).select { |i| p2p_needs_command?(i) }
        picks = {}
        needed.each do |i|
          next unless p2p_local?(i)
          choice = p2p_local_command(i)
          if choice[:kind] == :forfeit
            p2p_forfeit
            return
          end
          picks[i] = choice
          @p2p_link.send_choice(seq, i, choice[:kind], choice[:a], choice[:b], choice[:c])
        end
        needed.each do |i|
          next if p2p_local?(i)
          picks[i] = p2p_wait_choice(seq, i)
        end
        # Mismo orden y mismas llamadas en los dos juegos: el menu ya dejo
        # su eleccion en @choices, se borra y se registra igual que la remota.
        needed.each do |i|
          @choices[i][0] = 0
          @choices[i][1] = 0
          @choices[i][2] = nil
          @choices[i][3] = -1
          side = pbIsOpposing?(i) ? 1 : 0
          owner = pbGetOwnerIndex(i)
          @megaEvolution[side][owner] = -1 if @megaEvolution[side][owner] == i
        end
        needed.each { |i| p2p_apply_choice(i, picks[i]) }
      end
    end

    def p2p_needs_command?(i)
      return false if !@doublebattle && pbIsDoubleBattler?(i)
      return false if @choices[i][0] != 0
      return false if @battlers[i].isFainted?
      pbCanShowCommands?(i)
    end

    # Menu del jugador local. Devuelve {:kind, :a, :b, :c} o {:kind => :forfeit}.
    # Mismo recorrido que el original (085:3027-3131) sin Mochila ni Ball.
    def p2p_local_command(i)
      skydrop = p2p_effect(:SkyDrop)
      loop do
        cmd = pbCommandMenu(i)
        if cmd == 0
          if pbCanShowFightMenu?(i)
            loop do
              index = @scene.pbFightMenu(i)
              if index < 0
                side = pbIsOpposing?(i) ? 1 : 0
                owner = pbGetOwnerIndex(i)
                @megaEvolution[side][owner] = -1 if @megaEvolution[side][owner] == i
                break
              end
              next unless pbRegisterMove(i, index)
              target = -1
              if @doublebattle && defined?(PBTargets)
                thismove = @battlers[i].moves[index]
                kind = @battlers[i].pbTarget(thismove)
                if kind == PBTargets::SingleNonUser
                  target = @scene.pbChooseTarget(i, kind)
                  next if target < 0
                elsif kind == PBTargets::UserOrPartner
                  target = @scene.pbChooseTarget(i, kind)
                  next if target < 0 || (target & 1) == 1
                end
              end
              side = pbIsOpposing?(i) ? 1 : 0
              owner = pbGetOwnerIndex(i)
              mega = (@megaEvolution[side][owner] == i) ? 1 : 0
              return { :kind => P2P::BattleLink::MOVE, :a => index, :b => target, :c => mega }
            end
          else
            pbAutoChooseMove(i)
            return { :kind => P2P::BattleLink::AUTO, :a => 0, :b => -1, :c => 0 }
          end
        elsif skydrop && @battlers[i].effects[skydrop]
          pbDisplay(p2p_text("{1} no se puede liberar de la Caida Libre!",
                             @battlers[i].pbThis(true)))
        elsif cmd == 1
          pbDisplay("No se pueden usar objetos de la mochila en un combate online.")
        elsif cmd == 2
          pkmn = p2p_ui_switch(i, false, true)
          if pkmn >= 0 && pbCanSwitch?(i, pkmn, false)
            return { :kind => P2P::BattleLink::SWITCH, :a => pkmn, :b => -1, :c => 0 }
          end
        elsif cmd == 3
          if pbDisplayConfirm("Quieres rendirte? Perderas el combate.")
            return { :kind => :forfeit }
          end
        elsif cmd == 4 || cmd == 5
          pbDisplay("No se puede hacer en un combate online.")
        end
      end
    end

    # Registra una eleccion (local o remota) igual en los dos juegos.
    def p2p_apply_choice(i, choice)
      kind = choice[:kind]
      case kind
      when P2P::BattleLink::MOVE
        unless choice[:a] >= 0 && choice[:a] < 4 && pbRegisterMove(i, choice[:a], false)
          p2p_desync("el movimiento #{choice[:a]} de #{@battlers[i].pbThis} no se puede elegir aqui")
        end
        pbRegisterTarget(i, choice[:b]) if @doublebattle && choice[:b] >= 0
        if choice[:c] == 1
          if p2p_can_mega?(i)
            pbRegisterMegaEvolution(i)
          else
            p2p_desync("#{@battlers[i].pbThis} no puede megaevolucionar")
          end
        end
      when P2P::BattleLink::AUTO
        pbAutoChooseMove(i, false)
      when P2P::BattleLink::SWITCH
        unless pbRegisterSwitch(i, choice[:a])
          p2p_desync("cambio invalido al Pokemon #{choice[:a]}")
        end
      else
        p2p_desync("eleccion desconocida #{kind.inspect}")
      end
    end

    # Comprobacion simetrica (no mira la mochila ni interruptores: eso ya lo
    # hizo el menu del que eligio).
    def p2p_can_mega?(i)
      battler = @battlers[i]
      has = (battler.hasMega? rescue false)
      already = (battler.isMega? rescue false)
      side = pbIsOpposing?(i) ? 1 : 0
      owner = pbGetOwnerIndex(i)
      has && !already && @megaEvolution[side][owner] == -1
    end

    # --- Cambios -------------------------------------------------------------

    # Cambio a mitad de turno (Ida y Vuelta, Boton Escape, Mudar...): el lado
    # local elige en su pantalla, el otro llega por la red.
    def pbSwitchInBetween(index, lax, cancancel)
      p2p_guard do
        seq = p2p_next_seq
        if p2p_local?(index)
          pick = p2p_ui_switch(index, lax, cancancel)
          @p2p_link.send_choice(seq, index, P2P::BattleLink::SWITCH, pick, -1, 0)
          return pick
        end
        choice = p2p_wait_choice(seq, index)
        pick = choice[:a]
        valid = (pick == -1 && cancancel) ||
                (pick >= 0 && (lax ? pbCanSwitchLax?(index, pick, false) :
                                     pbCanSwitch?(index, pick, false)))
        p2p_desync("cambio invalido al Pokemon #{pick}") unless valid
        return pick
      end
    end

    def pbSwitchPlayer(index, lax, cancancel)
      p2p_ui_switch(index, lax, cancancel)
    end

    # Sustituto de los debilitados (085:1417-1491) en orden canonico: cada
    # lado elige el suyo en su pantalla, se espera el del otro y despues se
    # sacan los dos en orden de indice. Sin "estilo cambio" (shiftStyle).
    def pbSwitch(favorDraws = false)
      if !favorDraws
        return if @decision > 0
      else
        return if @decision == 5
      end
      pbJudge()
      return if @decision > 0
      p2p_guard do
        seq = p2p_next_seq
        needed = []
        for index in 0...4
          next if !@doublebattle && pbIsDoubleBattler?(index)
          next if @battlers[index] && !@battlers[index].isFainted?
          next if !pbCanChooseNonActive?(index)
          needed << index
        end
        return if needed.empty?
        picks = {}
        needed.each do |index|
          next unless p2p_local?(index)
          picks[index] = p2p_ui_switch(index, true, false)
          @p2p_link.send_choice(seq, index, P2P::BattleLink::SWITCH, picks[index], -1, 0)
        end
        needed.each do |index|
          next if p2p_local?(index)
          pick = p2p_wait_choice(seq, index)[:a]
          unless pick >= 0 && pbCanSwitchLax?(index, pick, false)
            p2p_desync("sustituto invalido #{pick} para el indice #{index}")
          end
          picks[index] = pick
        end
        switched = []
        needed.each do |index|
          newpoke = picks[index]
          newname = newpoke
          if p2p_illusion?(pbParty(index)[newpoke])
            newname = pbGetLastPokeInTeam(index)
          end
          pbRecallAndReplace(index, newpoke, newname)
          switched << index
        end
        priority = pbPriority
        for battler in priority
          battler.pbAbilitiesOnSwitchIn(true) if switched.include?(battler.index)
        end
      end
    end

    def p2p_ui_switch(index, lax, cancancel)
      @p2p_ui_side = index & 1
      begin
        return @scene.pbSwitch(index, lax, cancancel)
      ensure
        @p2p_ui_side = nil
      end
    end

    # --- Fin -----------------------------------------------------------------

    # Sin dinero, sin Pokerus, sin tocar $Trainer.party (los equipos del
    # combate son copias) y comprobando el resultado con el otro.
    def pbEndOfBattle(canlose = false)
      begin
        total, summary, list = P2P::BattleDigest.compute(self, @p2p_rng)
        @p2p_link.finish!(@decision, total)
        outcome = p2p_outcome_for(@decision)
        check = p2p_wait_end_check
        base = case outcome
               when :win then "\302\241Has ganado a #{p2p_remote_name}!"
               when :lose then "Has perdido contra #{p2p_remote_name}."
               else "Empate con #{p2p_remote_name}."
               end
        if check == :ok
          text = base
        elsif check.nil?
          text = base + " (no llego la confirmacion de #{p2p_remote_name})"
        else
          p2p_log("fin no coincide: #{check[1]}")
          list.each { |name, data| p2p_log("estado final #{name}: #{data}") }
          text = "El resultado no coincide con el de #{p2p_remote_name} " +
                 "(desincronizacion). No cuenta. Detalles en P2P/p2p.log."
          outcome = nil
        end
        @p2p_outcome = outcome
        # Musica de victoria solo en el lado que gana (la escena la elige
        # con @battle.opponent; los puntos que suma 231 - Sistema de
        # Puntos.rb:24-32 caen en la copia de $game_variables y se descartan).
        if outcome == :win && @scene.respond_to?(:pbTrainerBattleSuccess)
          begin
            @scene.pbTrainerBattleSuccess
          rescue StandardError
          end
        end
        pbDisplayPaused(text)
        @p2p_link.close_finished(outcome, text)
      rescue StandardError => error
        p2p_log("error al terminar: #{error.class}: #{error.message} | " +
                (error.backtrace || []).first(4).join(" | "))
      end
      @scene.pbEndBattle(@decision)
      @decision
    end

    # Decision canonica (1 gana el anfitrion/indice 0, 2 el invitado, 5
    # empate) vista desde el jugador local.
    def p2p_outcome_for(decision)
      case decision.to_i
      when 1 then @p2p_local == 0 ? :win : :lose
      when 2 then @p2p_local == 0 ? :lose : :win
      else :draw
      end
    end

    def p2p_wait_end_check
      started = @p2p_clock.call.to_f
      loop do
        @p2p_link.poll_inbox
        check = @p2p_link.end_check
        return check if check
        return nil if @p2p_link.connection == :lost
        return nil if @p2p_clock.call.to_f - started > @p2p_end_wait
        p2p_wait_frame("Comprobando el resultado con #{p2p_remote_name}...")
      end
    ensure
      p2p_wait_done
    end

    # --- Red -----------------------------------------------------------------

    def p2p_next_seq
      @p2p_seq += 1
    end

    def p2p_send_turn_hash
      total, summary, list = P2P::BattleDigest.compute(self, @p2p_rng)
      turn = @turncount.to_i
      @p2p_link.send_hash(turn, total, summary, list)
      p2p_log("turno #{turn}: hash #{total} (PRNG #{@p2p_rng.count} tiradas)")
    end

    # Espera la eleccion del otro para (seq, indice). Mientras: rendicion,
    # desync o caida del otro paran el combate; reconectando no cuenta para
    # el tiempo limite; pasado el limite se pregunta si seguir esperando.
    def p2p_wait_choice(seq, index)
      waited = 0.0
      last = @p2p_clock.call.to_f
      begin
        loop do
          @p2p_link.poll_inbox
          choice = @p2p_link.take_choice(seq, index)
          return choice if choice
          p2p_check_stop
          now = @p2p_clock.call.to_f
          paused = (@p2p_link.connection == :paused)
          waited += (now - last) unless paused
          last = now
          if waited >= @p2p_turn_limit
            p2p_wait_done
            answer = @scene.pbShowCommands("#{p2p_remote_name} no responde desde hace " +
              "#{waited.to_i} s. Que quieres hacer?",
              ["Seguir esperando", "Terminar el combate"], 0)
            if answer == 1
              @p2p_link.abandon!
              p2p_stop("Combate terminado: #{p2p_remote_name} no respondia. " +
                       "No cuenta y tu equipo esta como antes.")
            end
            waited = 0.0
            last = @p2p_clock.call.to_f
            next
          end
          if paused
            text = "Reconectando con #{p2p_remote_name}... (el combate esta en pausa)"
          elsif waited >= @p2p_turn_warn
            text = "Esperando a #{p2p_remote_name}... (#{(@p2p_turn_limit - waited).ceil} s)"
          else
            text = "Esperando a #{p2p_remote_name}..."
          end
          p2p_wait_frame(text)
        end
      ensure
        p2p_wait_done
      end
    end

    # Para el combate si el otro se rindio, se desincronizo o se fue.
    def p2p_check_stop
      stop = @p2p_link.remote_stop
      if stop
        @p2p_outcome = :win if stop["reason"].to_i == P2P::BattleLink::FORFEIT
        text = @p2p_link.describe_remote_end(stop)
        @p2p_link.close_remote(stop)
        p2p_stop(text)
      end
      desync = @p2p_link.desync
      if desync
        text = "Desincronizacion en el turno #{desync[:turn]} (#{desync[:parts].join(', ')}). " +
               "El combate se para y no cuenta. Detalles en P2P/p2p.log."
        @p2p_link.report_desync(text)
        p2p_stop(text)
      end
      if @p2p_link.connection == :lost
        @p2p_link.report_lost
        p2p_stop(@p2p_link.result[:text])
      end
    end

    def p2p_forfeit
      @p2p_link.forfeit!
      @p2p_outcome = :lose
      p2p_stop("Te has rendido. #{p2p_remote_name} gana el combate.")
    end

    def p2p_desync(detail)
      text = "Desincronizacion: #{detail}. El combate se para y no cuenta. " +
             "Detalles en P2P/p2p.log."
      p2p_log("DESYNC: #{detail}")
      @p2p_link.report_desync(text)
      p2p_stop(text)
    end

    # Muestra el motivo y aborta la batalla (pbAbort lanza
    # BattleAbortedException, que no es StandardError: PBDebug.logonerr no
    # la traga y pbStartBattle la recoge, 085:2748-2758).
    def p2p_stop(text)
      p2p_wait_done
      begin
        pbDisplayPaused(text)
      rescue StandardError
      end
      pbAbort
    end

    # Ejecuta el bloque; un fallo propio (StandardError) no se deja a
    # PBDebug.logonerr, que lo mostraria y seguiria desincronizado.
    def p2p_guard
      yield
    rescue StandardError => error
      p2p_log("ERROR en el combate: #{error.class}: #{error.message} | " +
              (error.backtrace || []).first(6).join(" | "))
      @p2p_link.report_error("#{error.class}: #{error.message}") if @p2p_link
      p2p_stop("Error en el combate online (#{error.message}). Se para; " +
               "tu equipo esta como antes. Detalles en P2P/p2p.log.")
    end

    def p2p_wait_frame(text)
      if @scene.respond_to?(:p2p_wait_frame)
        @scene.p2p_wait_frame(text)
      elsif defined?(Graphics)
        Graphics.update
        Input.update if defined?(Input)
      end
    end

    def p2p_wait_done
      @scene.p2p_wait_done if @scene.respond_to?(:p2p_wait_done)
    end

    # --- Utilidades ----------------------------------------------------------

    def p2p_effect(name)
      return nil unless defined?(PBEffects) && PBEffects.const_defined?(name)
      PBEffects.const_get(name)
    end

    def p2p_illusion?(pkmn)
      return false unless pkmn && defined?(PBAbilities) && defined?(isConst?)
      isConst?(pkmn.ability, PBAbilities, :ILLUSION)
    rescue StandardError
      false
    end

    def p2p_text(text, *args)
      result = text.dup
      args.each_with_index { |arg, i| result.gsub!("{#{i + 1}}", arg.to_s) }
      "\302\241" + result
    end

    def p2p_log(message)
      @p2p_link.send(:log, message) if @p2p_link
    rescue Exception
    end
  end

  # rand(...) suelto dentro del codigo de batalla (p. ej. 084:10158): con un
  # combate link en curso sale del PRNG compartido; si no, del rand de
  # siempre (super llega al rand global, 207 - Menu Mejorado.rb:1104).
  # El PRNG sale de la propia batalla (self o @battle del combatiente o del
  # movimiento) y, si no se alcanza, del combate link en curso.
  module BattleRandHook
    def rand(*args)
      battle = self.is_a?(P2P::LinkBattle) ? self : instance_variable_get(:@battle)
      rng = (battle && battle.respond_to?(:p2p_rng)) ? battle.p2p_rng : nil
      rng ||= P2P::BattleRng.current
      return rng.rand(*args) if rng
      super(*args)
    end
    private :rand
  end

  # Instalacion en el juego y arranque del combate desde el mapa.
  module BattleGame
    # Interruptores que la logica de batalla lee y que dependen de la
    # partida de cada uno: en el combate link valen false en los dos.
    #   279 / 453: cortan el combate a los 2 / 3 turnos (085:2941-2961)
    #   215: Poke Ball contra entrenador (085:80)
    #   557: EXP (085:2316)
    FORCED_OFF_SWITCHES = [279, 453, 215, 557] unless const_defined?(:FORCED_OFF_SWITCHES)

    class << self
      attr_reader :last_result
    end

    def self.log(message)
      P2P::Loader.boot_log("Combate: " + message.to_s) if defined?(P2P::Loader)
    rescue Exception
    end

    def self.installed?
      !!@installed
    end

    # Idempotente. Si el loader instala antes de que exista
    # PokeBattle_Battle (085), se reintenta desde map_update.
    def self.install
      return true if @installed
      return false unless defined?(PokeBattle_Battle)
      unless defined?(::P2PLinkBattle)
        Object.const_set(:P2PLinkBattle, Class.new(PokeBattle_Battle))
        ::P2PLinkBattle.send(:include, P2P::LinkBattle)
      end
      [:PokeBattle_Battle, :PokeBattle_Battler, :PokeBattle_Move].each do |name|
        next unless Object.const_defined?(name)
        klass = Object.const_get(name)
        klass.send(:include, P2P::BattleRandHook) unless klass.include?(P2P::BattleRandHook)
      end
      patch_scene
      @installed = true
      log("instalado (P2PLinkBattle, rand del combate y espera en la escena)")
      true
    rescue Exception => error
      log("FALLO al instalar: #{error.class}: #{error.message}")
      false
    end

    # Texto de espera en la ventana de mensajes de la escena de batalla
    # (088 - PokeBattle_Scene.rb:1357-1450: pbShowWindow, messagewindow).
    def self.patch_scene
      return unless defined?(PokeBattle_Scene)
      return if PokeBattle_Scene.method_defined?(:p2p_wait_frame)
      PokeBattle_Scene.class_eval do
        def p2p_wait_frame(text)
          pbShowWindow(PokeBattle_Scene::MESSAGEBOX)
          cw = @sprites["messagewindow"]
          if @p2p_wait_text != text
            cw.text = text
            @p2p_wait_text = text
          end
          pbGraphicsUpdate
          Input.update
          pbFrameUpdate(cw)
        end

        def p2p_wait_done
          return unless @p2p_wait_text
          @p2p_wait_text = nil
          cw = @sprites["messagewindow"]
          cw.text = "" if cw
          cw.visible = false if cw
        end
      end
    end

    # Llamado desde Scene_Map#update (p2p_loader.rb). Pregunta por los retos
    # recibidos, arranca el combate cuando esta listo y avisa de los finales
    # que pasaron fuera del combate (rechazo, caducidad...).
    def self.map_update(scene)
      install unless @installed
      link = P2P::BattleNet.link
      return false unless link
      return false if P2P::Loader.menu_blocked_reason(scene, true)
      if link.incoming?
        ask_incoming(link)
      elsif link.ready?
        run(link)
      elsif link.state == :over && link.result && !link.result.equal?(@told)
        @told = link.result
        link.release!
        P2P::Loader.tell(link.result[:text])
      end
      true
    end

    # Reto recibido: se pregunta y, si acepta, se espera a los equipos.
    def self.ask_incoming(link)
      name = link.peer_name
      yes = Kernel.pbConfirmMessage("#{name} te reta a un combate individual " +
        "(equipos curados, sin objetos de la mochila, sin EXP). \302\277Aceptas?")
      link.answer!(yes ? true : false)
      if yes
        wait_ready(link)
      else
        @told = link.result
        link.release!
      end
    end

    # Espera con una ventana a que lleguen los equipos (B cancela).
    def self.wait_ready(link)
      window = nil
      begin
        if defined?(Window_UnformattedTextPokemon) &&
           Window_UnformattedTextPokemon.respond_to?(:newWithSize)
          window = Window_UnformattedTextPokemon.newWithSize("", 0,
            Graphics.height - 96, Graphics.width, 96)
          window.z = 99999 if window.respond_to?(:z=)
        end
        loop do
          break unless link.state == :exchanging || link.state == :challenging
          text = "Preparando el combate con #{link.peer_name}... (B para cancelar)"
          window.text = text if window && window.text != text
          Graphics.update
          Input.update
          window.update if window
          if Input.trigger?(Input::B)
            link.cancel!("#{link.peer_name}: combate cancelado.")
            break
          end
        end
      ensure
        window.dispose if window
      end
      if link.ready?
        run(link)
      elsif link.result && !link.result.equal?(@told)
        @told = link.result
        link.release!
        P2P::Loader.tell(link.result[:text])
      end
    end

    # Abre el combate con la escena del juego, como pbTrainerBattle
    # (249 - Combate Inverso.rb:146-302), pero con equipos copiados.
    def self.run(link)
      setup = link.setup
      host_party = P2P::BattleTeam.decode(setup[:host_team], link.codec)
      guest_party = P2P::BattleTeam.decode(setup[:guest_team], link.codec)
      [host_party, guest_party].each do |party|
        party.each { |pkmn| pkmn.heal if pkmn.respond_to?(:heal) }
      end
      session = link.session
      mine = session.identity
      theirs = session.peer || {}
      host_info, guest_info = link.role == :host ? [mine, theirs] : [theirs, mine]
      host_trainer = trainer_for(host_info)
      guest_trainer = trainer_for(guest_info)
      remote_trainer = setup[:local_index] == 0 ? guest_trainer : host_trainer
      scene = pbNewBattleScene
      battle = ::P2PLinkBattle.new(scene, host_party, guest_party, host_trainer, guest_trainer)
      battle.p2p_setup(link, :seed => setup[:seed], :local_index => setup[:local_index],
                       :names => { 0 => host_trainer.name, 1 => guest_trainer.name })
      battle.internalbattle = false
      battle.doublebattle = false
      battle.shiftStyle = false
      battle.endspeech = ""
      battle.items = []
      begin
        battle.battlescene = ($PokemonSystem.battlescene == 0)
      rescue Exception
      end
      battle.environment = PBEnvironment::None if defined?(PBEnvironment)
      battle.weather = 0
      battle.weatherduration = 0
      bgm = nil
      begin
        bgm = pbGetTrainerBattleBGM(remote_trainer)
      rescue Exception
      end
      link.begin!
      log("empieza contra #{remote_trainer.name} (semilla #{setup[:seed]}, indice local #{setup[:local_index]})")
      decision = 0
      sandbox do
        P2P::BattleRng.current = battle.p2p_rng
        PBTypes.setInverse(false) if defined?(PBTypes) && PBTypes.respond_to?(:setInverse)
        pbBattleAnimation(bgm, remote_trainer.trainertype, remote_trainer.name) {
          pbSceneStandby {
            decision = battle.pbStartBattle(true)
          }
        }
      end
      log("terminado: decision #{decision}, #{link.result ? link.result[:text] : 'sin resultado'}" +
          " (PRNG #{battle.p2p_rng.count} tiradas)")
      @last_result = link.result
      @told = link.result
      decision
    rescue Exception => error
      log("ERROR arrancando o jugando el combate: #{error.class}: #{error.message} | " +
          (error.backtrace || []).first(6).join(" | "))
      begin
        link.report_error("#{error.class}: #{error.message}") if link.busy?
      rescue Exception
      end
      P2P::Loader.tell("No se pudo jugar el combate online (#{error.message}). " +
                       "Tu equipo no ha cambiado. Detalles en P2P/p2p.log.")
      0
    ensure
      P2P::BattleRng.current = nil
      link.release! if link
      Input.update if defined?(Input)
    end

    def self.trainer_for(info)
      info ||= {}
      name = info["name"].to_s
      name = "Entrenador" if name.empty?
      trainer = PokeBattle_Trainer.new(name, info["trainertype"].to_i)
      trainer.id = info["trainer_id"].to_i if trainer.respond_to?(:id=)
      trainer.party = [] if trainer.respond_to?(:party=)
      trainer
    end

    # Copia de $game_switches / $game_variables mientras dura el combate:
    # lo que el combate escriba (p. ej. 231 - Sistema de Puntos.rb:37-45
    # resta puntos al debilitarse) se descarta, y los interruptores que
    # cambian la logica se fuerzan igual en los dos juegos.
    def self.sandbox
      saved_switches = $game_switches
      saved_variables = $game_variables
      begin
        $game_switches = copy(saved_switches)
        $game_variables = copy(saved_variables)
        if $game_switches
          ids = FORCED_OFF_SWITCHES.dup
          ids << ::Boss if Object.const_defined?(:Boss) && ::Boss.is_a?(Integer)
          ids.each do |id|
            begin
              $game_switches[id] = false
            rescue Exception
            end
          end
        end
        yield
      ensure
        $game_switches = saved_switches
        $game_variables = saved_variables
      end
    end

    # Copia sin Marshal: Game_Switches y Game_Variables guardan todo en
    # @data (011 - Game_Switches.rb, 012 - Game_Variables.rb).
    def self.copy(object)
      return object if object.nil?
      result = object.clone
      data = object.instance_variable_get(:@data)
      result.instance_variable_set(:@data, data.clone) if data.is_a?(Array) || data.is_a?(Hash)
      result
    rescue Exception => error
      log("no se pudo copiar #{object.class}: #{error.message}")
      object
    end
  end
end
