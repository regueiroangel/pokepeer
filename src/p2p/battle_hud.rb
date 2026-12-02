# PokePeer Online - HUD del combate link (Ruby 1.8.7 compatible).
#
# Dos piezas en la pantalla de combate, solo de presentacion
# (docs/combate.md, «Temporizador y equipo del rival»):
#
#   * Poke Balls del rival: la fila del equipo rival que la escena del juego
#     ensena al empezar un combate contra un entrenador NPC (088 -
#     PokeBattle_Scene.rb:1712-1819), igual y fija durante todo el combate. Se
#     reutiliza en tiempo de ejecucion lo que el juego tiene para eso: sus
#     graficos desde su carpeta (Graphics/Pictures/ballnormal, ballstatus,
#     ballfainted, ballempty y la barra battleLineup), su regla para cada
#     hueco (vacio si no hay Pokemon, debilitado si PS <= 0, con problema de
#     estado si status > 0; 088:1737-1764) y su geometria
#     (PokeBattle_SceneConstants: FOEPARTYBAR_X/Y, FOEPARTYBALL1_X/Y y
#     FOEPARTYBALL_GAP, 087:68-72): 6 huecos, la primera Ball hacia el centro,
#     cada 32 px hacia el borde, la barra 30 px por debajo de las Balls
#     entrando desde el borde izquierdo. Unica diferencia de sitio: en el
#     juego la fila va en y 84, sobre la parte baja de la caja del rival, que
#     durante el combate esta en pantalla (FOEBOX_Y 36 + 62 px; en 72-88 su
#     insignia de estado y su barra de PS); se baja lo justo para quedar
#     debajo de la caja (14 px). Los sprites de la escena no sirven: los
#     libera al sacar el primer Pokemon (088:2186-2191). Las Balls van
#     ordenadas (bien, con problema de estado, debilitados) en los primeros
#     huecos y no por hueco del equipo: no dicen que Pokemon es cada una ni
#     cual esta disfrazado (Ilusion), solo lo que el combate ya ha ensenado.
#     Se actualizan al empezar cada eleccion y al terminar, con las
#     animaciones acabadas. El sprite va en el hash de sprites de la escena:
#     se funde y se oculta con ella (pantalla de equipo) y la escena lo libera
#     al cerrar. Si faltan los graficos del juego, se dibujan unas Balls y la
#     linea parecidas.
#   * Temporizador de la eleccion en curso (P2P::TurnClock, battle.rb), arriba
#     a la derecha, en un viewport propio por encima de la pantalla de equipo:
#     sigue a la vista mientras eliges el Pokemon. Amarillo al avisar, rojo y
#     parpadeando al final, gris con "II" mientras la conexion esta en pausa
#     y atenuado mientras espera a que el otro juego llegue al turno.
#
# Solo LEE el reloj y el equipo del rival de la batalla canonica: no escribe
# nada en la batalla, no usa el PRNG del combate y no entra en el hash. Se
# refresca en cada Graphics.update (extension del runtime), asi que sigue vivo
# dentro de los menus del combate, que tienen su propio bucle. Cualquier fallo
# cierra el HUD y queda en P2P/p2p.log; el combate sigue igual sin el.
module P2P
  module BattleHud
    # Graficos del juego de la fila de equipos (088:1737-1764 y 1807).
    BALL_PICTURES = {
      :ok => "Graphics/Pictures/ballnormal",
      :status => "Graphics/Pictures/ballstatus",
      :fainted => "Graphics/Pictures/ballfainted",
      :empty => "Graphics/Pictures/ballempty"
    } unless const_defined?(:BALL_PICTURES)
    LINEUP_PICTURE = "Graphics/Pictures/battleLineup" unless const_defined?(:LINEUP_PICTURE)
    BALL_ORDER = [:ok, :status, :fainted] unless const_defined?(:BALL_ORDER)
    # Huecos de la fila (088:1735: for i in 0...6).
    MAX_BALLS = 6 unless const_defined?(:MAX_BALLS)

    # Medidas (pantalla de 512x384 de Pokemon Z).
    BALL = 30 unless const_defined?(:BALL)
    # Geometria de la fila del rival y de su caja si no estan las constantes
    # de la escena (los valores de 087:50-51 y 68-72).
    LINEUP_DEFAULTS = { :FOEPARTYBAR_X => 248, :FOEPARTYBAR_Y => 114,
                        :FOEPARTYBALL1_X => 174, :FOEPARTYBALL1_Y => 84,
                        :FOEPARTYBALL_GAP => 32, :FOEBOX_Y => 36 } unless const_defined?(:LINEUP_DEFAULTS)
    # Alto de la caja del rival en un combate individual (battleFoeBoxS).
    FOE_BOX_H = 62 unless const_defined?(:FOE_BOX_H)
    LINEUP_H = 3 unless const_defined?(:LINEUP_H)
    # Linea de la barra si falta battleLineup (la de Pokemon Z: blanca,
    # translucida, en su ultima fila).
    LINEUP_LINE = [251, 248, 241, 179] unless const_defined?(:LINEUP_LINE)
    RIVAL_KEY = "p2p_rival_balls" unless const_defined?(:RIVAL_KEY)
    # La z de las Balls de la fila del juego (088:1769); la caja del rival va
    # en 50, pero no se tocan.
    RIVAL_Z = 41 unless const_defined?(:RIVAL_Z)
    # El temporizador cuelga del borde de arriba: los primeros TOP_HIDE px de
    # su dibujo quedan fuera.
    TOP_HIDE = 4 unless const_defined?(:TOP_HIDE)
    TIMER_W = 96 unless const_defined?(:TIMER_W)
    TIMER_H = 34 unless const_defined?(:TIMER_H)
    TIMER_MARGIN = 6 unless const_defined?(:TIMER_MARGIN)
    # Por encima de la escena de combate y de la pantalla de equipo (99999).
    TIMER_Z = 100000 unless const_defined?(:TIMER_Z)
    HELD_ALPHA = 150 unless const_defined?(:HELD_ALPHA)
    FADE_STEP = 32 unless const_defined?(:FADE_STEP)

    # Colores del juego: pizarra del menu de pausa (ui.rb), texto de los
    # mensajes y de los PP del combate (087 - PokeBattle_SceneConstants.rb).
    INK = [24, 28, 36, 220] unless const_defined?(:INK)
    EDGE = [255, 255, 255, 170] unless const_defined?(:EDGE)
    FILL = [49, 59, 71, 210] unless const_defined?(:FILL)
    TEXT_COLORS = {
      :normal => [[248, 248, 248], [72, 72, 72]],
      :held => [[248, 248, 248], [72, 72, 72]],
      :warn => [[248, 192, 0], [144, 104, 0]],
      :critical => [[248, 72, 72], [136, 48, 48]],
      :expired => [[248, 72, 72], [136, 48, 48]],
      :paused => [[176, 184, 196], [56, 60, 68]]
    } unless const_defined?(:TEXT_COLORS)
    # Barra con los colores de la de PS (oscuro, claro).
    BAR_COLORS = {
      :normal => [[0, 144, 0], [24, 192, 32]],
      :held => [[0, 144, 0], [24, 192, 32]],
      :warn => [[176, 104, 8], [248, 176, 0]],
      :critical => [[168, 48, 56], [248, 88, 40]],
      :expired => [[168, 48, 56], [248, 88, 40]],
      :paused => [[88, 92, 100], [150, 156, 168]]
    } unless const_defined?(:BAR_COLORS)
    # Ball dibujada si faltan los graficos del juego: color de arriba.
    FALLBACK_TOP = {
      :ok => [232, 64, 48], :status => [176, 96, 208], :fainted => [128, 128, 136]
    } unless const_defined?(:FALLBACK_TOP)

    class << self
      # HUD abierto (uno a la vez: solo hay un combate) o nil.
      attr_reader :current
    end

    # --- Logica pura (se prueba sin juego) -----------------------------------

    # Estado de cada Pokemon del rival que se ensena: :ok, :status o
    # :fainted (la regla de la alineacion del juego, 088:1739-1745), ordenados
    # asi (nunca por hueco) y sin huevos. Solo simbolos: ni especie, ni
    # nombre, ni movimientos.
    def self.ball_states(party)
      found = []
      (party || []).each do |pkmn|
        next if pkmn.nil? || egg?(pkmn)
        found << state_of(pkmn)
        break if found.size >= MAX_BALLS
      end
      sorted = []
      BALL_ORDER.each { |state| found.each { |s| sorted << s if s == state } }
      sorted
    end

    def self.state_of(pkmn)
      hp = pkmn.respond_to?(:hp) ? pkmn.hp.to_i : 0
      return :fainted if hp <= 0
      status = pkmn.respond_to?(:status) ? pkmn.status.to_i : 0
      status > 0 ? :status : :ok
    end

    def self.egg?(pkmn)
      return true if pkmn.respond_to?(:isEgg?) && pkmn.isEgg?
      return true if pkmn.respond_to?(:egg?) && pkmn.egg?
      false
    rescue Exception
      false
    end

    # Pokemon que aun pueden combatir.
    def self.remaining(states)
      states.select { |s| s != :fainted }.size
    end

    # Lo que ensena cada uno de los 6 huecos de la fila: los estados (ya
    # ordenados) en los primeros y :empty (ballempty) en los que faltan, como
    # la fila del juego con un equipo de menos de 6 (088:1737-1746).
    def self.lineup_slots(states)
      slots = (states || [])[0, MAX_BALLS]
      slots + [:empty] * (MAX_BALLS - slots.size)
    end

    # Geometria de la fila del rival, de las constantes de la escena del
    # juego (087:50-51 y 68-72) si estan: {:bar_end, :first, :gap, :ball_y,
    # :bar_y}. box_h: alto de la caja del rival (de la escena, si se sabe).
    # ball_y es el de la escena (FOEPARTYBALL1_Y) bajado lo justo para no
    # pisar la caja del rival, que en el juego no esta en pantalla mientras
    # se ve la fila; la barra conserva su distancia (FOEPARTYBAR_Y -
    # FOEPARTYBALL1_Y = 30).
    def self.lineup_geometry(box_h = nil)
      scene = defined?(::PokeBattle_SceneConstants) ? ::PokeBattle_SceneConstants : nil
      v = {}
      LINEUP_DEFAULTS.each do |name, default|
        value = nil
        begin
          value = scene.const_get(name) if scene && scene.const_defined?(name)
        rescue Exception
          value = nil
        end
        v[name] = value.is_a?(Numeric) ? value.to_i : default
      end
      box_h = FOE_BOX_H unless box_h.is_a?(Numeric) && box_h > 0
      box_bottom = v[:FOEBOX_Y] + box_h.to_i
      shift = [box_bottom - v[:FOEPARTYBALL1_Y], 0].max
      { :bar_end => v[:FOEPARTYBAR_X], :first => v[:FOEPARTYBALL1_X],
        :gap => v[:FOEPARTYBALL_GAP], :ball_y => v[:FOEPARTYBALL1_Y] + shift,
        :bar_y => v[:FOEPARTYBAR_Y] + shift, :shift => shift }
    end

    # x de cada hueco, como en la fila del juego: el primero hacia el centro
    # de la pantalla y los demas hacia el borde (088:1767 y 1780-1781).
    def self.lineup_x(n = MAX_BALLS, geometry = nil)
      geometry ||= lineup_geometry
      (0...[n.to_i, MAX_BALLS].min).map { |i| [geometry[:first] - i * geometry[:gap], 0].max }
    end

    def self.available?
      defined?(::Sprite) && defined?(::Bitmap) && defined?(::Viewport) &&
        defined?(::Color) && defined?(::Graphics) ? true : false
    end

    # --- Ciclo de vida -------------------------------------------------------

    # Monta el HUD de una batalla (o nil sin clases graficas o si falla).
    # Nunca lanza: lo llama el motor dentro de su p2p_guard.
    def self.open(battle, scene)
      close
      return nil unless available?
      @current = View.new(battle, scene)
      log("montado (Poke Balls del rival y temporizador)")
      @current
    rescue Exception => error
      log("no se pudo montar: #{error.class}: #{error.message} | " +
          (error.backtrace || []).first(3).join(" | "))
      begin
        @current.dispose if @current
      rescue Exception
      end
      @current = nil
      nil
    end

    # Libera el HUD (el de esa batalla, si se indica). Nunca lanza.
    def self.close(battle = nil)
      view = @current
      return false unless view
      return false if battle && !view.battle.equal?(battle)
      @current = nil
      begin
        view.dispose
      rescue Exception => error
        log("al liberar: #{error.class}: #{error.message}")
      end
      true
    end

    # En cada Graphics.update (extension del runtime, abajo).
    def self.frame
      view = @current
      return unless view
      view.update
    rescue Exception => error
      give_up("refrescando", error)
    end

    # Un fallo del HUD lo cierra (una sola linea en el log, no una por frame).
    def self.give_up(where, error)
      log("#{where}: #{error.class}: #{error.message} | " +
          (error.backtrace || []).first(3).join(" | ") + "; HUD cerrado")
      close
    end

    def self.log(message)
      P2P::Loader.boot_log("HUD combate: " + message.to_s) if defined?(P2P::Loader)
    rescue Exception
    end

    # --- Dibujo --------------------------------------------------------------

    def self.color(rgba)
      Color.new(rgba[0], rgba[1], rgba[2], rgba[3] || 255)
    end

    # Grafico del juego (pbResolveBitmap pone la extension, 051 -
    # SpriteWindow.rb:1397) o nil si no esta.
    def self.load_picture(name)
      path = name
      if defined?(pbResolveBitmap)
        path = pbResolveBitmap(name)
        return nil unless path
      end
      Bitmap.new(path)
    rescue Exception
      nil
    end

    # Fuente del sistema del juego.
    def self.font(bitmap)
      if defined?(pbSetSystemFont)
        pbSetSystemFont(bitmap)
      else
        bitmap.font.size = 24
      end
    rescue Exception
    end

    # Texto con la sombra del juego (pbDrawShadowText, 051:947).
    def self.text(bitmap, str, x, y, w, h, base, shadow, align = 1)
      if defined?(pbDrawShadowText)
        pbDrawShadowText(bitmap, x, y, w, h, str.to_s, color(base), color(shadow), align)
      else
        bitmap.font.color = color(shadow)
        bitmap.draw_text(x + 2, y + 2, w, h, str.to_s, align)
        bitmap.font.color = color(base)
        bitmap.draw_text(x, y, w, h, str.to_s, align)
      end
    end

    # Pastilla: borde oscuro, filo claro y relleno pizarra translucido, con
    # las esquinas recortadas 1 px (fill_rect sustituye los pixeles).
    def self.pill(bitmap, x, y, w, h)
      bitmap.fill_rect(x + 1, y, w - 2, h, color(INK))
      bitmap.fill_rect(x, y + 1, w, h - 2, color(INK))
      bitmap.fill_rect(x + 2, y + 1, w - 4, h - 2, color(EDGE))
      bitmap.fill_rect(x + 1, y + 2, w - 2, h - 4, color(EDGE))
      bitmap.fill_rect(x + 2, y + 2, w - 4, h - 4, color(FILL))
    end

    # Circulo pixelado (como P2P::UI.disc).
    def self.disc(bitmap, cx, cy, r, rgba)
      c = color(rgba)
      (-r).upto(r) do |dy|
        half = Math.sqrt([r * r - dy * dy, 0].max).round
        bitmap.fill_rect(cx - half, cy + dy, half * 2 + 1, 1, c)
      end
    end

    # Poke Ball de respaldo (sin los graficos del juego), 30x30. Un hueco
    # vacio es un aro, como ballempty.
    def self.draw_ball(bitmap, x, y, state)
      cx = x + 15
      cy = y + 15
      r = 12
      if state == :empty
        disc(bitmap, cx, cy, r, [24, 24, 32, 255])
        disc(bitmap, cx, cy, r - 3, [0, 0, 0, 0])
        return
      end
      disc(bitmap, cx, cy, r + 1, [24, 24, 32, 255])
      top = FALLBACK_TOP[state] || FALLBACK_TOP[:ok]
      bottom = state == :fainted ? [176, 176, 184] : [240, 240, 240]
      (-r).upto(r) do |dy|
        half = Math.sqrt([r * r - dy * dy, 0].max).round
        bitmap.fill_rect(cx - half, cy + dy, half * 2 + 1, 1, color(dy < 0 ? top : bottom))
      end
      bitmap.fill_rect(cx - r, cy - 1, r * 2 + 1, 3, color([24, 24, 32, 255]))
      disc(bitmap, cx, cy, 4, [24, 24, 32, 255])
      disc(bitmap, cx, cy, 2, bottom)
    end

    # Reloj de 13x13 (o "II" en pausa) en el color del texto.
    def self.draw_clock(bitmap, x, y, base, paused)
      c = color(base)
      if paused
        bitmap.fill_rect(x + 2, y + 1, 3, 11, c)
        bitmap.fill_rect(x + 8, y + 1, 3, 11, c)
        return
      end
      disc(bitmap, x + 6, y + 6, 6, base)
      disc(bitmap, x + 6, y + 6, 4, FILL)
      bitmap.fill_rect(x + 6, y + 3, 1, 4, c)
      bitmap.fill_rect(x + 6, y + 6, 3, 1, c)
    end

    # La pantalla del HUD de una batalla.
    class View
      attr_reader :battle, :rival_states, :timer_key, :timer_sprite,
                  :rival_sprite, :timer_alpha

      # opts[:clock]: reloj para el parpadeo (por defecto Time.now).
      def initialize(battle, scene, opts = {})
        @battle = battle
        @scene = scene
        @now = opts[:clock] || proc { Time.now.to_f }
        @disposed = false
        @rival_states = nil
        @timer_key = nil
        @timer_alpha = 0
        begin
          build_timer
          build_rival
          refresh_rival!
        rescue Exception
          # Lo montado a medias no se queda en pantalla.
          dispose
          raise
        end
      end

      def disposed?
        @disposed
      end

      # Avanza el reloj de la eleccion (tambien dentro de los menus) y lo
      # ensena; sin eleccion en curso, el temporizador se funde.
      def update
        return if @disposed
        clock = @battle.p2p_turn_tick
        target = 0
        if clock
          target = clock.held? ? HELD_ALPHA : 255
          draw_timer(clock)
        end
        if @timer_alpha < target
          @timer_alpha = [@timer_alpha + FADE_STEP, target].min
        elsif @timer_alpha > target
          @timer_alpha = [@timer_alpha - FADE_STEP, target].max
        end
        unless @timer_sprite.disposed?
          @timer_sprite.opacity = @timer_alpha
          @timer_sprite.visible = @timer_alpha > 0
        end
      end

      # Vuelve a leer el equipo del rival (al empezar cada eleccion y al
      # terminar). Nunca lanza: lo llama el motor dentro de su p2p_guard.
      def refresh_rival
        refresh_rival!
      rescue Exception => error
        P2P::BattleHud.give_up("Poke Balls del rival", error)
      end

      def refresh_rival!
        return if @disposed
        states = P2P::BattleHud.ball_states(@battle.p2p_rival_party)
        return if states == @rival_states
        first = @rival_states.nil?
        @rival_states = states
        draw_rival(states)
        # La primera vez, con la escena ya en pantalla; despues la
        # visibilidad la lleva la escena (se oculta con la pantalla de equipo).
        @rival_sprite.visible = true if first && !@rival_sprite.disposed?
      end

      def dispose
        return if @disposed
        @disposed = true
        if @sprites && @sprites[RIVAL_KEY].equal?(@rival_sprite)
          @sprites.delete(RIVAL_KEY)
        end
        [@rival_sprite, @timer_sprite].each do |sprite|
          sprite.dispose if sprite && !sprite.disposed?
        end
        bitmaps = [@rival_bitmap, @timer_bitmap, @lineup] + (@balls ? @balls.values : [])
        bitmaps.each do |bitmap|
          bitmap.dispose if bitmap && !bitmap.disposed?
        end
        @timer_viewport.dispose if @timer_viewport && !@timer_viewport.disposed?
        @balls = {}
        @lineup = nil
      end

      private

      def build_timer
        @timer_viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
        @timer_viewport.z = TIMER_Z
        @timer_bitmap = Bitmap.new(TIMER_W, TIMER_H + TOP_HIDE)
        P2P::BattleHud.font(@timer_bitmap)
        @timer_sprite = Sprite.new(@timer_viewport)
        @timer_sprite.bitmap = @timer_bitmap
        @timer_sprite.x = Graphics.width - TIMER_W - TIMER_MARGIN
        @timer_sprite.y = -TOP_HIDE
        @timer_sprite.opacity = 0
        @timer_sprite.visible = false
      end

      # La alineacion del rival como la del juego: sus graficos (cargados
      # ahora de la carpeta del juego) y su geometria, en un solo sprite del
      # viewport y el hash de sprites de la escena (con el Proxy del espejo,
      # la escena real responde por el). Sin escena grafica, en pantalla sin
      # mas.
      def build_rival
        @balls = {}
        BALL_PICTURES.each { |state, name| @balls[state] = P2P::BattleHud.load_picture(name) }
        @lineup = P2P::BattleHud.load_picture(LINEUP_PICTURE)
        @sprites = (@scene.respond_to?(:sprites) && @scene.sprites.is_a?(Hash)) ? @scene.sprites : nil
        @geometry = P2P::BattleHud.lineup_geometry(foe_box_height)
        viewport = @scene.respond_to?(:viewport) ? @scene.viewport : nil
        viewport = nil if viewport && viewport.respond_to?(:disposed?) && viewport.disposed?
        # Balls y barra en un solo dibujo: de la fila de Balls a la barra hay
        # FOEPARTYBAR_Y - FOEPARTYBALL1_Y (30 en el juego).
        @bar_dy = [@geometry[:bar_y] - @geometry[:ball_y], 0].max
        @rival_bitmap = Bitmap.new([@geometry[:bar_end], BALL].max, [@bar_dy + LINEUP_H, BALL].max)
        @rival_sprite = Sprite.new(viewport)
        @rival_sprite.bitmap = @rival_bitmap
        @rival_sprite.x = 0
        @rival_sprite.y = @geometry[:ball_y]
        @rival_sprite.z = RIVAL_Z
        @rival_sprite.visible = false
        @sprites[RIVAL_KEY] = @rival_sprite if @sprites
      end

      # Alto de la caja del rival en esta escena (su sprite "battlebox1", en
      # indices de pantalla: tambien con el espejo es la de arriba), o nil.
      def foe_box_height
        box = @sprites ? @sprites["battlebox1"] : nil
        return nil unless box && box.respond_to?(:bitmap) && box.bitmap
        box.bitmap.height
      rescue Exception
        nil
      end

      # Como la fila del rival del juego: la barra (partybarfoe, 088:1804-
      # 1812) entra desde el borde izquierdo y acaba en FOEPARTYBAR_X; encima,
      # los 6 huecos (enemy0-5, 088:1752-1769) con su Ball o ballempty.
      def draw_rival(states)
        b = @rival_bitmap
        b.clear
        bar_end = @geometry[:bar_end]
        if @lineup && !@lineup.disposed?
          w = [@lineup.width, bar_end].min
          b.blt(bar_end - w, @bar_dy, @lineup, Rect.new(@lineup.width - w, 0, w, [@lineup.height, LINEUP_H].min))
        else
          b.fill_rect(0, @bar_dy + LINEUP_H - 1, bar_end, 1, P2P::BattleHud.color(LINEUP_LINE))
        end
        slots = P2P::BattleHud.lineup_slots(states)
        xs = P2P::BattleHud.lineup_x(slots.size, @geometry)
        slots.each_with_index do |state, i|
          picture = @balls[state]
          if picture && !picture.disposed?
            b.blt(xs[i], 0, picture, Rect.new(0, 0, [picture.width, BALL].min, [picture.height, BALL].min))
          else
            P2P::BattleHud.draw_ball(b, xs[i], 0, state)
          end
        end
      end

      def draw_timer(clock)
        phase = clock.phase
        blink = (phase == :critical || phase == :expired) && ((@now.call * 2).to_i % 2 == 1)
        bar = (clock.fraction * (TIMER_W - 16)).round
        key = [clock.seconds_left, phase, blink, bar]
        return if key == @timer_key
        @timer_key = key
        b = @timer_bitmap
        b.clear
        P2P::BattleHud.pill(b, 0, 0, TIMER_W, b.height)
        base, shadow = TEXT_COLORS[phase] || TEXT_COLORS[:normal]
        base = [255, 255, 255] if blink
        P2P::BattleHud.draw_clock(b, 9, TOP_HIDE + 8, base, phase == :paused)
        P2P::BattleHud.text(b, clock.text, 24, TOP_HIDE + 1, TIMER_W - 30, 26, base, shadow, 1)
        dark, light = BAR_COLORS[phase] || BAR_COLORS[:normal]
        y = b.height - 7
        b.fill_rect(8, y, TIMER_W - 16, 3, P2P::BattleHud.color([16, 20, 28, 200]))
        if bar > 0
          b.fill_rect(8, y, bar, 1, P2P::BattleHud.color(dark))
          b.fill_rect(8, y + 1, bar, 2, P2P::BattleHud.color(light))
        end
      end
    end

    # Extension del runtime: Runtime#update la llama en cada frame desde el
    # gancho de Graphics.update (p2p_loader.rb), en cualquier bucle del juego.
    module Hook
      def self.attach(runtime, session)
      end

      def self.update(runtime)
        P2P::BattleHud.frame
      end
    end
  end
end

P2P::Runtime.register_extension(P2P::BattleHud::Hook) if defined?(P2P::Runtime) &&
  P2P::Runtime.respond_to?(:register_extension)
