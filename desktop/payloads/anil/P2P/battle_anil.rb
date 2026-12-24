# PokePeer Online - combate link en Pokemon Anil (Essentials v21).
# Ruby 1.8.7 compatible.
#
# El motor de Z (battle_engine.rb) esta escrito para PokeBattle_Battle. En v21
# la clase es Battle y las elecciones se guardan con simbolos (:UseMove,
# :SwitchOut, :None). Este modulo se incluye DESPUES de P2P::LinkBattle en
# P2PLinkBattle para cambiar solo lo que depende de esa API:
#   * menu de la fase de comandos (pbCommandMenu/pbFightMenu/pbPartyMenu),
#   * lectura de @choices para mandar la eleccion,
#   * cambio de Pokemon (pbPartyScreen en vez de la escena de v16) y
#     sustitucion de los debilitados (pbEORSwitch en vez de pbSwitch),
#   * ventana de espera de la escena de v21.
# El resto (PRNG, hash, red, fin de combate) lo comparte con Z.
module P2P
  module AnilBattle
    MOVE = P2P::BattleLink::MOVE
    SWITCH = P2P::BattleLink::SWITCH
    AUTO = P2P::BattleLink::AUTO

    # Menu local de v21. Devuelve {:kind, :a, :b, :c} o {:kind => :forfeit}.
    # No se permiten objetos, huida ni Poké Balls; B en el menu de comandos
    # vuelve a preguntar (en un combate individual no hay otro combatiente).
    def p2p_local_command(i)
      first = true
      loop do
        cmd = pbCommandMenu(i, first)
        first = false
        case cmd
        when 0
          if pbFightMenu(i)
            choice = p2p_v21_choice(i)
            return choice if choice
          end
        when 1
          pbDisplay("No se pueden usar objetos de la mochila en un combate online.")
        when 2
          if pbPartyMenu(i)
            choice = p2p_v21_choice(i)
            return choice if choice
          end
        when 3
          if pbDisplayConfirm("Quieres rendirte? Perderas el combate.")
            return { :kind => :forfeit }
          end
        when 4
          pbDisplay("No se puede hacer en un combate online.")
        when -2
          pbDebugMenu
        end
      end
    end

    # Convierte @choices[i] de v21 en la eleccion que viaja por P2P.
    def p2p_v21_choice(i)
      choice = @choices[i]
      return nil unless choice
      case choice[0]
      when :UseMove
        mega = (@megaEvolution[p2p_side(i)][p2p_owner(i)] == i) ? 1 : 0
        { :kind => MOVE, :a => choice[1].to_i, :b => choice[3].to_i, :c => mega }
      when :SwitchOut
        { :kind => SWITCH, :a => choice[1].to_i, :b => -1, :c => 0 }
      when :None
        { :kind => AUTO, :a => 0, :b => -1, :c => 0 }
      end
    end

    def p2p_ui_switch(index, lax, cancancel)
      pbPartyScreen(index, lax, cancancel)
    end

    # v21 no tiene pbCanSwitchLax?: el equivalente es pbCanSwitchIn?.
    def pbCanSwitchLax?(index, party, show = false)
      pbCanSwitchIn?(index, party)
    end

    # El tercer argumento de v21 es la pantalla del equipo (o nil), no un
    # booleano como en Z: con false fallaria al querer ensenar el motivo.
    def pbCanSwitch?(index, party = -1, scene = nil)
      super(index, party, scene || nil)
    end

    # v21 lo llama con uno, dos o tres argumentos (Ida y Vuelta, Boton Escape,
    # Retirada...); en Z siempre llegan los tres.
    def pbSwitchInBetween(index, lax = false, cancancel = false)
      super(index, lax, cancancel)
    end

    # Sustituto de los debilitados. En v21 el motor llama a pbEORSwitch, no a
    # pbSwitch: mismo orden canonico que en Z (cada lado elige el suyo, se
    # espera al otro y entran en orden de indice) y sin "estilo cambio". Se
    # repite por si las trampas debilitan al que acaba de entrar.
    def pbEORSwitch(favorDraws = false)
      return if @decision > 0 && !favorDraws
      return if @decision == 5 && favorDraws
      pbJudge
      return if @decision > 0
      p2p_guard do
        loop do
          needed = []
          @battlers.each_with_index do |battler, index|
            next if !battler || !battler.fainted?
            needed << index if pbCanChooseNonActive?(index)
          end
          break if needed.empty?
          picks = p2p_ask_replacements(p2p_next_seq, needed)
          needed.each { |index| pbRecallAndReplace(index, picks[index]) }
          pbOnBattlerEnteringBattle(needed.dup)
          break if @decision > 0
        end
      end
    end

    # En combate individual @battlers[2]/[3] son nil; el pbCanShowCommands? de
    # v21 mira .isCommander? antes de comprobar nil.
    def pbCanShowCommands?(index)
      return false unless @battlers[index]
      super
    end

    # Ventana de espera de la escena de v21 (sprites["messageWindow"]).
    def self.patch_scene
      return false unless defined?(::Battle::Scene)
      klass = ::Battle::Scene
      return true if klass.method_defined?(:p2p_wait_frame)
      klass.class_eval do
        def p2p_wait_frame(text)
          pbShowWindow(Battle::Scene::MESSAGE_BOX)
          cw = @sprites["messageWindow"]
          if @p2p_wait_text != text
            cw.text = text if cw
            @p2p_wait_text = text
          end
          pbGraphicsUpdate
          Input.update
          pbFrameUpdate(cw)
        end

        def p2p_cancel_pressed?
          Input.trigger?(Input::B)
        end

        def p2p_wait_done
          return unless @p2p_wait_text
          @p2p_wait_text = nil
          cw = @sprites["messageWindow"]
          cw.text = "" if cw
          cw.visible = false if cw
        end
      end
      true
    rescue Exception
      false
    end
  end
end
