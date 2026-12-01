# PokePeer Online - prueba del intercambio DENTRO del juego (solo pruebas).
# NO forma parte del kit. Se usa con dos COPIAS del juego en analysis\ con
# otro Title en Game.ini (asi guardan en "Saved Games\<Title>" y nunca tocan
# la partida del jugador):
#   mkxp.json: "preloadScript": ["P2P/p2p_preload.rb", "ingame_trade_test.rb"]
#   autotest.cfg (junto a Game.exe), por ejemplo:
#     role=host        (o guest)
#     name=Ana         (el invitado cambia nombre, ID y personalID de su copia
#                       de la partida para que los Pokemon no sean clones)
#     slot=0           (hueco del equipo que ofrece)
#     port=45700       (sala LAN en 127.0.0.1)
#     drop=            (opcional: "prepared" corta la conexion del invitado
#                       nada mas mandar PREPARADO, para probar el pendiente)
# Que hace: carga la partida sin pasar por el titulo, comprueba el codec con
# TODOS los Pokemon de la partida (equipo y PC), conecta por LAN, abre el
# flujo real de Intercambiar (Flow + GameAdapter + GameUi) con eleccion y
# aceptacion automaticas, pulsa C sola en la animacion y deja todo en
# P2P\autotest.log. Las capturas las toma tools\ingame_shots.ps1 desde fuera.
module P2PAutoTest
  def self.cfg
    return @cfg if @cfg
    @cfg = {}
    if File.exist?("autotest.cfg")
      File.readlines("autotest.cfg").each do |line|
        key, value = line.strip.split("=", 2)
        @cfg[key] = value.to_s if key && !key.empty?
      end
    end
    @cfg
  end

  def self.log(message)
    Dir.mkdir("P2P") unless File.directory?("P2P")
    File.open("P2P/autotest.log", "a") do |file|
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

  # Ventana con texto durante unos frames (para que salga en las capturas).
  def self.show(text, count = 90)
    window = Window_UnformattedTextPokemon.newWithSize(text.to_s, 0, Graphics.height - 160,
                                                     Graphics.width, 160)
    window.z = 99999
    frames(count)
    window.dispose
  end

  # Carga Game.rxdata sin pantalla de titulo (como 142 - PScreen_Load.rb).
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
    personalize
    $scene = Scene_Map.new
    log("partida cargada: #{$Trainer.name} ID #{$Trainer.id} mapa #{$game_map.map_id} " +
        "equipo #{$Trainer.party.map { |p| P2P::PokemonCodec.species_label(p) }.join(', ')}")
    true
  end

  # El invitado usa la misma partida de prueba: se renombra y se cambian los
  # personalID para que sus Pokemon no tengan la misma identidad.
  def self.personalize
    name = cfg["name"]
    return if name.nil? || name.empty? || $Trainer.name == name
    old = $Trainer.name
    $Trainer.name = name
    $Trainer.id = ($Trainer.id ^ 0x5A5A1234) & 0xFFFFFFFF
    $Trainer.party.each do |p|
      next unless p.ot == old
      p.ot = name
      p.trainerID = $Trainer.id
      p.personalID = (p.personalID ^ 0x13572468) & 0xFFFFFFFF
      p.calcStats
    end
    log("copia personalizada: #{old} -> #{name} (ID #{$Trainer.id})")
  end

  # El codec con todos los Pokemon reales de la partida.
  def self.codec_check
    ok = 0
    bad = []
    all = $Trainer.party.compact.map { |p| ["equipo", p] }
    if $PokemonStorage
      $PokemonStorage.maxBoxes.times do |b|
        $PokemonStorage.maxPokemon(b).times do |i|
          p = $PokemonStorage[b, i]
          all << ["caja #{b + 1}", p] if p
        end
      end
    end
    sizes = []
    all.each do |where, p|
      begin
        blob = P2P::PokemonCodec.check(p)
        sizes << blob.size
        ok += 1
      rescue Exception => error
        bad << "#{where} #{P2P::PokemonCodec.species_label(p)}: #{error.class}: #{error.message}"
      end
    end
    log("codec: #{ok}/#{all.size} Pokemon reales de ida y vuelta sin perder campos" +
        (sizes.empty? ? "" : " (#{sizes.min}-#{sizes.max} B)"))
    bad.each { |line| log("codec FALLO #{line}") }
    ivars = {}
    all.each { |where, p| p.instance_variables.each { |v| ivars[v.to_s] = true } }
    log("variables vistas en la partida: #{ivars.keys.sort.join(' ')}")
  end

  def self.connect
    runtime = P2P::Runtime.instance
    port = (cfg["port"] || "45700").to_i
    if cfg["role"] == "host"
      runtime.host(port)
      log("sala LAN en #{port}")
    end
    start = Time.now.to_f
    last = 0
    loop do
      frames(1)
      session = runtime.session
      return true if session && session.connected?
      if cfg["role"] != "host" && Time.now.to_f - last > 3
        last = Time.now.to_f
        runtime.join("127.0.0.1:#{port}")
      end
      if Time.now.to_f - start > 90
        log("sin conexion en 90 s: #{runtime.last_error}")
        return false
      end
    end
  end

  # Pantallas reales salvo elegir y aceptar, que son automaticos.
  class AutoUi < P2P::Trade::GameUi
    def message(text)
      P2PAutoTest.log("mensaje: #{text}")
      P2PAutoTest.show(text, 100)
    end

    def choose_pokemon(party, problem)
      slot = (P2PAutoTest.cfg["slot"] || "0").to_i
      P2PAutoTest.log("elige el hueco #{slot}: #{P2P::PokemonCodec.species_label(party[slot])} " +
                      "(problema: #{problem.call(slot).inspect})")
      slot
    end

    def review(remote, local, peer_name)
      text = "#{peer_name} ofrece:\n#{P2P::Trade.describe(remote)}"
      P2PAutoTest.log("revision: #{text.gsub("\n", ' | ')}")
      P2PAutoTest.show(text, 150)
      :accept
    end

    def wait(text, opts = {})
      P2PAutoTest.log("espera: #{text.gsub("\n", ' ')}")
      if P2PAutoTest.cfg["drop"] == "prepared" && text.include?("No cierres")
        P2PAutoTest.log("PRUEBA: se corta la conexion tras PREPARADO")
        P2P::Runtime.instance.leave
      end
      super
    end

    def animation(given, received, peer_name)
      P2PAutoTest.log("animacion: #{P2P::PokemonCodec.species_label(given)} -> " +
                      "#{P2P::PokemonCodec.species_label(received)}")
      $p2p_auto_press = true
      begin
        super
      ensure
        $p2p_auto_press = false
      end
    end
  end

  def self.run
    log("=== prueba #{cfg.inspect} PokePeer #{P2P::MOD_VERSION}")
    codec_check
    return unless connect
    session = P2P::Runtime.instance.session
    log("conectado con #{session.peer['name']} (ID #{session.peer['trainer_id']})")
    frames(40)
    before = $Trainer.party.map { |p| P2P::PokemonCodec.species_label(p) }
    result = P2P::Trade::Flow.new(P2P::Runtime.instance, AutoUi.new,
                                  P2P::Trade::GameAdapter.new).run
    log("RESULTADO: #{result}")
    log("equipo antes: #{before.join(', ')}")
    log("equipo despues: " + $Trainer.party.map { |p|
      "#{P2P::PokemonCodec.species_label(p)} EO #{p.ot}/#{p.publicID} modo #{p.obtainMode}"
    }.join(", "))
    log("diarios pendientes: #{P2P::Trade.journal.pending.map { |e| "#{e['trade']}=#{e['state']}" }.inspect}")
    log("copias: #{Dir['P2P/copias/*'].map { |f| File.basename(f) }.inspect}")
    log("partida: #{RTP.getSaveFileName('Game.rxdata')} #{File.size(RTP.getSaveFileName('Game.rxdata'))} B " +
        "#{File.mtime(RTP.getSaveFileName('Game.rxdata'))}")
    show("PRUEBA TERMINADA: #{result}", 200)
    # Segunda fase opcional: tras un corte, volver a conectar y reconciliar
    # desde el menu Online (menu_tick), como haria el jugador.
    if cfg["drop"] == "prepared" || cfg["reconnect"] == "1"
      frames(200)
      log("reconectando para reconciliar")
      return unless connect
      40.times do
        frames(5)
        P2P::Trade.menu_tick(P2P::Runtime.instance, P2P::Trade::GameAdapter.new,
                             proc { |text| log("menu: #{text}"); show(text, 120) })
      end
      log("tras reconciliar: " + $Trainer.party.map { |p| P2P::PokemonCodec.species_label(p) }.join(", "))
      log("diarios pendientes: #{P2P::Trade.journal.pending.size}")
    end
  rescue Exception => error
    log("ERROR #{error.class}: #{error.message} | #{(error.backtrace || []).first(8).join(' | ')}")
  end

  def self.install
    return if @installed
    @installed = true
    Scene_Intro.class_eval do
      alias_method :p2p_autotest_main, :main
      def main
        return if P2PAutoTest.load_save
        p2p_autotest_main
      rescue Exception => error
        P2PAutoTest.log("carga ERROR #{error.class}: #{error.message}")
        p2p_autotest_main
      end
    end
    Scene_Map.class_eval do
      alias_method :p2p_autotest_update, :update
      def update
        p2p_autotest_update
        @p2p_autotest = (@p2p_autotest || 0) + 1
        if @p2p_autotest == 60 && !$p2p_autotest_done
          $p2p_autotest_done = true
          P2PAutoTest.run
        end
      end
    end
    # C automatica cada 15 frames mientras dura la animacion de intercambio.
    class << Input
      alias_method :p2p_autotest_trigger?, :trigger?
      def trigger?(key)
        if $p2p_auto_press && key == Input::C && Graphics.frame_count % 15 == 0
          return true
        end
        p2p_autotest_trigger?(key)
      end
    end
    log("instalado")
  end
end

# Se engancha a Graphics.update: la primera llamada con los scripts del
# juego ya cargados es la de mainFunctionDebug (255 - Main.rb), antes de
# crear la pantalla de titulo.
class << Graphics
  alias_method :p2p_autotest_gu, :update
  def update(*args)
    if !$p2p_autotest_hooked && defined?(Scene_Intro) && defined?(Scene_Map) &&
       (Object.private_method_defined?(:mainFunctionDebug) ||
        Object.method_defined?(:mainFunctionDebug)) &&
       defined?(P2P::Trade::GameUi)
      $p2p_autotest_hooked = true
      P2PAutoTest.install
    end
    p2p_autotest_gu(*args)
  end
end
