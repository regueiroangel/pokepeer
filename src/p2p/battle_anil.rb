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
        # Forcejeo: sin movimientos que elegir el juego registra el -1.
        return { :kind => AUTO, :a => 0, :b => -1, :c => 0 } if choice[1].to_i < 0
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

    # Mega Aro (pbHasMegaRing en Z). El juego mira la mochila solo para el
    # indice 0; para el 1 mira los objetos del "entrenador rival", que aqui no
    # tiene: el invitado no podia megaevolucionar nunca.
    def pbHasMegaRing?(index)
      return true unless p2p_local?(index)
      return true if @p2p_free_mega
      # v20/v21: mochila $bag.
      if defined?($bag) && $bag
        return (@mega_rings || []).any? { |ring| $bag.has?(ring) }
      end
      # v19: mochila $PokemonBag. No sirve super: el juego da Mega Aro
      # automaticamente al lado rival y el del invitado es el indice 1.
      if defined?($PokemonBag) && $PokemonBag
        rings = nil
        if defined?(Settings) && Settings.respond_to?(:const_defined?) &&
           Settings.const_defined?(:MEGA_RINGS)
          rings = Settings::MEGA_RINGS
        end
        rings = @mega_rings if rings.nil? || rings.empty?
        rings ||= []
        blocked = false
        if defined?(PBItems) && PBItems.respond_to?(:const_defined?) &&
           PBItems.const_defined?(:GOLDENMASKON) &&
           $PokemonBag.respond_to?(:pbHasItem?)
          blocked = !!$PokemonBag.pbHasItem?(:GOLDENMASKON)
        end
        return false if blocked
        rings.each do |ring|
          has = false
          has = $PokemonBag.pbHasItem?(ring) if !has && $PokemonBag.respond_to?(:pbHasItem?)
          has = $PokemonBag.has?(ring) if !has && $PokemonBag.respond_to?(:has?)
          return true if has
        end
      end
      false
    end

    # Sentencia con la tabla legendaria: elige el tipo con Array#sample.
    def pbCalcOptimalType(*args)
      @p2p_rng.seed_global { super }
    end

    # Movimientos de 2 a 5 golpes con el Dado Trucado: Array#sample.
    module SyncedHits
      def pbNumHits(user, targets)
        rng = @battle.respond_to?(:p2p_rng) ? @battle.p2p_rng : nil
        rng ? rng.seed_global { super } : super
      end
    end

    def self.patch_moves
      return false unless defined?(::Battle::Move::HitTwoToFiveTimes)
      klass = ::Battle::Move::HitTwoToFiveTimes
      klass.send(:prepend, SyncedHits) unless klass.include?(SyncedHits)
      true
    end

    # v21 no tiene pbCanSwitchLax?: el equivalente es pbCanSwitchIn?.
    # v19 si lo tiene (misma firma que v16): se deja el del juego.
    def pbCanSwitchLax?(index, party, show = false)
      return pbCanSwitchIn?(index, party) if respond_to?(:pbCanSwitchIn?, true)
      super(index, party, show)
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
          if respond_to?(:pbOnBattlerEnteringBattle, true)
            pbOnBattlerEnteringBattle(needed.dup)
          elsif respond_to?(:pbPriority, true)
            # Essentials v19: no tiene pbOnBattlerEnteringBattle; el efecto
            # de entrada de los sustitutos se aplica aqui, como en su pbEORSwitch.
            pbPriority(true).each do |b|
              b.pbEffectsOnSwitchIn(true) if needed.include?(b.index)
            end
          end
          break if @decision > 0
        end
      end
    end

    # --- Textos vistos por el invitado (escena espejada) ---------------------

    # Presentacion: en el juego "te desafia" siempre el lado 1. Para el
    # invitado el rival es el lado 0 y sale primero. Solo cambia lo que se ve:
    # pbSendOut no tira dados ni depende del orden.
    def pbStartBattleSendOut(send_outs)
      return super unless p2p_mirror?
      rival = @player[0].full_name
      @scene.pbAnimateTrainerIntros if @scene.respond_to?(:pbAnimateTrainerIntros)
      pbDisplayPaused(p2p_text("{1} te desaf\303\255a!", rival))
      theirs = send_outs[0].flatten
      pbDisplayBrief(p2p_text("{1} saca a {2}!", rival, p2p_battler_names(theirs)))
      pbSendOut(theirs.map { |i| [i, @battlers[i].pokemon] }, true)
      mine = send_outs[1].flatten
      pbDisplayBrief(p2p_text("Adelante, {1}!", p2p_battler_names(mine)))
      pbSendOut(mine.map { |i| [i, @battlers[i].pokemon] }, true)
    end

    def p2p_battler_names(indices)
      indices.map { |i| @battlers[i].name }.join(" y ")
    end

    # "Regresa!" / "X retiro a Y" y "Te toca!" / "X saco a Y": el juego elige
    # el texto preguntando si el Pokemon es del jugador.
    def pbMessageOnRecall(*args)
      p2p_own_view { super }
    end

    def pbMessagesOnReplace(*args)
      p2p_own_view { super }
    end

    # Solo mientras se escribe uno de esos textos; en el resto del combate
    # "el jugador" es el anfitrion en los dos juegos.
    def pbOwnedByPlayer?(index)
      return super unless @p2p_own_view
      (index & 1) == 1
    end

    def p2p_own_view
      saved = @p2p_own_view
      @p2p_own_view = p2p_mirror?
      yield
    ensure
      @p2p_own_view = saved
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
          before = (defined?(Graphics) && Graphics.respond_to?(:frame_count)) ? Graphics.frame_count : nil
          if respond_to?(:pbUpdate)
            pbUpdate(cw)
          else
            pbGraphicsUpdate
            Input.update
            pbFrameUpdate(cw)
          end
          # En v21 estandar pbGraphicsUpdate hace Graphics.update; algunos
          # juegos (Panteon) lo quitan de ahi y lo llaman en pbUpdate. Si no
          # se ha avanzado ningun frame, se bombea aqui para que la red y la
          # escena sigan vivas durante la espera.
          if before && Graphics.frame_count == before
            Graphics.update
            Input.update
          end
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

  # Espejo de la escena del invitado en v21 (la idea esta explicada en
  # P2P::SceneMirror, battle_engine.rb). Cambia lo que es propio de v21:
  #   * los objetivos llegan en Arrays, a veces dentro de otros Arrays
  #     ([[combatiente, PS, eficacia], ...]). Un Array tambien responde a
  #     :index (busca un elemento), y tomarlo por un combatiente paraba el
  #     combate en el primer ataque: por eso se apago el espejo en beta.6;
  #   * hay muchos mas metodos con indice, y los plugins del juego anaden
  #     otros. Se reconocen por el nombre de sus parametros (idxBattler,
  #     idxTarget, side...), que en v21 es siempre el mismo;
  #   * el combatiente pregunta por su lado con opposes? y pbOwnedByPlayer?.
  # Los indices de pantalla nunca salen de la escena: lo que vuelve al motor
  # se traduce otra vez al indice canonico.
  module AnilMirror
    INDEX_NAME = /\A_?(idx(Battler|User|Target|Switcher|Side|A\z|B\z)|battler_?index\z|side\z)/i

    # Los conocidos van ademas en una tabla: un plugin puede envolverlos con
    # *args o con otro nombre de parametro.
    INDEX_ARGS = SceneMirror::Proxy::INDEX_ARGS.merge(
      :pbSideSize => [0],
      :pbChangePokemon => [0],
      :pbRefreshOne => [0],
      :pbSelectBattler => [0],
      :pbShowPartyLineup => [0],
      :pbHideCaptureBall => [0],
      :pbSwapBattlerSprites => [0, 1],
      :pbShowMegaEvolution => [0],
      :pbShowPrimalReversion => [0],
      :pbRevertBattlerStart => [0],
      :pbAnimateSubstitute => [0],
      :pbUpdateSubstituteSprite => [0]
    )

    # Solo comparan lados: con los indices de pantalla ya responden bien.
    RELATIVE = [:opposes?, :pbOwnedByPlayer?, :nearBattlers?]

    def self.flip(value)
      value.is_a?(Integer) && value >= 0 ? value ^ 1 : value
    end

    def self.battler?(value)
      return false if value.nil? || value.is_a?(Array) || value.is_a?(Integer) ||
                      value.is_a?(String) || value.is_a?(Symbol)
      value.respond_to?(:pokemonIndex) && value.respond_to?(:index)
    end

    # Combatientes del motor -> de pantalla, tambien dentro de Arrays. Un
    # Array sin combatientes se devuelve tal cual (el mismo objeto).
    def self.wrap(value)
      if value.is_a?(Array)
        list = value.map { |x| wrap(x) }
        same = true
        list.each_with_index { |x, i| same = false unless x.equal?(value[i]) }
        return same ? value : list
      end
      return value if value.is_a?(SceneMirror::Battler) || !battler?(value)
      Battler.new(value, flip(value.index))
    end

    # Lo contrario, para lo que la escena manda al motor.
    def self.unwrap(value)
      return value.battler if value.is_a?(SceneMirror::Battler)
      return value unless value.is_a?(Array)
      list = value.map { |x| unwrap(x) }
      same = true
      list.each_with_index { |x, i| same = false unless x.equal?(value[i]) }
      same ? value : list
    end

    # Posiciones de los argumentos que son un indice de combatiente o de lado.
    def self.index_positions(object, method)
      return [] if RELATIVE.include?(method)
      found = (INDEX_ARGS[method] || []).dup
      object.method(method).parameters.each_with_index do |entry, i|
        break unless entry[0] == :req || entry[0] == :opt
        found << i if entry[1].to_s =~ INDEX_NAME && !found.include?(i)
      end
      found
    rescue NameError
      found || []
    end

    # Sin el argumento, el motor supone 0 (el lado del jugador): en pantalla
    # el lado del jugador es el del invitado.
    def self.fill_default(object, method, args, positions)
      return args unless positions.include?(args.size)
      entry = object.method(method).parameters[args.size]
      return args unless entry && entry[0] == :opt && entry[1].to_s =~ /\Aidx/
      args + [0]
    rescue NameError
      args
    end

    # Los plugins preguntan con defined?(@scene.metodo), que no usa
    # respond_to? sino respond_to_missing?.
    class Battler < SceneMirror::Battler
      def respond_to_missing?(method, include_private = false)
        @battler.respond_to?(method, include_private)
      end

      def opposes?(other = 0)
        other = other.index if other.respond_to?(:index)
        (index & 1) != (other & 1)
      end

      def pbOwnedByPlayer?
        (index & 1) == 0
      end

      def idxOwnSide
        index & 1
      end

      def idxOpposingSide
        (index & 1) ^ 1
      end

      def battle
        View.new(@battler.battle)
      end

      def ==(other)
        other = other.battler if other.is_a?(SceneMirror::Battler)
        @battler.equal?(other)
      end

      def method_missing(method, *args, &block)
        args = args.map { |arg| AnilMirror.unwrap(arg) }
        AnilMirror.wrap(@battler.send(method, *args, &block))
      end
    end

    # Array del combate que se consulta por indice de combatiente o de lado.
    class Flipped
      def initialize(list)
        @list = list
      end

      def [](index)
        @list[AnilMirror.flip(index)]
      end

      def []=(index, value)
        @list[AnilMirror.flip(index)] = value
      end

      def respond_to?(method, include_private = false)
        super || @list.respond_to?(method, include_private)
      end

      def method_missing(method, *args, &block)
        @list.send(method, *args, &block)
      end
    end

    class View < SceneMirror::View
      def respond_to_missing?(method, include_private = false)
        @battle.respond_to?(method, include_private)
      end

      def battlers
        real = @battle.battlers
        (0...real.size).map do |screen|
          battler = real[AnilMirror.flip(screen)]
          battler ? Battler.new(battler, screen) : nil
        end
      end

      # La escena que pide la propia escena es la de verdad, sin traducir.
      def scene
        scene = @battle.scene
        scene.is_a?(SceneMirror::Proxy) ? scene.scene : scene
      end

      def choices
        Flipped.new(@battle.choices)
      end

      def positions
        Flipped.new(@battle.positions)
      end

      def sides
        Flipped.new(@battle.sides)
      end

      def pbPlayerBattlerCount
        allSameSideBattlers(0).size
      end

      def allOtherSideBattlers(index = 0)
        AnilMirror.wrap(super(index))
      end

      def allSameSideBattlers(index = 0)
        AnilMirror.wrap(super(index))
      end

      def pbGetOpposingIndicesInOrder(index)
        super(index).map { |i| AnilMirror.flip(i) }
      end

      def method_missing(method, *args, &block)
        positions = AnilMirror.index_positions(@battle, method)
        args = AnilMirror.fill_default(@battle, method, args, positions)
        args = args.map { |arg| AnilMirror.unwrap(arg) }
        positions.each { |i| args[i] = AnilMirror.flip(args[i]) if i < args.size }
        if block
          shown = block
          block = proc { |*items| shown.call(*items.map { |x| AnilMirror.wrap(x) }) }
        end
        AnilMirror.wrap(super(method, *args, &block))
      end
    end

    # @sprites de la escena visto desde el motor (Battler#battlerSprite).
    class Sprites
      NAME = /\A(pokemon|shadow|dataBox|abilityBar|substitute)_(\d+)\z/

      def initialize(sprites)
        @sprites = sprites
      end

      def [](name)
        @sprites[screen(name)]
      end

      def []=(name, value)
        @sprites[screen(name)] = value
      end

      def screen(name)
        found = NAME.match(name.to_s)
        found ? "#{found[1]}_#{found[2].to_i ^ 1}" : name
      end

      def respond_to?(method, include_private = false)
        super || @sprites.respond_to?(method, include_private)
      end

      def method_missing(method, *args, &block)
        @sprites.send(method, *args, &block)
      end
    end

    class Proxy < SceneMirror::Proxy
      def initialize(scene)
        super(scene, true)
      end

      def respond_to_missing?(method, include_private = false)
        @scene.respond_to?(method, include_private)
      end

      def sprites
        Sprites.new(@scene.sprites)
      end

      def pbStartBattle(battle)
        @scene.pbStartBattle(View.new(battle))
      end

      # Algunos juegos (Panteon) definen un pbDisplayMessage global con otra
      # firma en Item_Utilities; sin este metodo la llamada al Proxy podia
      # resolverse a ese metodo privado de Object en vez de a la escena.
      def pbDisplayMessage(*args, &block)
        @scene.pbDisplayMessage(*args, &block)
      end

      def pbChooseTarget(index, *args)
        AnilMirror.flip(@scene.pbChooseTarget(AnilMirror.flip(index), *args))
      end

      def method_missing(method, *args, &block)
        positions = AnilMirror.index_positions(@scene, method)
        args = args.map { |arg| AnilMirror.wrap(arg) }
        positions.each { |i| args[i] = AnilMirror.flip(args[i]) if i < args.size }
        @scene.send(method, *args, &block)
      end
    end
  end
end
