# PokePeer - capturas de la pantalla del menu Online DENTRO del juego (solo
# pruebas; NO forma parte del kit). Se usa con COPIAS del juego en analysis\
# (otro Title en Game.ini, para no tocar la partida del jugador):
#   mkxp.json: "preloadScript": ["P2P/p2p_preload.rb", "ingame_ui_shots.rb"]
#   ui_shots.cfg (junto a Game.exe, opcional):
#     role=solo   (solo menu y dialogos; por defecto)
#     role=host   (crea sala LAN en 127.0.0.1 y espera)
#     role=guest  (se une a 127.0.0.1:45690 por "Unirse por IP:puerto")
# Que hace: carga la partida sin titulo, pide el menu Online como la
# recepcionista (P2P::Loader.request_menu), pulsa teclas segun un guion y
# guarda capturas en P2P\shots\ con Graphics.snap_to_bitmap. Registro en
# P2P\ui_shots.log.
module P2PUiShots
  def self.cfg
    return @cfg if @cfg
    @cfg = {}
    if File.exist?("ui_shots.cfg")
      File.readlines("ui_shots.cfg").each do |line|
        key, value = line.strip.split("=", 2)
        @cfg[key] = value.to_s if key && !key.empty?
      end
    end
    @cfg
  end

  def self.role
    (cfg["role"] || "solo").to_s
  end

  def self.log(message)
    Dir.mkdir("P2P") unless File.directory?("P2P")
    File.open("P2P/ui_shots.log", "a") do |file|
      file.puts(Time.now.strftime("%H:%M:%S") + " " + message.to_s)
    end
  rescue Exception
  end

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
    if cfg["name"] && !cfg["name"].empty?
      $Trainer.name = cfg["name"]
      $Trainer.id = ($Trainer.id ^ 0x5A5A1234) & 0xFFFFFFFF
    end
    if cfg["player"] && $PokemonGlobal.respond_to?(:playerID=)
      $PokemonGlobal.playerID = cfg["player"].to_i
      $Trainer.trainertype = pbGetMetadata(0, MetadataPlayerA + cfg["player"].to_i)[0] rescue nil
    end
    $scene = Scene_Map.new
    log("partida cargada: #{$Trainer.name} mapa #{$game_map.map_id}")
    true
  end

  # --- guion: [frame, accion, dato] desde que se abre el menu -------------
  def self.script
    d = Input::DOWN
    u = Input::UP
    c = Input::C
    b = Input::B
    case role
    when "host"
      [[30, :shot, "h01_menu"], [40, :key, c], [70, :shot, "h02_conectar"],
       [80, :key, d], [86, :key, d], [100, :shot, "h03_conectar_lan"], [110, :key, c],
       [160, :shot, "h04_sala_abierta"], [400, :shot, "h05_conectado"],
       [460, :key, d], [480, :shot, "h06_intercambiar"], [500, :key, u],
       [520, :key, c], [560, :shot, "h07_niveles"], [570, :key, d], [590, :shot, "h08_nivel50"],
       [600, :key, c], [660, :shot, "h09_tras_reto"], [900, :quit]]
    when "guest"
      [[30, :shot, "g01_menu"], [40, :key, c], [70, :key, d], [76, :key, d], [82, :key, d],
       [100, :shot, "g02_ip"], [110, :key, c], [200, :shot, "g03_conectado"],
       [420, :shot, "g04_conectado2"], [700, :shot, "g05_final"], [900, :quit]]
    else
      [[2, :shot, "s00_entrada"], [8, :shot, "s01_entrada"], [40, :shot, "s02_menu"],
       [50, :key, d], [70, :shot, "s03_intercambiar"], [80, :key, d], [100, :shot, "s04_salir"],
       [110, :key, u], [116, :key, u], [130, :key, c], [165, :shot, "s05_conectar"],
       [170, :key, d], [176, :key, d], [190, :shot, "s06_conectar_lan"], [200, :key, c],
       [250, :shot, "s07_sala_lan"],
       [270, :notice, "Tu codigo de sala (ya esta copiado):\nABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789\n" +
                      "Mandaselo a tu amigo por chat. Despues pega aqui el codigo que te devuelva."],
       [300, :shot, "s08_codigo"], [310, :key, c], [340, :shot, "s09_tras_codigo"],
       [420, :shot, "s10_animado"], [430, :key, b], [470, :quit]]
    end
  end

  def self.start
    @t = 0
    @queue = script.dup
    @started = true
    log("guion #{role}: #{@queue.size} pasos")
  end

  def self.started?
    !!@started
  end

  # Se llama en cada Input.update: avanza el guion un frame.
  def self.tick
    return nil unless @started
    @t += 1
    key = nil
    while @queue.first && @queue.first[0] <= @t
      step = @queue.shift
      case step[1]
      when :key then key = step[2]
      when :shot then shot(step[2])
      when :notice then @pending_notice = step[2]
      when :quit
        log("fin del guion")
        P2P::Runtime.instance.leave rescue nil
        $scene = nil
        @started = false
      end
    end
    key
  end

  def self.take_notice
    n = @pending_notice
    @pending_notice = nil
    n
  end

  def self.shot(name)
    Dir.mkdir("P2P/shots") unless File.directory?("P2P/shots")
    bmp = Graphics.snap_to_bitmap
    bmp.to_file("P2P/shots/#{name}.png")
    bmp.dispose
    log("captura #{name}")
  rescue Exception => error
    log("captura #{name} FALLO #{error.class}: #{error.message}")
  end

  def self.install
    return if @installed
    @installed = true
    Scene_Intro.class_eval do
      alias_method :p2p_uishots_main, :main
      def main
        return if P2PUiShots.load_save
        p2p_uishots_main
      rescue Exception => error
        P2PUiShots.log("carga ERROR #{error.class}: #{error.message}")
        p2p_uishots_main
      end
    end
    Scene_Map.class_eval do
      alias_method :p2p_uishots_update, :update
      def update
        p2p_uishots_update
        @p2p_uishots = (@p2p_uishots || 0) + 1
        if @p2p_uishots == 40 && !$p2p_uishots_requested
          $p2p_uishots_requested = true
          P2P::Loader.request_menu("prueba de capturas")
        end
      end
    end
    P2POnlineMenu.class_eval do
      alias_method :p2p_uishots_init, :initialize
      def initialize(*args)
        p2p_uishots_init(*args)
        P2PUiShots.start unless P2PUiShots.started?
      end

      alias_method :p2p_uishots_upd, :update
      def update
        text = P2PUiShots.take_notice
        if text && view
          P2P::UI::Notice.run(text, proc { view.update(false) })
        end
        p2p_uishots_upd
      end
    end
    # El invitado escribe la IP sin teclado.
    if role == "guest"
      class << Kernel
        alias_method :p2p_uishots_free, :pbMessageFreeText
        def pbMessageFreeText(*args)
          P2PUiShots.log("caja de texto: #{args[0]} -> 127.0.0.1:45690")
          "127.0.0.1:45690"
        end
      end
    end
    class << Input
      alias_method :p2p_uishots_update, :update
      alias_method :p2p_uishots_trigger?, :trigger?
      alias_method :p2p_uishots_repeat?, :repeat?
      def update(*args)
        p2p_uishots_update(*args)
        $p2p_uishots_key = P2PUiShots.tick
      end
      def trigger?(key)
        return true if $p2p_uishots_key && key == $p2p_uishots_key
        p2p_uishots_trigger?(key)
      end
      def repeat?(key)
        return true if $p2p_uishots_key && key == $p2p_uishots_key
        p2p_uishots_repeat?(key)
      end
    end
    log("instalado (#{role})")
  end
end

class << Graphics
  alias_method :p2p_uishots_gu, :update
  # Primero el update de dentro (ahi el loader de PokePeer se instala y
  # define P2POnlineMenu); justo despues, en el mismo frame, el arnes: asi
  # llega antes de que empiece la pantalla de titulo.
  def update(*args)
    result = p2p_uishots_gu(*args)
    if !$p2p_uishots_hooked && defined?(Scene_Intro) && defined?(Scene_Map) &&
       defined?(P2POnlineMenu) && defined?(P2P::UI::MenuView)
      $p2p_uishots_hooked = true
      begin
        P2PUiShots.install
      rescue Exception => error
        P2PUiShots.log("install ERROR #{error.class}: #{error.message}")
      end
    end
    result
  end
end
