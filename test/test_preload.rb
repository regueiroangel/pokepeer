# Pruebas del contrato de carga diferida (p2p_preload.rb + p2p_loader.rb).
#
# Las clases de juego FALSAS se definen en un SUBPROCESO aislado: test_menu_api.rb
# instala sus propios stubs globales en el proceso principal y no queremos
# contaminarlos ni contaminarlos con una instalacion diferida.
require "rbconfig"
require "fileutils"

class TestPreload < TinyTest::Case
  ROOT = $P2P_ROOT
  SRC = File.join(ROOT, "src")

  def setup
    # Copiamos las fuentes a un temporal: asi $p2p_dir (calculado por el
    # preload a partir de su propia carpeta) y cualquier p2p.log quedan fuera
    # del checkout y se borran en teardown.
    @tmp = File.join(ENV["TMPDIR"] || "/tmp", "p2p_preload_#{Process.pid}_#{object_id}")
    FileUtils.rm_rf(@tmp)
    # En el juego TODOS los .rb viven juntos en la carpeta P2P/ (dist/P2P),
    # y el preload calcula $p2p_dir = dirname(__FILE__). Reproducimos eso.
    @p2p = File.join(@tmp, "P2P")
    FileUtils.mkdir_p(@p2p)
    ["p2p_loader.rb", "p2p_preload.rb"].each do |name|
      source = File.join(SRC, name)
      FileUtils.cp(source, @p2p) if File.exist?(source)
    end
    Dir[File.join(SRC, "p2p", "*.rb")].each do |source|
      FileUtils.cp(source, @p2p)
    end
    @script = File.join(@tmp, "preload_probe.rb")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
    # Red de seguridad: si una implementacion escribe en la carpeta real.
    real_log = File.join(SRC, "p2p", "p2p.log")
    File.delete(real_log) if File.exist?(real_log)
  end

  # Ejecuta el subproceso con el MISMO ejecutable que la suite y devuelve
  # [codigo_de_salida, salida_combinada].
  def probe(mode)
    File.open(@script, "w") { |file| file.write(probe_source(mode)) }
    # P2P_PROBE_RUBY permite ejecutar el subproceso con Ruby 1.8.7 real.
    interprete = ENV["P2P_PROBE_RUBY"].to_s
    interprete = p2p_ruby_exe if interprete.empty?
    salida = `#{interprete.inspect} #{@script.inspect} 2>&1`
    [$?.exitstatus, salida]
  end

  def probe_source(mode)
    prefijo = "ROOT = #{@tmp.inspect}\nMODE = #{mode.inspect}\n"
    prefijo + <<-'RUBY'
$stdout.sync = true
Dir.chdir(ROOT)

def check(condition, message)
  raise message unless condition
end

def check_equal(expected, actual, message)
  raise "#{message} (esperado #{expected.inspect}, obtenido #{actual.inspect})" unless expected == actual
end

