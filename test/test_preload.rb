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
    interprete = RbConfig.ruby if interprete.empty?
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
  module Kernel
    def self.pbMessageFreeText(message, currenttext, passwordbox, maxlength, width = 240, &block)
      "127.0.0.1:45690"
    end
  end

  Object.send(:remove_const, :Graphics) if MODE == "sin_graphics"

  # La entrada de mkxp.json no debe lanzar excepcion sin clases de juego.
  load File.join(ROOT, "P2P/p2p_preload.rb")

  check(defined?(P2P::Loader), "P2P::Loader no definido tras cargar p2p_preload.rb")
  check(P2P::Loader.respond_to?(:installed?), "P2P::Loader no responde a installed?")
  check(!P2P::Loader.installed?, "installed? deberia ser falso sin las clases del juego")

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

  $scene = scene
  Input.triggers = [Input::F7]
  scene.update
  check($scene.is_a?(P2POnlineMenu), "$scene deberia ser P2POnlineMenu al pulsar F7")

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

  # Guardas de F7: mismas condiciones que el menu de pausa del juego.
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
