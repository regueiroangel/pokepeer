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
    # Reloj de la eleccion en curso (P2P::TurnClock) o nil entre elecciones.
    # Solo presentacion y plazo de espera: no es estado de la simulacion.
    attr_reader :p2p_turn

    # opts: :seed, :local_index (0 anfitrion / 1 invitado), :names
    # ({0 => nombre, 1 => nombre}), :clock, :turn_limit, :turn_warn,
    # :turn_critical, :turn_sync, :end_wait,
    # :mirror (invitado: la escena se ve desde su lado, docs/combate.md Fase 4),
    # :hud (false: sin HUD; los tests con dos batallas en un mismo proceso)
    def p2p_setup(link, opts = {})
      @p2p_link = link
      @p2p_local = opts[:local_index].to_i
      @p2p_rng = P2P::BattleRng.new(opts[:seed])
      @p2p_seq = 0
      @p2p_clock = opts[:clock] || proc { Time.now.to_f }
      @p2p_names = opts[:names] || {}
      @p2p_turn_limit = (opts[:turn_limit] || P2P::BattleLink::TURN_LIMIT).to_f
      @p2p_turn_warn = (opts[:turn_warn] || P2P::BattleLink::TURN_WARN).to_f
      @p2p_turn_critical = (opts[:turn_critical] || P2P::BattleLink::TURN_CRITICAL).to_f
      @p2p_turn_sync = (opts[:turn_sync] || P2P::BattleLink::TURN_SYNC_MAX).to_f
      @p2p_end_wait = (opts[:end_wait] || P2P::BattleLink::END_WAIT).to_f
      @p2p_turn = nil
      @p2p_hud = nil
      @p2p_hud_tried = (opts[:hud] == false)
      @p2p_outcome = nil
      @p2p_mirror = opts[:mirror] ? true : false
      # Modo aleatorio: las megapiedras vienen con el equipo al azar, asi que
      # se puede megaevolucionar sin Mega Aro en la mochila.
      @p2p_free_mega = opts[:free_mega] ? true : false
      self
    end

    def p2p_local?(index)
      (index.to_i & 1) == @p2p_local
    end

    # --- Compatibilidad v16 / v21 -------------------------------------------
    # El motor de Z usa PokeBattle_Battle; el de Anil (Essentials v21) usa
    # Battle. Estos ayudantes esconden las diferencias de nombres y de
    # representacion de las elecciones (:None frente a 0).
    def p2p_v21?
      defined?(::Battle) && self.is_a?(::Battle) ? true : false
    end

    def p2p_clear_choice(i)
      if p2p_v21?
        pbClearChoice(i)
      else
        @choices[i][0] = 0
        @choices[i][1] = 0
        @choices[i][2] = nil
        @choices[i][3] = -1
      end
    end

    def p2p_choice_none?(i)
      p2p_v21? ? (@choices[i][0] == :None) : (@choices[i][0] == 0)
    end

    def p2p_fainted?(i)
      b = @battlers[i]
      return true unless b
      b.respond_to?(:fainted?) ? b.fainted? : b.isFainted?
    end

    def p2p_is_double_battler?(i)
      p2p_v21? ? false : pbIsDoubleBattler?(i)
    end

    def p2p_double_battle?
      p2p_v21? ? !singleBattle? : @doublebattle
    end

    def p2p_side(i)
      p2p_v21? ? (opposes?(i) ? 1 : 0) : (pbIsOpposing?(i) ? 1 : 0)
    end

    def p2p_owner(i)
      p2p_v21? ? pbGetOwnerIndexFromBattlerIndex(i) : pbGetOwnerIndex(i)
    end

    def p2p_turn_count
      p2p_v21? ? (@turnCount || 0).to_i : (@turncount || 0).to_i
    end

    def p2p_remote_name
      name = @p2p_names[1 - @p2p_local].to_s
      name.empty? ? "el otro jugador" : name
    end

    # --- Espejo de la escena (solo invitado) ---------------------------------

    # true si este juego ve la escena desde su lado (es el invitado). Lo
    # consulta SceneMirror para construir el Proxy de la escena y pbThis (en
    # P2P::BattlerPerspective) para los textos. La simulacion y el hash no
    # cambian: la orientacion canonica sigue siendo anfitrion 0 abajo.
    def p2p_mirror?
      @p2p_mirror ? true : false
    end

    # Lado en pantalla de un combatiente: 0 = lado propio (abajo), 1 = rival
    # (arriba). nil si este juego no espeja la escena (anfitrion o sin
    # combate link): entonces el texto usa el indice canonico, como el juego.
    def p2p_view_side(index)
      return nil unless @p2p_mirror
      (index.to_i & 1) == 1 ? 0 : 1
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

    # Los menus del jugador local tambien tiran dados (p. ej. la ventana de
    # datos del movimiento calcula la categoria con pbRandom), y solo en un
    # juego. Dentro del bloque usan un generador aparte: el compartido no se
    # mueve y los dos siguen iguales.
    def p2p_private_rng
      shared = @p2p_rng
      current = P2P::BattleRng.current
      @p2p_rng = P2P::BattleRng.new(shared.state ^ 0x5A5A5A5A)
      P2P::BattleRng.current = @p2p_rng if current
      begin
        yield
      ensure
        @p2p_rng = shared
        P2P::BattleRng.current = current if current
      end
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
      return true if @p2p_free_mega
      rings = defined?(PokeBattle_Battle::MEGARINGS) ? PokeBattle_Battle::MEGARINGS : []
      return false unless defined?($PokemonBag) && $PokemonBag
      rings.each do |ring|
        next if defined?(hasConst?) && !hasConst?(PBItems, ring)
        return true if $PokemonBag.pbQuantity(ring) > 0
      end
      false
    end

    # --- Fase de comandos ----------------------------------------------------

    def pbCommandPhase
      @scene.pbBeginCommandPhase
      @scene.pbResetCommandIndices if @scene.respond_to?(:pbResetCommandIndices)
      skip = p2p_effect(:SkipTurn)
      for i in 0...4
        @battlers[i].effects[skip] = false if skip
        if pbCanShowCommands?(i) || p2p_fainted?(i)
          p2p_clear_choice(i)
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
        picks = p2p_command_round(seq, needed)
        # Mismo orden y mismas llamadas en los dos juegos: el menu ya dejo
        # su eleccion en @choices, se borra y se registra igual que la remota.
        needed.each do |i|
          p2p_clear_choice(i)
          side = p2p_side(i)
          owner = p2p_owner(i)
          @megaEvolution[side][owner] = -1 if @megaEvolution[side][owner] == i
        end
        needed.each { |i| p2p_apply_choice(i, picks[i]) }
      end
    end

    # Elecciones de la fase de comandos, con CANCELAR mientras el otro no ha
    # elegido (docs/combate.md, «Cancelar la eleccion»). El anfitrion
    # arbitra: su eleccion no sale hasta tener la del invitado, y al salir
    # (con peer = revision del invitado) el turno queda comprometido.
    #   - Anfitrion: B mientras espera -> vuelve al menu (no viaja nada).
    #   - Invitado: B mientras espera -> pide cancelar; vuelve al menu cuando
    #     el anfitrion lo acepta. Si se cruza con el compromiso, gana el
    #     compromiso y vale la eleccion que ya habia mandado.
    # Si solo elige uno de los dos (el otro recarga, etc.) no hay cancelar.
    # El reloj de la eleccion (docs/combate.md, «Temporizador y equipo del
    # rival») empieza aqui, cuando el otro juego tambien ha llegado a este
    # turno, y sigue igual si se cancela y se vuelve al menu.
    def p2p_command_round(seq, needed)
      return {} if needed.empty?
      local = needed.select { |i| p2p_local?(i) }
      remote = needed.reject { |i| p2p_local?(i) }
      rev = 0
      p2p_turn_begin(p2p_turn_count)
      begin
        loop do
          rev += 1
          mine = {}
          local.each do |i|
            @p2p_turn.mode = :choosing if @p2p_turn
            choice = p2p_private_rng { p2p_local_command(i) }
            p2p_forfeit if choice[:kind] == :forfeit
            mine[i] = choice
          end
          if local.empty? || remote.empty?
            mine.each { |i, c| @p2p_link.send_choice(seq, i, c[:kind], c[:a], c[:b], c[:c]) }
            remote.each { |i| mine[i] = p2p_wait_choice(seq, i) }
            return mine
          end
          result = @p2p_local == 0 ? p2p_host_commit(seq, mine, remote, rev) :
                                     p2p_guest_commit(seq, mine, remote, rev)
          return result unless result == :cancelled
          p2p_clear_local(local)
        end
      ensure
        p2p_turn_end
      end
    end

    CANCEL_HINT = "(B: cambiar tu eleccion)" unless const_defined?(:CANCEL_HINT)

    def p2p_host_commit(seq, mine, remote, rev)
      p2p_wait_loop(proc { CANCEL_HINT }) do
        result = nil
        # Primero las peticiones de cancelar del invitado: sin compromiso
        # todavia, se aceptan (y su eleccion se descarta).
        remote.each do |i|
          req = @p2p_link.take_cancel_request(seq, i)
          @p2p_link.accept_cancel(seq, i, req) if req
        end
        if remote.all? { |i| @p2p_link.peek_choice(seq, i) }
          theirs = {}
          remote.each { |i| theirs[i] = @p2p_link.take_choice(seq, i) }
          peer = theirs.values.map { |c| c[:rev].to_i }.max
          mine.each do |i, c|
            @p2p_link.send_choice(seq, i, c[:kind], c[:a], c[:b], c[:c], rev, peer)
          end
          result = mine.merge(theirs)
        elsif p2p_cancel_pressed?
          p2p_log("cancela su eleccion #{seq} (rev #{rev}) antes de que #{p2p_remote_name} elija")
          result = :cancelled
        end
        result
      end
    end

    def p2p_guest_commit(seq, mine, remote, rev)
      mine.each { |i, c| @p2p_link.send_choice(seq, i, c[:kind], c[:a], c[:b], c[:c], rev, 0) }
      cancelling = false
      hint = proc { cancelling ? "(cancelando tu eleccion...)" : CANCEL_HINT }
      p2p_wait_loop(hint) do
        result = nil
        if remote.all? { |i| @p2p_link.peek_choice(seq, i) }
          theirs = {}
          remote.each { |i| theirs[i] = @p2p_link.take_choice(seq, i) }
          theirs.each_value do |c|
            if c[:peer].to_i != rev
              p2p_desync("#{p2p_remote_name} cerro el turno con tu eleccion #{c[:peer]} " +
                         "y la tuya es la #{rev}")
            end
          end
          p2p_log("cancelar llego tarde: #{p2p_remote_name} ya habia elegido") if cancelling
          result = mine.merge(theirs)
        elsif cancelling
          result = :cancelled if mine.keys.all? { |i| @p2p_link.cancel_accepted?(seq, i, rev) }
        elsif p2p_cancel_pressed?
          cancelling = true
          mine.each_key { |i| @p2p_link.send_cancel(seq, i, rev) }
        end
        result
      end
    end

    # Deja como antes del menu lo que registro (movimiento y mega).
    def p2p_clear_local(local)
      local.each do |i|
        p2p_clear_choice(i)
        side = p2p_side(i)
        owner = p2p_owner(i)
        @megaEvolution[side][owner] = -1 if @megaEvolution[side][owner] == i
      end
    end

    def p2p_cancel_pressed?
      @scene.respond_to?(:p2p_cancel_pressed?) && @scene.p2p_cancel_pressed? ? true : false
    end

    def p2p_needs_command?(i)
      return false if !p2p_double_battle? && p2p_is_double_battler?(i)
      return false unless p2p_choice_none?(i)
      return false if p2p_fainted?(i)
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
                side = p2p_side(i)
                owner = p2p_owner(i)
                @megaEvolution[side][owner] = -1 if @megaEvolution[side][owner] == i
                break
              end
              next unless pbRegisterMove(i, index)
              target = -1
              if p2p_double_battle? && defined?(PBTargets)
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
              side = p2p_side(i)
              owner = p2p_owner(i)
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
        pbRegisterTarget(i, choice[:b]) if p2p_double_battle? && choice[:b] >= 0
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
      already = battler.respond_to?(:mega?) ? (battler.mega? rescue false) : (battler.isMega? rescue false)
      side = p2p_side(i)
      owner = p2p_owner(i)
      has && !already && @megaEvolution[side][owner] == -1
    end

    # --- Cambios -------------------------------------------------------------

    # Cambio a mitad de turno (Ida y Vuelta, Boton Escape, Mudar...): el lado
    # local elige en su pantalla, el otro llega por la red.
    def pbSwitchInBetween(index, lax, cancancel)
      p2p_guard do
        seq = p2p_next_seq
        p2p_turn_begin
        begin
          if p2p_local?(index)
            pick = p2p_private_rng { p2p_ui_switch(index, lax, cancancel) }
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
        ensure
          p2p_turn_end
        end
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
          next if !p2p_double_battle? && p2p_is_double_battler?(index)
          next if @battlers[index] && !p2p_fainted?(index)
          next if !pbCanChooseNonActive?(index)
          needed << index
        end
        return if needed.empty?
        picks = p2p_ask_replacements(seq, needed)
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

    # Elige sustituto para cada indice debilitado: el lado local en su pantalla
    # y el otro por la red. Devuelve {indice => posicion en el equipo}.
    def p2p_ask_replacements(seq, needed)
      picks = {}
      p2p_turn_begin
      begin
        needed.each do |index|
          next unless p2p_local?(index)
          picks[index] = p2p_private_rng { p2p_ui_switch(index, true, false) }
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
      ensure
        p2p_turn_end
      end
      picks
    end

    def p2p_ui_switch(index, lax, cancancel)
      @scene.pbSwitch(index, lax, cancancel)
    end

    # --- Fin -----------------------------------------------------------------

    # Sin dinero, sin Pokerus, sin tocar $Trainer.party (los equipos del
    # combate son copias) y comprobando el resultado con el otro.
    def pbEndOfBattle(canlose = false)
      begin
        # Las Poke Balls del rival con el resultado final (el ultimo
        # debilitado no abre ninguna eleccion despues).
        @p2p_hud.refresh_rival if @p2p_hud
        total, = P2P::BattleDigest.compute(self, @p2p_rng)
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
      turn = p2p_turn_count
      @p2p_link.send_hash(turn, total, summary, list)
      p2p_log("turno #{turn}: hash #{total} (PRNG #{@p2p_rng.count} tiradas)")
    end

    # Espera la eleccion del otro para (seq, indice). Mientras: rendicion,
    # desync o caida del otro paran el combate; reconectando no cuenta para
    # el tiempo limite; acabado el reloj se pregunta si seguir esperando.
    def p2p_wait_choice(seq, index)
      p2p_wait_loop { @p2p_link.take_choice(seq, index) }
    end

    # Bucle de espera: el bloque devuelve el resultado o nil para seguir.
    # hint: proc con un texto extra para la ventana (o nil).
    # El plazo es el reloj de la eleccion en curso (el mismo que ensena el
    # HUD): cuenta desde que empezo la eleccion, no desde que se empieza a
    # esperar. Fuera de una eleccion (no deberia pasar) hay uno propio.
    def p2p_wait_loop(hint = nil)
      clock = @p2p_turn
      clock ||= P2P::TurnClock.new(@p2p_turn_limit, @p2p_turn_warn,
                                   @p2p_turn_critical, @p2p_clock.call.to_f)
      clock.mode = :waiting
      begin
        loop do
          @p2p_link.poll_inbox
          result = yield
          return result unless result.nil?
          p2p_check_stop
          paused = (@p2p_link.connection == :paused)
          clock.tick(@p2p_clock.call.to_f, paused)
          if clock.expired?
            p2p_wait_done
            answer = @scene.pbShowCommands("#{p2p_remote_name} no responde desde hace " +
              "#{clock.elapsed.to_i} s. Que quieres hacer?",
              ["Seguir esperando", "Terminar el combate"], 0)
            if answer == 1
              @p2p_link.abandon!
              p2p_stop("Combate terminado: #{p2p_remote_name} no respondia. " +
                       "No cuenta y tu equipo esta como antes.")
            end
            p2p_log("sigue esperando a #{p2p_remote_name} (otros #{@p2p_turn_limit.to_i} s)")
            clock.restart(@p2p_clock.call.to_f)
            next
          end
          if paused
            text = "Reconectando con #{p2p_remote_name}... (el combate esta en pausa)"
          elsif clock.phase == :warn || clock.phase == :critical
            text = "Esperando a #{p2p_remote_name}... (#{clock.seconds_left} s)"
          else
            text = "Esperando a #{p2p_remote_name}..."
          end
          extra = (hint && !paused) ? hint.call : nil
          text = "#{text} #{extra}" if extra
          p2p_wait_frame(text)
        end
      ensure
        p2p_wait_done
      end
    end

    # --- Temporizador y HUD (solo presentacion) ------------------------------

    # Empieza el reloj de un punto de decision. sync_turn (fase de comandos):
    # el reloj no corre hasta que llega el BATTLE_HASH del otro para ese
    # turno (que ya se mandaba), como mucho @p2p_turn_sync segundos.
    def p2p_turn_begin(sync_turn = nil)
      now = @p2p_clock.call.to_f
      opts = {}
      unless sync_turn.nil?
        link = @p2p_link
        opts[:ready] = proc {
          link.respond_to?(:remote_turn_ready_at) ? link.remote_turn_ready_at(sync_turn) : now
        }
        opts[:hold_max] = @p2p_turn_sync
      end
      @p2p_turn = P2P::TurnClock.new(@p2p_turn_limit, @p2p_turn_warn,
                                     @p2p_turn_critical, now, opts)
      p2p_turn_tick
      hud = p2p_hud
      hud.refresh_rival if hud
      @p2p_turn
    end

    def p2p_turn_end
      @p2p_turn = nil
    end

    # Avanza el reloj de la eleccion en curso y lo devuelve (o nil). Lo
    # llaman las esperas y el HUD en cada frame, tambien dentro de los menus.
    def p2p_turn_tick
      clock = @p2p_turn
      return nil unless clock
      paused = @p2p_link ? (@p2p_link.connection == :paused) : false
      clock.tick(@p2p_clock.call.to_f, paused)
    end

    # Equipo del rival (el otro jugador) en la batalla canonica: el HUD solo
    # lo lee para sus Poke Balls.
    def p2p_rival_party
      pbParty(1 - @p2p_local) || []
    end

    # HUD del combate (battle_hud.rb): Poke Balls del rival y temporizador.
    # Se monta en la primera eleccion, con la escena ya en pantalla. Sin
    # clases graficas o si falla, nil: el combate sigue igual sin HUD.
    def p2p_hud
      return @p2p_hud if @p2p_hud_tried
      @p2p_hud_tried = true
      @p2p_hud = defined?(P2P::BattleHud) ? P2P::BattleHud.open(self, @scene) : nil
    end

    # Libera el HUD al terminar la batalla (fin, rendicion, abortada o
    # error), despues de que la escena se haya cerrado.
    def pbStartBattle(canlose = false)
      super()
    ensure
      P2P::BattleHud.close(self) if defined?(P2P::BattleHud)
      @p2p_hud = nil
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

  # Textos del combatiente en perspectiva (081 - PokeBattle_Battler.rb:584).
  # pbThis solo compone mensajes de pantalla (nunca decide nada), asi que en
  # un combate espejado se le pide el texto del lado en pantalla: al
  # combatiente del invitado se le intercambia temporalmente el indice por el
  # del lado contrario y el pbThis del juego dice lo que toca ("rival",
  # "aliado" o el nombre pelado). Sin espejo (o fuera de un combate link) el
  # metodo es el original: mismo resultado que siempre.
  #
  # Se instala con alias sobre la clase del combatiente: un include se
  # quedaria DETRAS del metodo de la clase y no lo sobreescribiria.
  module BattlerPerspective
    # pbTeam y pbOpposingTeam ("tu equipo" / "el equipo rival") son de v21.
    TEXTS = [:pbThis, :pbTeam, :pbOpposingTeam]

    def self.install(klass)
      return false unless klass.method_defined?(:pbThis)
      TEXTS.each { |name| patch(klass, name) if klass.method_defined?(name) }
      true
    end

    def self.patch(klass, name)
      canonical = "p2p_#{name}_canonical"
      return if klass.method_defined?(canonical)
      klass.send(:alias_method, canonical, name)
      klass.class_eval <<-CODE, __FILE__, __LINE__ + 1
        def #{name}(lowercase = false)
          battle = @battle
          view = battle && battle.respond_to?(:p2p_view_side) ?
            battle.p2p_view_side(@index) : nil
          return #{canonical}(lowercase) if view.nil?
          saved = @index
          begin
            @index = saved ^ 1
            return #{canonical}(lowercase)
          ensure
            @index = saved
          end
        end
      CODE
    end
  end

  # Espejo de la escena para el invitado (Fase 4, docs/combate.md).
  #
  # La simulacion es canonica en los dos juegos (anfitrion abajo, indice 0) y
  # el hash no cambia; solo lo que la escena del invitado ve y le piden se
  # invierte. Dos piezas:
  #   * Proxy: sustituye a la escena del lado del motor. Traduce los indices
  #     de combatiente que el motor manda (0<->1, 2<->3), envuelve los
  #     combatientes que viajan como objetos y entrega a la escena una View
  #     del combate en lugar del combate real.
  #   * View: el combate visto desde abajo para el invitado (combatientes,
  #     equipos, ordenes, entrenadores y las llamadas al combate con indice).
  #
  # La paridad se conserva (0<->1 y 2<->3), de modo que todo lo que depende
  # solo de la paridad (pbIsOpposing?, pbIsDoubleBattler?) se delega tal cual
  # y responde lo mismo que en la pantalla del anfitrion.
  module SceneMirror
    # Cambia de lado. Involution: map(map(i)) == i.
    def self.map_index(index)
      case index.to_i
      when 0 then 1
      when 1 then 0
      when 2 then 3
      when 3 then 2
      else index.to_i
      end
    end

    # Combatiente de pantalla: delega en el real, con el indice del lado en
    # pantalla. La escena lo usa para elegir sprite ("pokemon#{index}"),
    # cajas de datos y orientacion, y para leer sus datos (que son del real).
    class Battler
      attr_reader :battler

      def initialize(battler, index)
        @battler = battler
        @index = index
      end

      def index
        @index
      end

      def respond_to?(method, include_private = false)
        super || @battler.respond_to?(method, include_private)
      end

      def method_missing(method, *args, &block)
        @battler.send(method, *args, &block)
      end
    end

    # El combate desde la pantalla del invitado.
    class View
      def initialize(battle)
        @battle = battle
      end

      attr_reader :battle

      # Los 4 combatientes en orden de pantalla: abajo el del invitado.
      def battlers
        real = @battle.battlers
        (0...4).map do |screen|
          seen = SceneMirror.map_index(screen)
          battler = real[seen]
          battler ? Battler.new(battler, screen) : nil
        end
      end

      # Entrenadores y equipos: abajo el propio, arriba el del anfitrion.
      def player
        @battle.opponent
      end

      def opponent
        @battle.player
      end

      def pbPlayer
        trainer = player
        trainer.is_a?(Array) ? trainer[0] : trainer
      end

      def party1
        @battle.party2
      end

      def party2
        @battle.party1
      end

      def party1order
        @battle.party2order
      end

      def party2order
        @battle.party1order
      end

      def fullparty1
        @battle.fullparty2
      end

      def fullparty2
        @battle.fullparty1
      end

      # --- Llamadas al combate con indice de combatiente ---------------------
      # El indice que la escena usa es de pantalla; el del combate es el
      # espejo. Las de paridad (pbIsOpposing?, pbIsDoubleBattler?,
      # pbOwnedByPlayer?) no se tocan: mismo resultado.

      def pbCanMegaEvolve?(index)
        @battle.pbCanMegaEvolve?(SceneMirror.map_index(index))
      end

      def pbRegisterMegaEvolution(index)
        @battle.pbRegisterMegaEvolution(SceneMirror.map_index(index))
      end

      def pbCanSwitch?(index, pkmn, msgs)
        @battle.pbCanSwitch?(SceneMirror.map_index(index), pkmn, msgs)
      end

      def pbCanSwitchLax?(index, pkmn, msgs)
        @battle.pbCanSwitchLax?(SceneMirror.map_index(index), pkmn, msgs)
      end

      def pbParty(index)
        @battle.pbParty(SceneMirror.map_index(index))
      end

      def pbSecondPartyBegin(index)
        @battle.pbSecondPartyBegin(SceneMirror.map_index(index))
      end

      # v21: datos de la pantalla de comandos que llevan indice.
      def pbCanShift?(index)
        @battle.pbCanShift?(SceneMirror.map_index(index))
      end

      def pbRegisteredMegaEvolution?(index)
        @battle.pbRegisteredMegaEvolution?(SceneMirror.map_index(index))
      end

      def pbPartyOrder(index)
        @battle.pbPartyOrder(SceneMirror.map_index(index))
      end

      def pbPlayerDisplayParty(index)
        @battle.pbPlayerDisplayParty(SceneMirror.map_index(index))
      end

      def pbTeamIndexRangeFromBattlerIndex(index)
        @battle.pbTeamIndexRangeFromBattlerIndex(SceneMirror.map_index(index))
      end

      def pbTeamLengthFromBattlerIndex(index)
        @battle.pbTeamLengthFromBattlerIndex(SceneMirror.map_index(index))
      end

      def pbCanSwitchIn?(index, party, scene = nil)
        @battle.pbCanSwitchIn?(SceneMirror.map_index(index), party, scene)
      end

      def allOtherSideBattlers(index = 0)
        @battle.allOtherSideBattlers(SceneMirror.map_index(index))
      end

      def allSameSideBattlers(index = 0)
        @battle.allSameSideBattlers(SceneMirror.map_index(index))
      end

      def pbGetOpposingIndicesInOrder(index)
        @battle.pbGetOpposingIndicesInOrder(SceneMirror.map_index(index))
      end

      def respond_to?(method, include_private = false)
        super || @battle.respond_to?(method, include_private)
      end

      def method_missing(method, *args, &block)
        if @battle.respond_to?(method)
          return @battle.send(method, *args, &block)
        end
        super
      end
    end

    # La escena vista desde el motor. Todo pasa por aqui (el motor usa
    # @scene en metodos heredados y en el mixin), con las traducciones de la
    # tabla. Sin espejo (anfitrion) no traduce nada.
    class Proxy
      # Metodos cuyo argumento en estas posiciones es un indice de
      # combatiente (085/088: pbCommandMenu(i), pbSendOut(index, pkmn)...).
      # 088:2150/2195: pbTrainerSendOut dibuja el sprite de FRENTE (el del
      # rival, arriba) y pbSendOut el de ESPALDAS (el propio, abajo). El motor
      # elige uno por la paridad canonica; al espejar, el lado propio del
      # invitado es el indice 1, asi que hay que cambiar tambien el METODO,
      # no solo el indice, o sale al reves.
      SEND_METHOD = {
        :pbTrainerSendOut => :pbSendOut,
        :pbSendOut => :pbTrainerSendOut
      } unless const_defined?(:SEND_METHOD)

      INDEX_ARGS = {
        :pbCommandMenu => [0],
        :pbFightMenu => [0],
        :pbItemMenu => [0],
        :pbSwitch => [0],
        :pbSendOut => [0],
        :pbTrainerSendOut => [0],
        :pbRecall => [0],
        :pbResetMoveIndex => [0],
        :pbThrow => [3],
        # v21: la escena pide estos datos con el indice de pantalla.
        :pbPartyScreen => [0],
        :pbCanShift? => [0],
        :pbRegisteredMegaEvolution? => [0],
        :pbPartyOrder => [0],
        :pbPlayerDisplayParty => [0],
        :pbTeamIndexRangeFromBattlerIndex => [0],
        :pbTeamLengthFromBattlerIndex => [0],
        :pbCanSwitchIn? => [0],
        :pbGetOpposingIndicesInOrder => [0],
        :allOtherSideBattlers => [0],
        :allSameSideBattlers => [0]
      } unless const_defined?(:INDEX_ARGS)

      # Metodos que reciben el combatiente como objeto y lo ubican por su
      # indice (088: pbDamageAnimation(pkmn), pbChangePokemon(attacker)...).
      BATTLER_ARGS = {
        :pbDamageAnimation => [0],
        :pbChangePokemon => [0],
        :pbChangeSpecies => [0],
        # 081:867/882 y 083:1610/084:2427-2428 pasan el combatiente REAL a
        # pbHPChanged. Sin traducirlo, el invitado anima la barra del rival en
        # su propia caja (y el numero de dano sale sobre el sprite equivocado).
        :pbHPChanged => [0],
        # 081:895: same con la animacion de debilitarse (088:2893).
        :pbFainted => [0],
        :pbAnimation => [1, 2],
        :pbCommonAnimation => [1, 2],
        :pbEXPBar => [1],
        :pbLevelUp => [1]
      } unless const_defined?(:BATTLER_ARGS)

      def initialize(scene, mirror)
        @scene = scene
        @mirror = mirror ? true : false
      end

      attr_reader :scene

      def mirror?
        @mirror
      end

      def map_index(index)
        @mirror ? SceneMirror.map_index(index) : index
      end

      # La escena recibe el combate: la View si se espeja, el real si no.
      def pbStartBattle(battle)
        @scene.pbStartBattle(@mirror ? View.new(battle) : battle)
      end

      # Elige objetivo: la escena devuelve un indice de pantalla.
      def pbChooseTarget(index, targettype)
        target = @scene.pbChooseTarget(map_index(index), targettype)
        @mirror ? SceneMirror.map_index(target) : target
      end

      # v21 manda un array [[indice, pokemon], ...]; hay que espejar cada
      # indice antes de que la escena monte los sprites y las cajas.
      def pbSendOutBattlers(send_outs, start_battle = false)
        list = send_outs
        if @mirror
          list = send_outs.map { |b| [SceneMirror.map_index(b[0]), b[1]] }
        end
        @scene.pbSendOutBattlers(list, start_battle)
      end

      def respond_to?(method, include_private = false)
        super || @scene.respond_to?(method, include_private)
      end

      def method_missing(method, *args, &block)
        indexes = INDEX_ARGS[method]
        battlers = BATTLER_ARGS[method]
        if @mirror
          args = args.dup
          (indexes || []).each do |position|
            args[position] = SceneMirror.map_index(args[position]) if args[position]
          end
          (battlers || []).each do |position|
            value = args[position]
            if value.is_a?(Integer)
              args[position] = SceneMirror.map_index(value)
            elsif value && value.respond_to?(:index) && !value.is_a?(Battler)
              args[position] = Battler.new(value, SceneMirror.map_index(value.index))
            end
          end
          # Red de seguridad: cualquier llamada nueva que pase un combatiente
          # como objeto (no incluida en la tabla) tambien se espeja. Un
          # Pokemon NO responde a :index, asi que no se toca.
          args.each_with_index do |value, position|
            next if value.nil? || value.is_a?(Battler)
            next unless value.respond_to?(:index) && value.respond_to?(:pokemon)
            screen = SceneMirror.map_index(value.index)
            args[position] = Battler.new(value, screen) unless screen == value.index
          end
          # Y el lado propio debe salir de espaldas aunque canonicalmente
          # sea el indice 1: se intercambia el metodo de envio.
          method = SEND_METHOD[method] || method
        end
        @scene.send(method, *args, &block)
      end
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
    #   409: reto aleatorio de Z (248 - RandomMain.rb:6). Encendido, las
    #        habilidades (getAbilityList :1154), los tipos (type1/type2 :1052)
    #        y los movimientos salen de las tablas al azar de $PokemonGlobal
    #        de CADA partida: con el mismo blob, cada juego veria otra
    #        habilidad u otro tipo y se desincronizaria.
    FORCED_OFF_SWITCHES = [279, 453, 215, 557, 409] unless const_defined?(:FORCED_OFF_SWITCHES)

    class << self
      attr_reader :last_result
    end

    def self.log(message)
      P2P::Loader.boot_log("Combate: " + message.to_s) if defined?(P2P::Loader)
    rescue Exception
    end

    # Entorno de ESTE mapa para el Battleback, igual que hace
    # pbPrepareBattle (099 - PField_Field.rb:786) antes de un combate NPC.
    # Solo vale para el fondo de la escena: la simulacion usa None en los
    # dos juegos (Camuflaje y Poder Oculto dependen del entorno, 084:2646).
    def self.local_environment
      return nil unless defined?(pbGetEnvironment)
      begin
        return pbGetEnvironment
      rescue Exception
        return nil
      end
    end

    # Muchos mapas de este juego no tienen "BattleBack" en los metadatos y sus
    # nombres de entorno (Field, IndoorA, Cave…) no son archivos de
    # Graphics/Battlebacks: ahi pbBackdrop crea el plane sin bitmap y no se ve
    # ningun fondo. Estos son nombres que SI estan en el juego, por entorno
    # (PBEnvironment de 074 - PBEnvironment.rb). `backdrop_for` es logica pura:
    # `existe` es un proc que decide si un nombre tiene fondo dibujable.
    BACKDROP_FALLBACKS = {
      1  => ["Pradera", "Pradera3", "Bosque", "Flores1"],   # Grass
      2  => ["Pradera", "Pradera3", "Bosque", "Pantano"],   # TallGrass
      3  => ["Agua", "Sub", "Playa2"],                      # MovingWater
      4  => ["Agua", "Sub", "Playa"],                       # StillWater
      5  => ["Sub", "Agua", "Madriguera"],                  # Underwater
      6  => ["Cueva", "CuevaAzul", "CuevaRoja", "CuevaAmarilla"], # Cave
      7  => ["Monte", "MonteRojo", "Madriguera"],           # Rock
      8  => ["Desierto", "Playa", "Pradera"],               # Sand
      9  => ["Bosque", "BosqueLila", "Pradera"],            # Forest
      10 => ["Snow", "Helado", "Pradera"],                  # Snow
      11 => ["MonteRojo", "Monte", "Vanitas"],              # Volcano
      12 => ["Mansion", "Mente", "InteriorOscuro"],         # Graveyard
      13 => ["Cielo", "Atardecer", "Pradera"],              # Sky
      14 => ["Prisma1", "Mente", "Interior"]                # Space
    } unless const_defined?(:BACKDROP_FALLBACKS)
    BACKDROP_ANY = ["Pradera", "Interior", "Pueblo", "Bosque", "Cueva", "Monte"] +
                   ["Agua", "Nocturno", "Atardecer"] unless const_defined?(:BACKDROP_ANY)

    # Devuelve el nombre que se puede dibujar: el que viene de la escena si
    # existe, o el primero de la lista de ese entorno que existe. No toca la
    # simulacion: solo cambia el fondo de esta pantalla.
    def self.backdrop_for(name, environment, existe)
      return name if name && name.to_s != "" && existe.call(name.to_s)
      # "IndoorA" y None son interiores: antes que un prado, un interior.
      entorno = (environment || 0).to_i
      if entorno == 0 || name.to_s =~ /Indoor/
        candidatos = ["Interior", "InteriorMarron", "InteriorOscuro"] +
                     (BACKDROP_FALLBACKS[0] || []) + BACKDROP_ANY
      else
        candidatos = BACKDROP_FALLBACKS[entorno] || BACKDROP_ANY
      end
      candidatos.each do |candidato|
        return candidato if existe.call(candidato)
      end
      nil
    end

    # Essentials v21 (Anil): el juego elige el fondo en prepare_battle
    # (039/002_Overworld_BattleStarting.rb), y el combate link no pasa por ahi:
    # Battle#backdrop se quedaba en "" y la escena salia en negro. Mismo orden
    # que el juego; si el archivo no existe, el siguiente. `existe` es un proc
    # que decide si un nombre tiene fondo dibujable.
    V21_BACKDROP_ANY = ["indoor1", "Interior", "Pradera",
                        "Ciudad"] unless const_defined?(:V21_BACKDROP_ANY)

    def self.v21_backdrop_for(names, existe)
      (names + V21_BACKDROP_ANY).each do |name|
        next if name.nil? || name.to_s == ""
        return name.to_s if existe.call(name.to_s)
      end
      nil
    end

    # Nombres que usaria este mapa, del mas concreto al mas general.
    def self.v21_backdrop_names
      names = []
      metadata = nil
      begin
        metadata = $game_map.metadata if $game_map && $game_map.respond_to?(:metadata)
      rescue Exception
      end
      if $PokemonGlobal
        names << $PokemonGlobal.nextBattleBack if $PokemonGlobal.respond_to?(:nextBattleBack)
        if $PokemonGlobal.respond_to?(:surfing) && $PokemonGlobal.surfing
          cave = metadata && metadata.respond_to?(:battle_environment) &&
                 metadata.battle_environment == :Cave
          names << "water_cueva" if cave
          names << "water"
        end
      end
      if metadata && metadata.respond_to?(:battle_background)
        names << metadata.battle_background
      end
      names
    end

    # Pone el fondo de ESTE mapa. Solo es dibujo: cada jugador ve el suyo y la
    # simulacion no lo lee. Devuelve el nombre elegido o nil.
    def self.apply_v21_backdrop(battle)
      existe = proc do |name|
        !!pbResolveBitmap("Graphics/Battlebacks/" + name + "_bg")
      end
      name = v21_backdrop_for(v21_backdrop_names, existe)
      battle.instance_variable_set(:@backdrop, name) if name
      name
    rescue Exception => error
      log("sin fondo de combate: #{error.class}: #{error.message}")
      nil
    end

    def self.installed?
      !!@installed
    end

    # Idempotente. Si el loader instala antes de que exista
    # PokeBattle_Battle (085), se reintenta desde map_update.
    def self.install
      return true if @installed
      # Essentials v21: Battle / Battle::Battler / Battle::Move / Battle::Scene.
      # Se crean los alias que usa el resto del motor para no duplicar codigo.
      if !defined?(::PokeBattle_Battle) && defined?(::Battle)
        Object.const_set(:PokeBattle_Battle, ::Battle)
        Object.const_set(:PokeBattle_Battler, ::Battle::Battler) if defined?(::Battle::Battler)
        Object.const_set(:PokeBattle_Move, ::Battle::Move) if defined?(::Battle::Move)
        Object.const_set(:PokeBattle_Scene, ::Battle::Scene) if defined?(::Battle::Scene)
      end
      # Essentials v19: la API de combate ya es la de v21 (simbolos en
      # @choices, pbPartyScreen, pbEORSwitch, Battle::Scene con MESSAGE_BOX)
      # pero las clases se llaman PokeBattle_Battle/Battler/Move/Scene.
      # Se crean los alias inversos para reutilizar el adaptador v21.
      v19 = defined?(::PokeBattle_Battle) && !defined?(::Battle) &&
            defined?(::PokeBattle_Battler) && defined?(::GameData)
      if v19
        Object.const_set(:Battle, ::PokeBattle_Battle)
        ::Battle.const_set(:Battler, ::PokeBattle_Battler) unless ::Battle.const_defined?(:Battler)
        ::Battle.const_set(:Move, ::PokeBattle_Move) if defined?(::PokeBattle_Move) && !::Battle.const_defined?(:Move)
        ::Battle.const_set(:Scene, ::PokeBattle_Scene) if defined?(::PokeBattle_Scene) && !::Battle.const_defined?(:Scene)
      end
      return false unless defined?(PokeBattle_Battle)
      unless defined?(::P2PLinkBattle)
        Object.const_set(:P2PLinkBattle, Class.new(PokeBattle_Battle))
        ::P2PLinkBattle.send(:include, P2P::LinkBattle)
        if defined?(P2P::AnilBattle) && defined?(::Battle) &&
           PokeBattle_Battle.equal?(::Battle)
          ::P2PLinkBattle.send(:include, P2P::AnilBattle)
        end
      end
      [:PokeBattle_Battle, :PokeBattle_Battler, :PokeBattle_Move].each do |name|
        next unless Object.const_defined?(name)
        klass = Object.const_get(name)
        klass.send(:include, P2P::BattleRandHook) unless klass.include?(P2P::BattleRandHook)
      end
      v21 = defined?(::Battle) && defined?(::Battle::Battler) &&
            PokeBattle_Battle.equal?(::Battle)
      if Object.const_defined?(:PokeBattle_Battler)
        # Textos en perspectiva (pbThis) para el invitado espejado.
        P2P::BattlerPerspective.install(Object.const_get(:PokeBattle_Battler))
      end
      # Atlas (Essentials) usa SE_EXTRA_PATH en su transicion VS
      # (183_Vs Trabsitions.rb) sin definirlo en ningun script. Con el
      # prefijo vacio suenan los SE que si existen en Audio/SE.
      if !Object.const_defined?(:SE_EXTRA_PATH) && defined?(P2P::Game) &&
         P2P::Game.respond_to?(:family) &&
         P2P::Game.family(P2P::Game.name) == "pokemon atlas"
        Object.const_set(:SE_EXTRA_PATH, "")
      end
      if v21 && defined?(P2P::AnilBattle)
        P2P::AnilBattle.patch_scene
        P2P::AnilBattle.patch_moves
      else
        patch_scene
      end
      @installed = true
      log("instalado (P2PLinkBattle, rand del combate, " +
          (v21 ? "adaptador v21" : "pbThis en perspectiva") + " y espera en la escena)")
      true
    rescue Exception => error
      log("FALLO al instalar: #{error.class}: #{error.message}")
      false
    end

    # Texto de espera en la ventana de mensajes de la escena de batalla
    # (088 - PokeBattle_Scene.rb:1357-1450: pbShowWindow, messagewindow).
    # Ademas: p2p_environment (Battleback local, 088:1621 pbBackdrop lee
    # @battle.environment) y el envoltorio de pbBackdrop que lo usa sin
    # cambiar el environment de la simulacion (el combate sigue en None en
    # los dos juegos para que no haya desincronizacion por Camuflaje).
    def self.patch_scene
      return unless defined?(PokeBattle_Scene)
      klass = PokeBattle_Scene
      unless klass.method_defined?(:p2p_environment)
        klass.class_eval do
          attr_accessor :p2p_environment
        end
      end
      unless klass.method_defined?(:p2p_resolve_backdrop)
        klass.class_eval do
          # pbResolveBitmap resuelve .png/.gif dentro de los archivos del
          # juego (051 - SpriteWindow.rb:1397).
          def p2p_resolve_backdrop(name)
            return false if name.nil? || name.to_s == ""
            begin
              return true if pbResolveBitmap("Graphics/Battlebacks/battlebg" + name.to_s)
            rescue Exception
            end
            return false
          end

          # El nombre que pbBackdrop (088:1620) va a usar con el entorno que
          # acabamos de poner. Solo sirve para saber si el archivo existe.
          def p2p_current_backdrop_name
            environ = (@battle && @battle.respond_to?(:environment)) ? @battle.environment : nil
            name = "Field"
            begin
              if environ == PBEnvironment::Cave
                name = "Cave"
              elsif environ == PBEnvironment::MovingWater || environ == PBEnvironment::StillWater
                name = "Water"
              elsif environ == PBEnvironment::Underwater
                name = "Underwater"
              elsif environ == PBEnvironment::Rock
                name = "Mountain"
              elsif !$game_map || !pbGetMetadata($game_map.map_id, MetadataOutdoor)
                name = "IndoorA"
              end
              if $game_map && defined?(MetadataBattleBack)
                back = pbGetMetadata($game_map.map_id, MetadataBattleBack)
                name = back if back && back != ""
              end
            rescue Exception
            end
            name = $PokemonGlobal.nextBattleBack if $PokemonGlobal &&
               $PokemonGlobal.nextBattleBack && $PokemonGlobal.nextBattleBack != ""
            name
          end
        end
      end
      unless klass.method_defined?(:p2p_pbBackdrop_original)
        if klass.method_defined?(:pbBackdrop)
          klass.class_eval do
            alias_method :p2p_pbBackdrop_original, :pbBackdrop
            def pbBackdrop
              local = @p2p_environment
              saved = nil
              saved_next = nil
              changed_next = false
              begin
                if local && @battle && @battle.respond_to?(:environment)
                  saved = @battle.environment
                  @battle.environment = local
                end
                # Si el mapa no tiene BattleBack y el entorno da un nombre
                # generico (Field/IndoorA/Cave...), el juego crea el plane
                # sin bitmap. Se cambia SOLO el fondo por un nombre que si
                # exista en Graphics/Battlebacks, y se devuelve al salir.
                if defined?($PokemonGlobal) && $PokemonGlobal &&
                   $PokemonGlobal.respond_to?(:nextBattleBack)
                  begin
                    actual = p2p_current_backdrop_name
                    if !p2p_resolve_backdrop(actual)
                      elegido = P2P::BattleGame.backdrop_for(actual, local,
                         proc { |n| p2p_resolve_backdrop(n) })
                      if elegido
                        saved_next = $PokemonGlobal.nextBattleBack
                        $PokemonGlobal.nextBattleBack = elegido
                        changed_next = true
                      end
                    end
                  rescue Exception
                  end
                end
                return p2p_pbBackdrop_original
              ensure
                if saved && @battle && @battle.respond_to?(:environment=)
                  @battle.environment = saved
                end
                if changed_next && $PokemonGlobal &&
                   $PokemonGlobal.respond_to?(:nextBattleBack=)
                  $PokemonGlobal.nextBattleBack = saved_next
                end
              end
            end
          end
        end
      end
      return if klass.method_defined?(:p2p_wait_frame)
      klass.class_eval do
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

        # B mientras se espera al otro: cancelar la eleccion (Input ya se
        # actualizo en p2p_wait_frame).
        def p2p_cancel_pressed?
          Input.trigger?(Input::B)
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
      elsif link.generating?
        generate_random_teams(link)
        wait_ready(link)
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
    # Reto aleatorio: al aceptar se genera aqui el equipo al azar, con una
    # ventana de progreso, y se acepta con el.
    def self.ask_incoming(link)
      info = link.incoming_info || {}
      question = incoming_text(link.peer_name, info)
      answer = if defined?(P2P::Game) && P2P::Game.respond_to?(:call)
                 P2P::Game.call(:pbConfirmMessage, question)
               else
                 Kernel.pbConfirmMessage(question)
               end
      yes = answer ? true : false
      unless link.answer!(yes)
        # El reto caduco o lo retiraron mientras se preguntaba.
        if link.result && !link.result.equal?(@told)
          @told = link.result
          link.release!
          P2P::Loader.tell(link.result[:text])
        end
        return
      end
      if yes
        generate_random_teams(link) if link.generating?
        wait_ready(link)
      else
        @told = link.result
        link.release!
      end
    end

    # Texto del aviso de reto: dice la eleccion de niveles que viajo en el
    # reto (BATTLE_CHALLENGE rules), si el retador eligio una, o el modo
    # aleatorio.
    def self.incoming_text(name, info = nil)
      if info && info[:random]
        return "#{name} te reta a un combate aleatorio: cada uno lleva " +
               "#{P2P::RandomTeam::SIZE} Pok\303\251mon al azar, todos a nivel " +
               "#{P2P::BattleLink::RANDOM_LEVEL} y en su \303\272ltima evoluci\303\263n. " +
               (P2P::Anil.active? ? "Cada juego saca el de su jugador" :
                                    "Los equipos los deciden los dos juegos a la vez") +
               " (sin objetos de la " +
               "mochila, sin EXP; tu equipo no se toca). \302\277Aceptas?"
      end
      nivel = info ? info[:level].to_i : 0
      nivel_texto = nivel > 0 ? ", todos a nivel #{nivel}" : ""
      "#{name} te reta a un combate individual (equipos curados, sin objetos " +
        "de la mochila, sin EXP#{nivel_texto}). \302\277Aceptas?"
    end

    # Reto aleatorio aceptado: genera LOS DOS equipos con la semilla del
    # combate (random_team.rb, build_pair), con una ventana de progreso, y se
    # los da al controlador, que compara su hash con el del otro juego.
    # Graphics.update en cada intento: la sesion sigue latiendo.
    def self.generate_random_teams(link)
      info = link.random_setup
      return false unless info
      window = nil
      begin
        if defined?(Window_UnformattedTextPokemon) &&
           Window_UnformattedTextPokemon.respond_to?(:newWithSize)
          window = Window_UnformattedTextPokemon.newWithSize("", 0,
            Graphics.height - 96, Graphics.width, 96)
          window.z = 99999 if window.respond_to?(:z=)
        end
        tick = proc do |hechos, total|
          text = "Generando los equipos aleatorios... (#{hechos}/#{total})"
          window.text = text if window && window.text != text
          Graphics.update
          window.update if window
        end
        pair = P2P::RandomTeam.build_pair(:seed => info[:seed],
          :owners => [info[:host], info[:guest]], :tick => tick,
          :codec => P2P::BattleNet.codec)
        log("equipos aleatorios (semilla #{info[:seed]}): anfitrion " +
            pair[:host_names].join(", ") + " | invitado " + pair[:guest_names].join(", "))
        link.provide_random_teams!(pair[:host_blob], pair[:guest_blob])
      rescue Exception => error
        log("no se pudieron generar los equipos aleatorios: #{error.class}: #{error.message} | " +
            (error.backtrace || []).first(4).join(" | "))
        link.random_failed!("No se pudieron generar los equipos aleatorios " +
                            "(#{error.message}). Detalles en P2P/p2p.log.")
        false
      ensure
        window.dispose if window
      end
    end

    # Pantalla de equipos antes de un combate aleatorio: el tuyo con objeto
    # y movimientos, y el del rival con su icono y nombre. C (o 30 s) para
    # empezar. Sin las clases graficas del juego, un mensaje con los nombres.
    PREVIEW_SECONDS = 30 unless const_defined?(:PREVIEW_SECONDS)

    def self.team_preview(own, rival, rival_name)
      if defined?(Bitmap) && defined?(Sprite) && defined?(Viewport) &&
         respond_to?(:pbLoadPokemonIcon, true)
        begin
          return team_preview_screen(own, rival, rival_name)
        rescue Exception => error
          log("pantalla de equipos: #{error.class}: #{error.message} | " +
              (error.backtrace || []).first(3).join(" | "))
        end
      end
      P2P::Loader.tell(preview_text(own, rival, rival_name))
    end

    def self.preview_text(own, rival, rival_name)
      "Tu equipo: #{own.map { |p| P2P::RandomTeam.name_of(p) }.join(', ')}.\n" +
        "Equipo de #{rival_name}: #{rival.map { |p| P2P::RandomTeam.name_of(p) }.join(', ')}."
    end

    def self.move_name(id)
      return "" if id.to_i <= 0
      (defined?(PBMoves) && PBMoves.respond_to?(:getName)) ? PBMoves.getName(id).to_s : id.to_s
    rescue Exception
      id.to_s
    end

    def self.item_name(id)
      return "sin objeto" if id.to_i <= 0
      (defined?(PBItems) && PBItems.respond_to?(:getName)) ? PBItems.getName(id).to_s : id.to_s
    rescue Exception
      id.to_s
    end

    def self.team_preview_screen(own, rival, rival_name)
      w = Graphics.width
      h = Graphics.height
      viewport = Viewport.new(0, 0, w, h)
      viewport.z = 99999
      sprite = Sprite.new(viewport)
      bitmap = Bitmap.new(w, h)
      sprite.bitmap = bitmap
      icons = []
      begin
        bitmap.fill_rect(0, 0, w, h, Color.new(20, 24, 44))
        pbSetSystemFont(bitmap) if respond_to?(:pbSetSystemFont, true)
        shadow_text = proc do |x, y, tw, th, text, size, color|
          bitmap.font.size = size
          bitmap.font.color = Color.new(0, 0, 0, 160)
          bitmap.draw_text(x + 1, y + 1, tw, th, text.to_s)
          bitmap.font.color = color
          bitmap.draw_text(x, y, tw, th, text.to_s)
        end
        white = Color.new(248, 248, 248)
        soft = Color.new(190, 200, 224)
        gold = Color.new(255, 214, 124)
        shadow_text.call(12, 4, w - 24, 26, "Combate aleatorio contra #{rival_name}", 24, gold)
        top = 34
        row_h = [(h - top - 30) / 6, 40].max
        left_w = (w * 62) / 100
        bitmap.fill_rect(left_w + 2, top, 2, row_h * 6, Color.new(255, 255, 255, 60))
        shadow_text.call(8, top - 4, left_w, 18, "Tu equipo", 16, soft)
        shadow_text.call(left_w + 12, top - 4, w - left_w - 16, 18, "Equipo de #{rival_name}", 16, soft)
        draw_icon = proc do |pkmn, x, y, size|
          # En Z devuelve un BitmapWrapper (172 - PSystem_Utilities NUEVO.rb:1204);
          # en otras versiones de Essentials, un AnimatedBitmap.
          anim = pbLoadPokemonIcon(pkmn)
          src = anim.respond_to?(:bitmap) ? anim.bitmap : anim
          frame = src.height
          bitmap.stretch_blt(Rect.new(x, y, size, size), src, Rect.new(0, 0, frame, frame))
          icons << anim
        end
        own.each_with_index do |pkmn, i|
          y = top + 12 + i * row_h
          draw_icon.call(pkmn, 4, y, row_h - 4)
          mega = P2P::RandomTeam.mega?(pkmn, P2P::RandomTeam.data_for({})) rescue false
          title = "#{P2P::RandomTeam.name_of(pkmn)}  @ #{item_name(pkmn.item)}"
          title << "  (mega)" if mega
          shadow_text.call(row_h + 4, y, left_w - row_h - 8, 20, title, 18, white)
          moves = (pkmn.moves || []).map { |m| m ? move_name(m.id) : "" }.reject { |t| t.empty? }
          shadow_text.call(row_h + 4, y + 18, left_w - row_h - 8, 18, moves.join(" / "), 14, soft)
        end
        rival.each_with_index do |pkmn, i|
          y = top + 12 + i * row_h
          draw_icon.call(pkmn, left_w + 8, y, row_h - 4)
          shadow_text.call(left_w + row_h + 8, y + 8, w - left_w - row_h - 12, 20,
                           P2P::RandomTeam.name_of(pkmn), 18, white)
        end
        started = Time.now
        loop do
          left = PREVIEW_SECONDS - (Time.now - started).to_i
          bitmap.fill_rect(0, h - 24, w, 24, Color.new(20, 24, 44))
          shadow_text.call(12, h - 24, w - 24, 22,
                           "C: empezar el combate (empieza solo en #{[left, 0].max} s)", 16, soft)
          Graphics.update
          Input.update
          break if Input.trigger?(Input::C) || Input.trigger?(Input::B) || left <= 0
        end
      ensure
        icons.each { |anim| anim.dispose rescue nil }
        bitmap.dispose
        sprite.dispose
        viewport.dispose
      end
      true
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
    #
    # Todo pasa dentro de sandbox, tambien decodificar los equipos y ajustar
    # el nivel: con las reglas de cada partida (tope de nivel por medallas,
    # modo sin IV/EV...) cada juego calcularia unas estadisticas distintas.
    def self.run(link)
      setup = link.setup
      # Aleatorio: tampoco cuenta el interruptor "sin megas" de la partida.
      extra_off = []
      extra_off << ::NO_MEGA_EVOLUTION if setup[:random] && Object.const_defined?(:NO_MEGA_EVOLUTION)
      sandbox(extra_off) { play(link, setup) }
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
      # Red de seguridad: el HUD (temporizador, Poke Balls) nunca se queda en
      # el mapa, aunque la batalla no llegara a empezar o lanzara un error.
      P2P::BattleHud.close if defined?(P2P::BattleHud)
      P2P::AnilRandom.clear if defined?(P2P::AnilRandom)
      link.release! if link
      Input.update if defined?(Input)
    end

    def self.play(link, setup)
      host_party = P2P::BattleTeam.decode(setup[:host_team], link.codec)
      guest_party = P2P::BattleTeam.decode(setup[:guest_team], link.codec)
      [host_party, guest_party].each do |party|
        party.each { |pkmn| pkmn.heal if pkmn.respond_to?(:heal) }
      end
      # Regla "todos al mismo nivel" (si la trajo el reto): SOLO en las
      # copias de la simulacion; la partida de cada uno no se toca. Los dos
      # lados reciben los mismos blobs y las mismas reglas, asi que ajustan
      # igual y el hash coincide.
      nivel = setup[:level].to_i
      if nivel > 0
        P2P::BattleLink.scale_party(host_party, nivel)
        P2P::BattleLink.scale_party(guest_party, nivel)
        log("equipos ajustados a nivel #{nivel} (solo en la simulacion)" +
            (setup[:random] ? "; modo aleatorio" : ""))
      end
      session = link.session
      mine = session.identity
      theirs = session.peer || {}
      host_info, guest_info = link.role == :host ? [mine, theirs] : [theirs, mine]
      host_trainer = trainer_for(host_info)
      guest_trainer = trainer_for(guest_info)
      remote_trainer = setup[:local_index] == 0 ? guest_trainer : host_trainer
      v21 = defined?(::Battle) && defined?(::Battle::Battler) &&
            defined?(::PokeBattle_Battle) && ::PokeBattle_Battle.equal?(::Battle)
      # Invitado: ve el combate desde su lado (abajo) con un Proxy que espeja
      # posiciones, textos y ordenes. La simulacion no cambia.
      mirror = setup[:local_index] == 1
      environment = nil
      if v21
        scene = if defined?(::BattleCreationHelperMethods) &&
                   ::BattleCreationHelperMethods.respond_to?(:create_battle_scene)
                  ::BattleCreationHelperMethods.create_battle_scene
                else
                  ::Battle::Scene.new
                end
        scene = P2P::AnilMirror::Proxy.new(scene) if mirror
        battle = ::P2PLinkBattle.new(scene, host_party, guest_party,
                                    [host_trainer], [guest_trainer])
        battle.p2p_setup(link, :seed => setup[:seed], :local_index => setup[:local_index],
                         :names => { 0 => host_trainer.name, 1 => guest_trainer.name },
                         :mirror => mirror, :hud => false, :free_mega => setup[:random])
        battle.instance_variable_set(:@internalBattle, false)
        battle.instance_variable_set(:@expGain, false)
        battle.instance_variable_set(:@moneyGain, false)
        battle.instance_variable_set(:@switchStyle, false)
        battle.instance_variable_set(:@doublebattle, false)
        battle.instance_variable_set(:@items, [])
        battle.instance_variable_set(:@ally_items, [])
        battle.instance_variable_set(:@showAnims, defined?($PokemonSystem) &&
                                                  $PokemonSystem.battlescene == 0)
        battle.instance_variable_set(:@environment, :None)
        fondo = apply_v21_backdrop(battle)
        log("escena v21 (Battle::Scene)#{mirror ? ' espejada (invitado abajo)' : ''}; " +
            "fondo #{fondo.inspect}")
      else
        scene = pbNewBattleScene
        scene = P2P::SceneMirror::Proxy.new(scene, mirror) if mirror
        # Battleback como en un combate NPC: el entorno de ESTE mapa, solo
        # para el fondo (088:1621 pbBackdrop). La simulacion sigue con None.
        environment = local_environment
        if scene.respond_to?(:p2p_environment=)
          scene.p2p_environment = environment if environment
        end
        log("escena #{mirror ? 'espejada (invitado abajo)' : 'canonica (anfitrion abajo)'}; " +
            "entorno local para el fondo #{environment.inspect}")
        battle = ::P2PLinkBattle.new(scene, host_party, guest_party, host_trainer, guest_trainer)
        battle.p2p_setup(link, :seed => setup[:seed], :local_index => setup[:local_index],
                         :names => { 0 => host_trainer.name, 1 => guest_trainer.name },
                         :mirror => mirror, :free_mega => setup[:random])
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
      end
      bgm = nil
      begin
        bgm = pbGetTrainerBattleBGM(remote_trainer)
      rescue Exception
      end
      if setup[:random]
        own, rival = setup[:local_index] == 0 ? [host_party, guest_party] : [guest_party, host_party]
        team_preview(own, rival, remote_trainer.name)
      end
      link.begin!
      log("empieza contra #{remote_trainer.name} (semilla #{setup[:seed]}, indice local #{setup[:local_index]})")
      decision = 0
      P2P::BattleRng.current = battle.p2p_rng
      PBTypes.setInverse(false) if defined?(PBTypes) && PBTypes.respond_to?(:setInverse)
      if v21
        pbBattleAnimation(bgm, 1, [remote_trainer]) {
          pbSceneStandby { decision = battle.pbStartBattle }
        }
      else
        pbBattleAnimation(bgm, remote_trainer.trainertype, remote_trainer.name) {
          pbSceneStandby { decision = battle.pbStartBattle(true) }
        }
      end
      log("terminado: decision #{decision}, #{link.result ? link.result[:text] : 'sin resultado'}" +
          " (PRNG #{battle.p2p_rng.count} tiradas)")
      @last_result = link.result
      @told = link.result
      decision
    end

    def self.trainer_for(info)
      info ||= {}
      name = info["name"].to_s
      name = "Entrenador" if name.empty?
      if defined?(::NPCTrainer) && defined?(::Battle) &&
         (!defined?(::PokeBattle_Trainer) || defined?(::Trainer))
        # El tipo del otro jugador (viaja como numero); si no se reconoce, el
        # propio, que al menos tiene dibujo.
        data = P2P::Game.player_metadata_for(info["trainertype"])
        type = data ? data.trainer_type : nil
        if type.nil? && defined?(P2P::Game) && P2P::Game.respond_to?(:trainer)
          player = P2P::Game.trainer
          type = player.trainer_type if player && player.respond_to?(:trainer_type)
        end
        type ||= :PLAYER
        trainer = ::NPCTrainer.new(name, type)
      else
        trainer = PokeBattle_Trainer.new(name, info["trainertype"].to_i)
      end
      trainer.id = info["trainer_id"].to_i if trainer.respond_to?(:id=)
      trainer.party = [] if trainer.respond_to?(:party=)
      trainer
    end

    # Copia de $game_switches / $game_variables mientras dura el combate:
    # lo que el combate escriba (p. ej. 231 - Sistema de Puntos.rb:37-45
    # resta puntos al debilitarse) se descarta, y los interruptores que
    # cambian la logica se fuerzan igual en los dos juegos.
    #
    # En Anil (v21) se apagan TODOS: hay muchos que cambian el combate (149
    # sin IV/EV, 148 inverso, 147 VGC, 666 radical, 155 Mewtwo, el de jefe...)
    # y ninguno hace falta aqui. Tambien las reglas de P2P::Anil.neutral.
    def self.sandbox(extra_off = [])
      saved_switches = $game_switches
      saved_variables = $game_variables
      begin
        $game_switches = copy(saved_switches)
        $game_variables = copy(saved_variables)
        if $game_switches
          ids = FORCED_OFF_SWITCHES.dup
          ids.concat(extra_off)
          ids << ::Boss if Object.const_defined?(:Boss) && ::Boss.is_a?(Integer)
          ids.concat(switches_on($game_switches)) if P2P::Anil.active?
          ids.each do |id|
            begin
              $game_switches[id] = false
            rescue Exception
            end
          end
        end
        P2P::Anil.neutral { yield }
      ensure
        $game_switches = saved_switches
        $game_variables = saved_variables
      end
    end

    # Ids de los interruptores encendidos.
    def self.switches_on(switches)
      data = switches.instance_variable_get(:@data)
      return [] unless data.is_a?(Array)
      (0...data.length).select { |id| data[id] }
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