begin
  # Stubs con las firmas reales. OJO: todavia NO existen Scene_Map ni Window_*.
  module Graphics
    class << self
      attr_accessor :updates
      def width; 640; end
      def height; 360; end
      def update; @updates = (@updates || 0) + 1; end
    end
  end

  module Input
    C = 13
    B = 12
    F7 = 27
    class << self
      attr_accessor :triggers
      def trigger?(button); (@triggers || []).include?(button); end
      def update; end
    end
  end

  # 054 - TextEntry.rb:816 (firma real de Kernel).
  # 053 - Messages.rb:996 Kernel.pbMessage(message,commands=nil,cmdIfCancel=0,...)
  module Kernel
    class << self
      attr_accessor :ultimas_opciones, :eleccion, :mensajes
    end
    def self.pbMessageFreeText(message, currenttext, passwordbox, maxlength, width = 240, &block)
      "127.0.0.1:45690"
    end
    def self.pbMessage(message, commands = nil, cmdIfCancel = 0, skin = nil, defaultCmd = 0, &block)
      (@mensajes ||= []) << message.to_s
      @ultimas_opciones = commands ? commands.dup : nil
      return 0 unless commands
      return eleccion ? eleccion.call(commands) : 0
    end
  end

  # Perfil de Pokemon Anil (Essentials v21): las constantes del juego ya
  # existen cuando el loader instala.
  if MODE == "anil"
    module Essentials; VERSION = "21.1"; end
    module GameData; end
    module Settings; GAME_VERSION = "4.14"; end
  end

  Object.send(:remove_const, :Graphics) if MODE == "sin_graphics"

  # La entrada de mkxp.json no debe lanzar excepcion sin clases de juego.
  load File.join(ROOT, "P2P/p2p_preload.rb")

  check(defined?(P2P::Loader), "P2P::Loader no definido tras cargar p2p_preload.rb")
  check(P2P::Loader.respond_to?(:installed?), "P2P::Loader no responde a installed?")
  check(!P2P::Loader.installed?, "installed? deberia ser falso sin las clases del juego")

  # A/B cerrada (issue #9): el preload.rb del juego (fix de Zlib) debe quedar
  # dormido. Si el loader lo cargara, ese archivo falso dejaria una senal.
  if MODE == "preload_dormido"
    check(!File.exist?(File.join(ROOT, "preload_juego_activado.txt")),
          "el loader cargo el preload.rb dormido del juego")
    Graphics.update
    check(!File.exist?(File.join(ROOT, "preload_juego_activado.txt")),
          "el loader activo el preload.rb del juego al bompear un frame")
    puts "OK preload_dormido"
    exit 0
  end

  if MODE == "sin_graphics"
    puts "OK sin_graphics"
    exit 0
  end

  # Via alternativa: el loader se inyecta en Scripts.rxdata y se ejecuta
  # DESPUES de que el juego haya definido sus clases. Debe instalar al momento.
  if MODE == "inyeccion"
    class Scene_Map
      def update; end
    end
    class Interpreter
      def command_101; true; end
    end
    class Window_CommandPokemon
      def initialize(commands, width = nil); end
      def update; end
      def dispose; end
    end
    class Window_UnformattedTextPokemon
      attr_accessor :x, :y, :width
      def initialize(text = ""); @text = text; end
      def text=(value); @text = value; end
      def update; end
      def dispose; end
    end
    load File.join(ROOT, "P2P/p2p_loader.rb")
    check(P2P::Loader.installed?, "la via de inyeccion no instalo al momento")
    check(defined?(P2POnlineMenu), "la via de inyeccion no definio P2POnlineMenu")
    check(Interpreter.method_defined?(:p2p_command_101_without_online),
          "la via de inyeccion no parcheo Interpreter#command_101")
    cuenta = [0]
    falso = Object.new
    falso.instance_variable_set(:@cuenta, cuenta)
    def falso.update; @cuenta[0] += 1; end
    P2P::Runtime.instance_variable_set(:@instance, falso)
    2.times { Graphics.update }
    check_equal(2, cuenta[0], "en modo inyeccion Graphics.update no bombea la sesion")
    puts "OK inyeccion"
    exit 0
  end

  # Reproduce lo que hacen los scripts reales DESPUES del preload:
  #   062 - Transitions.rb:11  alias update_KGC_SpecialTransition update
  #   229 - TurboNuevo.rb:40   alias fast_forward_update update
  #   229 - TurboNuevo.rb:54   def update (wrapper que llama al alias)
  # Si el loader restaurase Graphics.update al instalar, se cargaria el
  # wrapper del turbo y este contador dejaria de subir.
  if MODE == "deferred_turbo"
    module Graphics
      class << Graphics
        alias update_KGC_SpecialTransition update
      end
    end
    module Graphics
      class << Graphics
        alias fast_forward_update update
      end

      def self.update
        fast_forward_update
        $turbo_calls = ($turbo_calls || 0) + 1
      end
    end
  end

  # Ahora si aparecen las clases del juego (falsas, solo para el contrato).
  # RPG::EventCommand de RGSS1.
  class FakeCommand
    attr_accessor :code, :indent, :parameters
    def initialize(code, indent, parameters)
      @code = code; @indent = indent; @parameters = parameters
    end
  end

  # Interpreter con el command_101 de Essentials reducido
  # (053 - Messages.rb:565-648): absorbe el Show Choices y guarda la rama.
  class Interpreter
    attr_reader :branch
    def setup(list, event_id, map_id = nil)
      @list = list; @event_id = event_id; @map_id = map_id; @index = 0; @branch = {}
    end
    def running?; !@list.nil?; end
    def command_101
      message = @list[@index].parameters[0]
      commands = nil
      if @list[@index + 1].code == 102
        commands = @list[@index + 1].parameters
        @index += 1
      end
      if commands
        cmdlist = []
        commands[0].each { |cmd| cmdlist.push(cmd) }
        @branch[@list[@index].indent] = Kernel.pbMessage(message, cmdlist, commands[1])
      else
        Kernel.pbMessage(message, nil)
      end
      true
    end
    # Final del evento (039 - Interpreter.rb:506 command_end).
    def command_end; @list = nil; end
  end

  class FakeEvent
    attr_reader :character_name
    def initialize(name); @character_name = name; end
  end
  class FakeMap
    attr_accessor :map_id, :events, :name
  end

  class Scene_Map
    class << self
      attr_accessor :updates
    end
    def update
      self.class.updates = (self.class.updates || 0) + 1
    end
  end
  Scene_Map.updates = 0

  class Window_CommandPokemon
    attr_accessor :x, :y, :index, :width
    attr_reader :commands
    def initialize(commands, width = nil)
      @commands = commands
      @width = width
      @index = 0
    end
    # Como el real (getAutoDims): 32 por comando mas el marco.
    def height
      @commands.size * 32 + 32
    end
    def update; end
    def dispose; end
  end

  class Window_UnformattedTextPokemon
    attr_accessor :x, :y, :width
    attr_reader :text
    def initialize(text = "")
      @text = text
    end
    def text=(value); @text = value; end
    def update; end
    def dispose; end
  end

  check(!P2P::Loader.installed?, "no deberia instalarse solo al definir las clases")

  Graphics.update
  check(P2P::Loader.installed?, "deberia instalarse tras Graphics.update")
  check(defined?(P2POnlineMenu), "P2POnlineMenu no definido tras instalar")
  if MODE == "deferred_turbo"
    check_equal(1, $turbo_calls, "el wrapper del turbo no se llamo en el primer frame")
  end

  scene = Scene_Map.new
  antes = Scene_Map.updates
  scene.update
  check_equal(antes + 1, Scene_Map.updates, "el update original de Scene_Map no se llama")

  if MODE == "anil"
    check(P2P::Game.modern?, "el loader no detecto Pokemon Anil")
    check_equal("4.14", P2P::Runtime.instance.identity["game"], "version del handshake")
    check(!Interpreter.method_defined?(:p2p_command_101_without_online),
          "en Anil no se debe parchear la recepcionista")
    check(P2P::Loader.debug_key_enabled?, "F7 debe estar habilitado sin $DEBUG en Anil")
    $scene = scene
    Input.triggers = [Input::F7]
    scene.update
    check($scene.is_a?(P2POnlineMenu), "F7 no abrio el menu en Anil")
    puts "OK anil"
    exit 0
  end

  # F7 ya no es el acceso normal: sin $DEBUG no abre nada.
  check(Interpreter.method_defined?(:p2p_command_101_without_online),
        "install no parcheo Interpreter#command_101")
  $scene = scene
  Input.triggers = [Input::F7]
  scene.update
  check($scene.equal?(scene), "F7 abrio el menu sin $DEBUG")

  # Acceso normal: hablar con la recepcionista (campesinaw) de un Centro.
  opciones = ["Recordar movimiento", "Niveles de los lideres", "Exportar equipo"]
  lista = [FakeCommand.new(101, 0, ["Hola, Aspirante! Que necesitas?"]),
           FakeCommand.new(102, 0, [opciones, 0]),
           FakeCommand.new(404, 0, []),
           FakeCommand.new(0, 0, [])]
  $game_map = FakeMap.new
  $game_map.map_id = 10
  $game_map.name = "Centro Pokemon"
  $game_map.events = { 8 => FakeEvent.new("campesinaw"), 4 => FakeEvent.new("enfermera2") }
  Input.triggers = []

  # Otra NPC del Centro: sin Online, sin menu.
  Kernel.eleccion = proc { |cmds| 0 }
  interprete = Interpreter.new
  interprete.setup(lista, 4, 10)
  interprete.command_101
  check_equal(opciones, Kernel.ultimas_opciones, "otra NPC mostro Online")
  interprete.command_end
  scene.update
  check($scene.equal?(scene), "otra NPC abrio el menu")

  # La recepcionista eligiendo una de sus opciones: el evento sigue igual.
  interprete.setup(lista, 8, 10)
  interprete.command_101
  check_equal(opciones + ["Online"], Kernel.ultimas_opciones, "la recepcionista no mostro Online")
  check_equal(0, interprete.branch[0], "su opcion 0 debe seguir llegando al When 0")
  interprete.command_end
  scene.update
  check($scene.equal?(scene), "una opcion original abrio el menu")

  # Eligiendo Online: el menu se abre en Scene_Map#update cuando el evento
  # ha terminado, no dentro de command_101.
  $evento = true
  def pbMapInterpreterRunning?; $evento; end
  Kernel.eleccion = proc { |cmds| cmds.index("Online") }
  interprete.setup(lista, 8, 10)
  interprete.command_101
  check($scene.equal?(scene), "el menu se abrio dentro del evento")
  check_equal(opciones, lista[1].parameters[0], "las opciones del evento no se restauraron")
  scene.update
  check($scene.equal?(scene), "el menu se abrio con el evento aun en curso")
  $evento = false
  interprete.command_end
  scene.update
  check($scene.is_a?(P2POnlineMenu), "elegir Online no abrio el menu")
  check($scene.previous.equal?(scene), "el menu debe volver al mapa al salir")
  # Salir con B: queda en el log que sigue abierto (antes no quedaba nada).
  menu = $scene
  Input.triggers = [Input::B]
  menu.update
  Input.triggers = []
  check($scene.equal?(scene), "B no volvio al mapa")
  log = File.read(File.join(ROOT, "P2P", "p2p.log"))
  check(log.include?("al salir sigue en segundo plano: nada abierto"),
        "salir del menu no registro el estado de los enlaces")
  $scene = scene
  scene.update
  check($scene.equal?(scene), "el pedido de la recepcionista se reutilizo dos veces")
  log = File.read(File.join(ROOT, "P2P", "p2p.log"))
  check(log.include?("recepcionista: Online elegido"), "falta el log de la eleccion")
  check(log.include?("menu Online abierto desde la recepcionista"), "falta el log de apertura")

  # Respaldo sin recepcionista: con el interruptor 759 ("NPCS desaparecidos")
  # el Tablon de Misiones del Centro pregunta si abrir el menu Online.
  def Kernel.pbConfirmMessage(message); Kernel.pbMessage(message, ["Si", "No"], 2) == 0; end
  tablon = [FakeCommand.new(101, 0, ["En este <b>Tabl\303\263n de Misiones</b> encontraras encargos."]),
            FakeCommand.new(117, 0, [51]),
            FakeCommand.new(0, 0, [])]
  $game_switches = []
  $scene = scene
  Kernel.eleccion = proc { |cmds| 0 }
  interprete.setup(tablon, 15, 10)
  interprete.command_101
  check_equal(nil, Kernel.ultimas_opciones, "sin el interruptor 759 el tablon no debe preguntar")
  check_equal(0, interprete.instance_variable_get(:@index), "sin el 759 el evento debe seguir igual")
  $game_switches[759] = true
  interprete.setup(tablon, 15, 10)
  interprete.command_101
  check_equal(["Si", "No"], Kernel.ultimas_opciones, "con el 759 el tablon no pregunto")
  check_equal(1, interprete.instance_variable_get(:@index), "no se salto la lista de encargos")
  interprete.command_end
  scene.update
  check($scene.is_a?(P2POnlineMenu), "el tablon de misiones no abrio el menu")
  log = File.read(File.join(ROOT, "P2P", "p2p.log"))
  check(log.include?("tablon de misiones: Online elegido"), "falta el log del tablon")
  check(log.include?("menu Online abierto desde el tablon de misiones"), "falta el log de apertura del tablon")
  $game_switches[759] = false
  $scene = scene

  # Con $DEBUG, F7 sigue abriendo el menu (pruebas).
  $DEBUG = true
  Input.triggers = [Input::F7]
  scene.update
  check($scene.is_a?(P2POnlineMenu), "$scene deberia ser P2POnlineMenu al pulsar F7 con $DEBUG")

  # Idempotencia: dos Graphics.update seguidos no duplican el parche.
  $scene = scene
  Input.triggers = []
  antes = Scene_Map.updates
  Graphics.update
  Graphics.update
  scene.update
  check_equal(antes + 1, Scene_Map.updates, "Graphics.update duplico el parche de Scene_Map#update")
  if MODE == "deferred_turbo"
    check_equal(3, $turbo_calls, "el wrapper del turbo se perdio al instalar")
  end

  # La sesion se bombea desde Graphics.update (todos los bucles del juego
  # pasan por ahi), no desde Scene_Map#update: si no, un dialogo o el menu
  # de pausa de mas de 4 s cortaban la sesion por timeout en el otro lado.
  cuenta = [0]
  falso = Object.new
  falso.instance_variable_set(:@cuenta, cuenta)
  def falso.update; @cuenta[0] += 1; end
  def falso.status; ""; end
  P2P::Runtime.instance_variable_set(:@instance, falso)
  3.times { Graphics.update }
  check_equal(3, cuenta[0], "Graphics.update no bombea la sesion")
  $scene = scene
  Input.triggers = []
  scene.update
  check_equal(3, cuenta[0], "Scene_Map#update tambien bombea (doble bombeo)")

  # Guardas (F7 con $DEBUG y recepcionista): mismas condiciones que el
  # menu de pausa del juego.
  class FakeTemp
    attr_accessor :message_window_showing, :player_transferring,
                  :transition_processing, :to_title
  end
  $game_temp = FakeTemp.new
  $game_temp.message_window_showing = true
  $scene = scene
  Input.triggers = [Input::F7]
  scene.update
  check($scene.equal?(scene), "F7 abrio el menu con un mensaje abierto")
  $game_temp.message_window_showing = false
  $evento = true
  def pbMapInterpreterRunning?; $evento; end
  scene.update
  check($scene.equal?(scene), "F7 abrio el menu con un evento en curso")
  $evento = false
  scene.update
  primero = $scene
  check(primero.is_a?(P2POnlineMenu), "F7 no abrio el menu en estado seguro")
  # Doble disparo: otro Scene_Map#update con F7 en el mismo frame.
  scene.update
  check($scene.equal?(primero), "un segundo update con F7 creo otro menu")
  $DEBUG = false

  # La recepcionista tambien respeta las guardas transitorias y reintenta;
  # menu_disabled no la bloquea (es el boton de menu del juego).
  class FakeSystem
    attr_accessor :menu_disabled
  end
  $game_system = FakeSystem.new
  $game_system.menu_disabled = true
  $scene = scene
  Input.triggers = []
  $game_temp.message_window_showing = true
  P2P::Loader.request_menu("recepcionista")
  scene.update
  check($scene.equal?(scene), "la recepcionista abrio el menu con un mensaje abierto")
  $game_temp.message_window_showing = false
  scene.update
  check($scene.is_a?(P2POnlineMenu), "menu_disabled bloqueo el menu pedido a la recepcionista")
  # Un pedido que nunca puede abrirse caduca y no se queda colgado.
  $scene = scene
  $evento = true
  P2P::Loader.request_menu("recepcionista")
  (P2P::Loader::PENDING_FRAMES + 1).times { scene.update }
  check(!P2P::Loader.menu_pending?, "el pedido no caduco")
  check(Kernel.mensajes.last.to_s.include?("No se pudo abrir el menu Online (hay un evento en curso)"),
        "un pedido caducado no dijo nada en pantalla: #{Kernel.mensajes.inspect}")
  $evento = false
  scene.update
  check($scene.equal?(scene), "un pedido caducado abrio el menu")

  # Fallo 2: si crear la escena lanza, antes el rescue de Scene_Map#update
  # se lo tragaba y "Online" no hacia nada. Ahora se dice en pantalla.
  class P2POnlineMenu
    alias_method :p2p_test_initialize, :initialize
    def initialize(*args)
      raise ArgumentError, "ventana rota" if $romper_menu
      p2p_test_initialize(*args)
    end
  end
  $romper_menu = true
  Kernel.mensajes = []
  $scene = scene
  P2P::Loader.request_menu("la recepcionista")
  scene.update
  check($scene.equal?(scene), "con la escena rota no deberia cambiar $scene")
  check(!P2P::Loader.menu_pending?, "el pedido roto se quedo colgado")
  check(Kernel.mensajes.size == 1 && Kernel.mensajes[0].include?("No se pudo abrir el menu Online") &&
        Kernel.mensajes[0].include?("ventana rota"),
        "el fallo al crear el menu no se dijo en pantalla: #{Kernel.mensajes.inspect}")
  log = File.read(File.join(ROOT, "P2P", "p2p.log"))
  check(log.include?("menu Online NO creado: ArgumentError: ventana rota"), "falta el detalle en el log")
  # Y en cuanto se arregla, la siguiente vez abre.
  $romper_menu = false
  P2P::Loader.request_menu("la recepcionista")
  scene.update
  check($scene.is_a?(P2POnlineMenu), "tras un fallo el menu ya no se abre nunca")
  $scene = scene

  puts "OK #{MODE}"
  exit 0
