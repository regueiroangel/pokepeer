# PokePeer Online - prueba del HUD del combate (temporizador y Poke Balls del
# rival) DENTRO del juego real (solo pruebas; NO forma parte del kit).
#
# Se usa con dos COPIAS del juego en analysis\ con otro Title en Game.ini (asi
# guardan en "Saved Games\<Title>" y nunca tocan la partida del jugador):
#   mkxp.json: "preloadScript": ["P2P/p2p_preload.rb", "ingame_battle_test.rb"]
#   battle_test.cfg (junto a Game.exe), por ejemplo:
#     role=host            (o guest; o npc: sin conexion, un combate contra un
#                           entrenador NPC del juego para capturar su fila de
#                           Poke Balls de entrada y comparar; cierra sin guardar)
#     name=Luis            (el invitado cambia nombre e ID de su copia)
#     port=45700           (sala LAN en 127.0.0.1)
#     shots=D:/Dev/PokePeer/analysis/hud_shots   (carpeta de capturas)
#
# Que hace: carga la partida sin pasar por el titulo, conecta por LAN, el
# anfitrion reta ("Todos a nivel 50") y el invitado acepta. En el combate (con
# la escena real del juego) un bot pulsa las teclas con un guion por turno:
#   turno 0: el anfitrion tarda 4 s en elegir (el invitado espera)
#   turno 1: el anfitrion abre la pantalla de equipo y vuelve con B; desde
#            aqui el plazo baja a 30 s (aviso a los 15, rojo en los 8 ultimos)
#   turno 2: el anfitrion tarda 26 s (aviso y rojo en los dos); SOLO PRUEBA:
#            los dos juegos envenenan a los dos combatientes a la vez, para
#            ver una Ball "con problema de estado" (el hash lo comprueba)
#   turno 3: el anfitrion tarda 36 s: al invitado se le acaba el reloj y le
#            pregunta; elige "Seguir esperando"
#   turno 4: pausa simulada de 7 s en los dos (BattleLink#connection devuelve
#            :paused; el enlace LAN real no reconecta)
#   turno 5: el anfitrion se rinde
# Las capturas (Graphics.snap_to_bitmap) salen solas al ver cada fase del
# reloj, al cambiar las Poke Balls del rival y en momentos fijos del guion.
# Registro en P2P\battle_test.log; al terminar comprueba que el HUD se libero
# y cierra el juego.
module P2PBattleTest
  def self.cfg
    return @cfg if @cfg
    @cfg = {}
    if File.exist?("battle_test.cfg")
      File.readlines("battle_test.cfg").each do |line|
        key, value = line.strip.split("=", 2)
        @cfg[key] = value.to_s if key && !key.empty?
      end
    end
    @cfg
  end

  def self.host?
    cfg["role"] == "host"
  end

  # role=npc: sin conexion, un combate contra un entrenador NPC del juego
  # para capturar su fila de Poke Balls y compararla con la del HUD.
  def self.npc?
    cfg["role"] == "npc"
  end

  def self.tag
    return "npc" if npc?
    host? ? "h" : "g"
  end

  def self.log(message)
    Dir.mkdir("P2P") unless File.directory?("P2P")
    File.open("P2P/battle_test.log", "a") do |file|
      file.puts(Time.now.strftime("%H:%M:%S") + " " + message.to_s)
    end
  rescue Exception
  end

  def self.frames(count)
    count.times do
      Graphics.update
      Input.update
    end
  end

  # --- Partida y conexion (como ingame_trade_test.rb) ------------------------

  def self.load_save
    savefile = RTP.getSaveFileName("Game.rxdata")
    return false unless safeExists?(savefile)
    $PokemonTemp = PokemonTemp.new
    $game_temp = Game_Temp.new
    trainer = nil
    metadata = nil
    File.open(savefile, "rb") do |f|
      trainer = Marshal.load(f)
      Graphics.frame_count = Marshal.load(f)
      $game_system = Marshal.load(f)
      $PokemonSystem = Marshal.load(f)
      Marshal.load(f)
      $game_switches = Marshal.load(f)
      $game_variables = Marshal.load(f)
      $game_self_switches = Marshal.load(f)
      $game_screen = Marshal.load(f)
      $MapFactory = Marshal.load(f)
      $game_map = $MapFactory.map
      $game_player = Marshal.load(f)
      $PokemonGlobal = Marshal.load(f)
      metadata = Marshal.load(f)
      $ItemData = readItemList("Data/items.dat")
      $PokemonBag = Marshal.load(f)
      $PokemonStorage = Marshal.load(f)
    end
    $Trainer = trainer
    $PokemonMap = metadata
    $PokemonEncounters = PokemonEncounters.new
    $PokemonEncounters.setup($game_map.map_id)
    $MapFactory.setup($game_map.map_id)
    $game_player.center($game_player.x, $game_player.y)
    $game_map.update
    $PokemonMap.updateMap
    name = cfg["name"]
    if name && !name.empty? && $Trainer.name != name
      $Trainer.name = name
      $Trainer.id = ($Trainer.id ^ 0x5A5A1234) & 0xFFFFFFFF
    end
    $scene = Scene_Map.new
    log("partida cargada: #{$Trainer.name} mapa #{$game_map.map_id} equipo " +
        $Trainer.party.map { |p| "#{PBSpecies.getName(p.species)} Nv#{p.level}" }.join(", "))
    true
  end

  def self.connect
    runtime = P2P::Runtime.instance
    port = (cfg["port"] || "45700").to_i
    if host?
      runtime.host(port)
      log("sala LAN en #{port}")
    end
    start = Time.now.to_f
    last = 0
    loop do
      frames(1)
      session = runtime.session
      return true if session && session.connected?
      if !host? && Time.now.to_f - last > 3
        last = Time.now.to_f
        runtime.join("127.0.0.1:#{port}")
      end
      if Time.now.to_f - start > 90
        log("sin conexion en 90 s: #{runtime.last_error}")
        return false
      end
    end
  end

  # --- Bot: teclas por tiempo -------------------------------------------------

  @queue = []
  @auto_c = true
  @key = nil
  @frame = 0

  def self.key
    @key
  end

  # Pulsa `key` dentro de `seconds` segundos (una tecla por frame).
  def self.press_in(seconds, key)
    @queue << [Time.now.to_f + seconds, key]
    @queue = @queue.sort_by { |item| item[0] }
  end

  def self.shot_in(seconds, name)
    @queue << [Time.now.to_f + seconds, [:shot, name]]
    @queue = @queue.sort_by { |item| item[0] }
  end

  def self.without_auto_c
    old = @auto_c
    @auto_c = false
    begin
      yield
    ensure
      @auto_c = old
    end
  end

  # Cada Input.update: la tecla de este frame, capturas pendientes y las
  # capturas automaticas de cada fase del reloj.
  def self.tick
    @frame += 1
    @key = nil
    now = Time.now.to_f
    while @queue.first && @queue.first[0] <= now
      item = @queue.shift[1]
      if item.is_a?(Array) && item[0] == :shot
        shot(item[1])
      elsif item == :exit
        log("FIN npc: fila del juego capturada")
        exit
      else
        @key = item
        break
      end
    end
    lineup_pending = watch_lineup
    # C sola para pasar los mensajes del combate (nunca en el mapa: hablaria
    # con quien tenga delante), salvo mientras entra la fila del juego.
    @key = Input::C if @key.nil? && @auto_c && $p2p_bt_in_battle && !lineup_pending &&
                       @frame % 15 == 0
    watch_hud
    watch_end
  rescue SystemExit
    raise
  rescue Exception => error
    log("tick ERROR #{error.class}: #{error.message} | #{(error.backtrace || []).first(3).join(' | ')}")
  end

  def self.shot(name)
    dir = cfg["shots"] || "P2P/shots"
    begin
      Dir.mkdir(dir) unless File.directory?(dir)
    rescue Exception
    end
    bmp = Graphics.snap_to_bitmap
    path = File.join(dir, "#{tag}_#{name}.png")
    bmp.to_file(path)
    bmp.dispose
    hud = P2P::BattleHud.current
    info = ""
    if hud
      clock = hud.battle.p2p_turn
      info = " reloj=#{clock ? "#{clock.text}/#{clock.phase}/#{clock.mode}" : 'nil'}" +
             " temporizador alfa=#{hud.timer_alpha} balls=#{hud.rival_states.inspect}"
    end
    log("captura #{path}#{info}")
  rescue Exception => error
    log("captura #{name} FALLO #{error.class}: #{error.message}")
  end

  # Captura la primera vez que se ve cada (modo, fase) del reloj, cuando ya
  # lleva 0,6 s en pantalla, y cada vez que cambian las Poke Balls del rival.
  def self.watch_hud
    hud = P2P::BattleHud.current
    return unless hud
    $p2p_last_hud = hud
    clock = hud.battle.p2p_turn
    @seen ||= {}
    @since ||= {}
    if clock && hud.timer_alpha > 0
      key = "#{clock.mode}_#{clock.phase}"
      @since[key] ||= Time.now.to_f
      if !@seen[key] && Time.now.to_f - @since[key] > 0.6
        @seen[key] = true
        shot("reloj_#{key}")
      end
      @since.keys.each { |k| @since.delete(k) if k != key }
    end
    states = hud.rival_states
    if states && states != @last_states
      shot("balls_#{states.map { |s| s.to_s[0, 1] }.join}") if @last_states
      @last_states = states
    end
  end

  # La fila de Poke Balls de la entrada de la escena del juego (088:1712-
  # 1789): captura cuando las Balls ya estan en su sitio (@partyAnimPhase 3).
  # Devuelve true mientras no se ha capturado (para no pasar el mensaje).
  def self.watch_lineup
    scene = $p2p_bt_scene
    return false unless scene && !@lineup_done
    return false unless scene.instance_variable_get(:@enablePartyAnim)
    return true unless scene.instance_variable_get(:@partyAnimPhase) == 3
    @lineup_frames = (@lineup_frames || 0) + 1
    return true if @lineup_frames < 12
    @lineup_done = true
    sprites = scene.sprites
    info = (0...6).map do |i|
      s = sprites["enemy#{i}"]
      s ? "#{s.x},#{s.y}" : "-"
    end
    bar = sprites["partybarfoe"]
    log("fila del juego: balls rival en #{info.join(' ')}; barra en #{bar ? "#{bar.x},#{bar.y}" : '-'}")
    shot("fila_entrada_juego")
    false
  end

  def self.watch_end
    result = P2P::BattleGame.last_result
    return unless result && !@ended
    return if $scene && !$scene.is_a?(Scene_Map)
    @ended = Time.now.to_f
    log("combate terminado: #{result[:reason]} #{result[:text]}")
  end

  # --- Guion por turno ----------------------------------------------------------

  def self.call_once(name)
    @once ||= {}
    return false if @once[name]
    @once[name] = true
  end

  def self.real_battle(scene)
    battle = scene.instance_variable_get(:@battle)
    battle.respond_to?(:p2p_turn) && !battle.is_a?(P2P::LinkBattle) && battle.respond_to?(:battle) ?
      battle.battle : battle
  end

  def self.plan(turn, call)
    if host?
      case turn
      when 0 then { :think => 4.0, :cmd => :fight, :shots => { 2.0 => "t0_eligiendo" } }
      when 1
        call == 1 ? { :think => 1.2, :cmd => :party, :limits => true } :
                    { :think => 1.0, :cmd => :fight }
      when 2 then { :think => 26.0, :cmd => :fight, :poison => true,
                    :shots => { 17.0 => "t2_aviso", 24.0 => "t2_final" } }
      when 3 then { :think => 36.0, :cmd => :fight, :shots => { 33.0 => "t3_acabado" } }
      when 4 then { :think => 12.0, :cmd => :fight, :pause => [2.0, 9.0], :shots => { 5.0 => "t4_pausa" } }
      else { :think => 1.5, :cmd => :run }
      end
    else
      p = { :think => 0.8, :cmd => :fight }
      p[:limits] = true if turn == 1 && call == 1
      p[:poison] = true if turn == 2 && call == 1
      p[:pause] = [2.0, 9.0] if turn == 4
      p[:shots] = { 3.0 => "t0_esperando" } if turn == 0
      p[:shots] = { 5.0 => "t4_pausa" } if turn == 4
      p
    end
  end

  def self.command_menu(scene, index)
    if npc?
      # Combate NPC: la fila ya se fue (la escena la quita al sacar el
      # primer Pokemon); una captura del menu y se cierra sin guardar.
      shot_in(1.0, "menu_combate_npc")
      @queue << [Time.now.to_f + 2.0, :exit]
      return without_auto_c { yield }
    end
    battle = real_battle(scene)
    turn = battle.turncount.to_i
    @calls ||= {}
    @calls[turn] = (@calls[turn] || 0) + 1
    p = plan(turn, @calls[turn])
    log("menu de accion turno #{turn} (vez #{@calls[turn]}): #{p.inspect}")
    if p[:limits]
      # Desde aqui, plazos cortos para ver aviso, rojo y final en la prueba.
      battle.instance_variable_set(:@p2p_turn_limit, 30.0)
      battle.instance_variable_set(:@p2p_turn_warn, 15.0)
      battle.instance_variable_set(:@p2p_turn_critical, 8.0)
    end
    if p[:pause]
      t = Time.now.to_f
      $p2p_fake_pause = [t + p[:pause][0], t + p[:pause][1]]
    end
    if p[:poison] && call_once(:poison)
      # SOLO PRUEBA, para ver una Ball "con problema de estado": los dos
      # juegos envenenan a los dos combatientes en el mismo turno, antes de
      # la fase de ataque, asi la simulacion sigue igual en los dos (el hash
      # del turno siguiente lo comprueba).
      [0, 1].each do |i|
        b = battle.battlers[i]
        b.status = PBStatuses::POISON if b && b.status == 0 && !b.isFainted?
      end
      log("prueba: combatientes envenenados (#{battle.battlers[0].status}/#{battle.battlers[1].status})")
    end
    (p[:shots] || {}).each { |s, name| shot_in(s, name) }
    t = p[:think]
    u = Input::UP
    l = Input::LEFT
    d = Input::DOWN
    r = Input::RIGHT
    keys = case p[:cmd]
           when :party then [u, l, d, Input::C]
           when :run then [u, l, d, r, Input::C]
           else [u, l, Input::C]
           end
    keys.reverse.each_with_index { |k, i| press_in(t - i * 0.15, k) }
    without_auto_c { yield }
  end

  def self.fight_menu(scene, index)
    press_in(0.6, Input::C)
    without_auto_c { yield }
  end

  def self.switch_menu(scene, index, lax, cancancel)
    battle = scene.instance_variable_get(:@battle)
    unless cancancel
      party = battle.pbParty(index)
      (0...party.length).each do |i|
        if battle.pbCanSwitchLax?(index, i, false)
          log("sustituto automatico #{i}")
          return i
        end
      end
    end
    shot_in(2.5, "pantalla_de_equipo")
    press_in(3.5, Input::B)
    without_auto_c { yield }
  end

  def self.show_commands(scene, msg, commands)
    log("pregunta: #{msg} #{commands.inspect}")
    if msg.to_s.include?("no responde")
      shot_in(1.2, "pregunta_seguir_esperando")
      press_in(2.2, Input::C)
    else
      press_in(0.8, Input::C)
    end
    without_auto_c { yield }
  end

  # --- Fin ------------------------------------------------------------------------

  def self.finish
    hud = $p2p_last_hud
    if hud
      log("HUD tras el combate: liberado=#{hud.disposed?} temporizador=#{hud.timer_sprite.disposed?} " +
          "balls=#{hud.rival_sprite.disposed?} actual=#{P2P::BattleHud.current.inspect}")
    else
      log("el HUD no llego a montarse")
    end
    link = P2P::BattleNet.link
    if link
      hashes = link.local_hashes.keys.sort.map { |t| "#{t}=#{link.local_hashes[t][0]}" }
      log("hashes por turno: #{hashes.join(' ')} desync=#{link.desync.inspect}")
    end
    log("FIN #{P2P::BattleGame.last_result.inspect}")
  end

  # Un entrenador NPC del juego con menos de 6 Pokemon (para ver huecos
  # vacios en su fila) y de nivel bajo.
  def self.npc_battle
    trainers = load_data("Data/trainers.dat")
    pick = trainers.find do |t|
      party = t[3] || []
      party.size >= 2 && party.size <= 4 && party.all? { |p| p[1].to_i <= 20 }
    end
    pick ||= trainers.first
    log("combate NPC contra #{PBTrainers.getName(pick[0]) rescue pick[0]} #{pick[1]} " +
        "(#{(pick[3] || []).size} Pokemon, equipo #{pick[4]})")
    pbTrainerBattle(pick[0], pick[1], "Prueba", false, pick[4].to_i)
  end

  def self.run
    log("=== prueba HUD #{cfg.inspect} PokePeer #{P2P::MOD_VERSION}")
    return npc_battle if npc?
    return unless connect
    session = P2P::Runtime.instance.session
    log("conectado con #{session.peer['name']}")
    if host?
      frames(120)
      ok = P2P::BattleNet.link.challenge!(50)
      log("reto enviado: #{ok} #{P2P::BattleNet.link.result.inspect}")
    end
  rescue Exception => error
    log("ERROR #{error.class}: #{error.message} | #{(error.backtrace || []).first(8).join(' | ')}")
  end

  def self.install
    return if @installed
    @installed = true
    Scene_Intro.class_eval do
      alias_method :p2p_bt_main, :main
      def main
        return if P2PBattleTest.load_save
        p2p_bt_main
      rescue Exception => error
        P2PBattleTest.log("carga ERROR #{error.class}: #{error.message}")
        p2p_bt_main
      end
    end
    Scene_Map.class_eval do
      alias_method :p2p_bt_update, :update
      def update
        p2p_bt_update
        @p2p_bt = (@p2p_bt || 0) + 1
        if @p2p_bt == 60 && !$p2p_bt_started
          $p2p_bt_started = true
          P2PBattleTest.run
        end
        ended = P2PBattleTest.instance_variable_get(:@ended)
        if ended && Time.now.to_f - ended > 3 && !$p2p_bt_closing
          $p2p_bt_closing = true
          P2PBattleTest.shot("mapa_tras_combate")
          P2PBattleTest.finish
          P2PBattleTest.frames(60)
          exit
        end
      end
    end
    PokeBattle_Scene.class_eval do
      alias_method :p2p_bt_scene_start, :pbStartBattle
      def pbStartBattle(battle)
        $p2p_bt_scene = self
        $p2p_bt_in_battle = true if P2PBattleTest.npc?
        p2p_bt_scene_start(battle)
      end
      alias_method :p2p_bt_command, :pbCommandMenu
      def pbCommandMenu(index)
        P2PBattleTest.command_menu(self, index) { p2p_bt_command(index) }
      end
      alias_method :p2p_bt_fight, :pbFightMenu
      def pbFightMenu(index)
        P2PBattleTest.fight_menu(self, index) { p2p_bt_fight(index) }
      end
      alias_method :p2p_bt_switch, :pbSwitch
      def pbSwitch(index, lax, cancancel)
        P2PBattleTest.switch_menu(self, index, lax, cancancel) { p2p_bt_switch(index, lax, cancancel) }
      end
      alias_method :p2p_bt_commands, :pbShowCommands
      def pbShowCommands(msg, commands, default)
        P2PBattleTest.show_commands(self, msg, commands) { p2p_bt_commands(msg, commands, default) }
      end
    end
    ::P2PLinkBattle.class_eval do
      alias_method :p2p_bt_start, :pbStartBattle
      def pbStartBattle(*args)
        $p2p_bt_in_battle = true
        begin
          p2p_bt_start(*args)
        ensure
          $p2p_bt_in_battle = false
        end
      end
    end
    # Pausa simulada: el combate ve la conexion "reconectando".
    P2P::BattleLink.class_eval do
      alias_method :p2p_bt_connection, :connection
      def connection
        pause = $p2p_fake_pause
        t = Time.now.to_f
        return :paused if pause && t >= pause[0] && t < pause[1]
        p2p_bt_connection
      end
    end
    class << Kernel
      alias_method :p2p_bt_confirm, :pbConfirmMessage
      def pbConfirmMessage(message, *rest)
        if message.to_s.include?("te reta")
          P2PBattleTest.log("acepta: #{message}")
          return true
        end
        p2p_bt_confirm(message, *rest)
      end
    end
    class << Input
      alias_method :p2p_bt_update, :update
      alias_method :p2p_bt_trigger?, :trigger?
      alias_method :p2p_bt_repeat?, :repeat?
      def update(*args)
        p2p_bt_update(*args)
        P2PBattleTest.tick
      end
      def trigger?(key)
        return true if P2PBattleTest.key == key
        p2p_bt_trigger?(key)
      end
      def repeat?(key)
        return true if P2PBattleTest.key == key
        p2p_bt_repeat?(key)
      end
    end
    log("instalado (#{cfg['role']})")
  end
end

# Se engancha a Graphics.update: la primera llamada con los scripts del juego
# y el loader de PokePeer ya instalados (P2P::BattleGame con P2PLinkBattle).
class << Graphics
  alias_method :p2p_bt_gu, :update
  def update(*args)
    result = p2p_bt_gu(*args)
    if !$p2p_bt_hooked && defined?(Scene_Intro) && defined?(Scene_Map) &&
       defined?(PokeBattle_Scene) && defined?(P2P::BattleHud) &&
       defined?(P2P::BattleGame) && P2P::BattleGame.installed?
      $p2p_bt_hooked = true
      begin
        P2PBattleTest.install
      rescue Exception => error
        P2PBattleTest.log("install ERROR #{error.class}: #{error.message}")
      end
    end
    result
  end
end