rescue Exception => error
  raise if error.is_a?(SystemExit) # exit 0 es la señal de OK, no un fallo
  warn "FALLO #{MODE}: #{error.class}: #{error.message}"
  warn (error.backtrace || []).first(8).join("\n")
  exit 1
end
RUBY
  end

  def test_preload_instalacion_diferida_con_clases_de_juego_falsas
    estado, salida = probe("deferred")
    assert_equal(0, estado, "subproceso 'deferred' fallo:\n#{salida}")
    assert_include(salida, "OK deferred", salida)
  end

  # Regresion del juego real: 062 - Transitions.rb y 229 - TurboNuevo.rb
  # reenvuelven Graphics.update despues del preload. Instalar no debe
  # restaurar el metodo original ni cargarse esos wrappers.
  def test_preload_no_pierde_el_wrapper_del_turbo
    estado, salida = probe("deferred_turbo")
    assert_equal(0, estado, "subproceso 'deferred_turbo' fallo:\n#{salida}")
    assert_include(salida, "OK deferred_turbo", salida)
  end

  # La via alternativa (inyeccion en Scripts.rxdata) debe seguir funcionando:
  # al ejecutarse despues de los scripts del juego instala de inmediato.
  def test_inyeccion_instala_al_momento
    estado, salida = probe("inyeccion")
    assert_equal(0, estado, "subproceso 'inyeccion' fallo:\n#{salida}")
    assert_include(salida, "OK inyeccion", salida)
  end

  def test_preload_sin_Graphics_no_lanza_y_no_instala
    estado, salida = probe("sin_graphics")
    assert_equal(0, estado, "subproceso 'sin_graphics' fallo:\n#{salida}")
    assert_include(salida, "OK sin_graphics", salida)
  end

  # Regresion de la A/B del issue #9: con el preload.rb dormido del juego
  # junto a P2P, una ejecucion real dejo de escribir p2p.log y Game.exe
  # desaparecio. El loader no debe cargarlo ni ejecutarlo nunca.
  def test_loader_no_activa_el_preload_dormido_del_juego
    File.open(File.join(@tmp, "preload.rb"), "w") do |file|
      file.write("File.open(File.join(File.dirname(__FILE__), " +
                 "'preload_juego_activado.txt'), 'w') { |f| f.puts 'activado' }\n")
    end
    estado, salida = probe("preload_dormido")
    assert_equal(0, estado, "subproceso 'preload_dormido' fallo:\n#{salida}")
    assert_include(salida, "OK preload_dormido", salida)
    assert(!File.exist?(File.join(@tmp, "preload_juego_activado.txt")),
           "el loader cargo el preload.rb dormido del juego")
  end

  # Variante segura documentada: una sola entrada, la de P2P. Ningun archivo
  # de arranque debe mencionar el preload.rb del juego (ni en la lista de
  # archivos que carga el loader). \\b evita confundirlo con p2p_preload.rb.
  def test_documentacion_de_arranque_solo_entrada_p2p
    preload = File.read(File.join(ROOT, "src/p2p_preload.rb"))
    loader = File.read(File.join(ROOT, "src/p2p_loader.rb"))
    assert_include(preload, '"preloadScript": ["P2P/p2p_preload.rb"]',
                   "la entrada segura documentada debe ser solo P2P/p2p_preload.rb")
    [["src/p2p_preload.rb", preload], ["src/p2p_loader.rb", loader]].each do |nombre, texto|
      assert_nil(texto[/\bpreload\.rb\b/],
                 "#{nombre} menciona el preload.rb dormido del juego; la A/B cerrada dice no activarlo")
    end
  end

  # Pokemon Anil: sin recepcionista, F7 abre el menu y el handshake lleva 4.14.
  def test_preload_en_anil_abre_con_f7_y_no_toca_la_recepcionista
    estado, salida = probe("anil")
    assert_equal(0, estado, "subproceso 'anil' fallo:\n#{salida}")
    assert_include(salida, "OK anil", salida)
  end

  def test_loader_y_preload_sin_hilos_ni_apis_prohibidas
    prohibidas = /\bThread\b|require_relative|JSON\.|Marshal\.(load|dump)|\bsleep\b/
    ["src/p2p_loader.rb", "src/p2p_preload.rb"].each do |nombre|
      ruta = File.join(ROOT, nombre)
      assert(File.exist?(ruta), "falta #{nombre} (contrato del loader)")
      encontrado = File.read(ruta)[prohibidas]
      assert_nil(encontrado, "#{nombre} contiene la API prohibida #{encontrado.inspect}")
    end
  end
end
