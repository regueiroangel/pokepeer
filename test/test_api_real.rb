# Verificacion de las APIs del juego contra los scripts REALES extraidos de
# Pokemon Z v2.18. No ejecuta RGSS: lee la linea exacta y comprueba el fragmento
# esperado (tolerante a espacios).
#
# Override: P2P_GAME_SCRIPTS=/ruta/a/scripts
ROOT = $P2P_ROOT
# Ruta relativa al checkout (work/pokepeer -> work/games/...), sin clavar el
# home de una maquina concreta. Override: P2P_GAME_SCRIPTS=/ruta/a/scripts
SCRIPTS_REALES = File.expand_path(
  File.join(ROOT, "..", "games", "pokemon-z", "analysis", "scripts"))

class TestApiReal < TinyTest::Case
  SCRIPTS = ENV["P2P_GAME_SCRIPTS"] || SCRIPTS_REALES
  ROOT = $P2P_ROOT

  def scripts_disponibles?
    return true if File.directory?(SCRIPTS)
    puts "  [SALTO] no existe #{SCRIPTS}; define P2P_GAME_SCRIPTS para ejecutar estas pruebas"
    false
  end

  # spec = "057 - Scene_Map.rb:100"; lee esa linea exacta (1-based).
  def assert_api_line(spec, fragmento, mensaje_extra = nil)
    nombre, numero = spec.split(":")
    ruta = File.join(SCRIPTS, nombre)
    assert(File.exist?(ruta), "falta el archivo #{ruta} (#{spec})")
    lineas = File.readlines(ruta)
    linea = lineas[numero.to_i - 1]
    assert(linea, "no existe la linea #{numero} de #{spec}")
    real = linea.gsub(/\s+/, "")
    esperado = fragmento.gsub(/\s+/, "")
    detalle = "#{spec}: se esperaba #{fragmento.inspect}, linea real: #{linea.strip.inspect}"
    detalle += " | #{mensaje_extra}" if mensaje_extra
    assert(real.include?(esperado), detalle)
  end

  # --- 255 - Main.rb: bucle raiz -------------------------------------------
  def test_255_Main_rb_75_Graphics_update
    return unless scripts_disponibles?
    assert_api_line("255 - Main.rb:75", "Graphics.update")
  end

  def test_255_Main_rb_82_scene_main
    return unless scripts_disponibles?
    assert_api_line("255 - Main.rb:82", "$scene.main")
  end

  # --- 057 - Scene_Map.rb: escena del mapa ---------------------------------
  def test_057_Scene_Map_rb_6_class_Scene_Map
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:6", "class Scene_Map")
  end

  def test_057_Scene_Map_rb_62_def_main
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:62", "def main")
  end

  def test_057_Scene_Map_rb_66_Graphics_update
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:66", "Graphics.update")
  end

  def test_057_Scene_Map_rb_67_Input_update
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:67", "Input.update")
  end

  def test_057_Scene_Map_rb_100_def_update
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:100", "def update")
  end

  def test_057_Scene_Map_rb_131_Input_trigger_C
    return unless scripts_disponibles?
    assert_api_line("057 - Scene_Map.rb:131", "Input.trigger?(Input::C)")
  end

  # --- 051 - SpriteWindow.rb: ventanas usadas por el menu ------------------
  def test_051_SpriteWindow_rb_3232_class_Window_CommandPokemon
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3232", "class Window_CommandPokemon")
  end

  def test_051_SpriteWindow_rb_3235_initialize_commands_width
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3235", "def initialize(commands,width=nil)")
  end

  def test_051_SpriteWindow_rb_3327_Graphics_width
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3327", "Graphics.width")
  end

  def test_174_Debug_rb_234_Graphics_height
    return unless scripts_disponibles?
    assert_api_line("174 - Debug.rb:234",
      "Viewport.new(0,0,Graphics.width,Graphics.height)")
  end

  def test_051_SpriteWindow_rb_3435_class_Window_UnformattedTextPokemon
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3435", "class Window_UnformattedTextPokemon")
  end

  def test_051_SpriteWindow_rb_3442_text_equal
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3442", "def text=")
  end

  def test_051_SpriteWindow_rb_3457_initialize_text
    return unless scripts_disponibles?
    assert_api_line("051 - SpriteWindow.rb:3457", "def initialize(text=\"\")")
  end

  # --- 169 - PSystem_Controls.rb: module Input y F7/F8 ---------------------
  def test_169_PSystem_Controls_rb_13_module_Input
    return unless scripts_disponibles?
    # "module Input" esta en la linea 13 (las lineas 10-12 estan vacias).
    assert_api_line("169 - PSystem_Controls.rb:13", "module Input")
  end

  def test_169_PSystem_Controls_rb_19_B_12
    return unless scripts_disponibles?
    assert_api_line("169 - PSystem_Controls.rb:19", "B=12")
  end

  def test_169_PSystem_Controls_rb_31_F7_27
    return unless scripts_disponibles?
    assert_api_line("169 - PSystem_Controls.rb:31", "F7=27")
  end

  def test_169_PSystem_Controls_rb_32_F8_28
    return unless scripts_disponibles?
    assert_api_line("169 - PSystem_Controls.rb:32", "F8=28")
  end

  # --- 062 y 229: el juego reenvuelve Graphics.update ----------------------
  # El hook diferido de PokePeer se instala en preload, antes de estos
  # scripts. Por eso NO se puede restaurar Graphics.update al instalar:
  # borraria el wrapper del turbo. Estas lineas son la evidencia real.
  def test_062_Transitions_rb_11_alias_update
    return unless scripts_disponibles?
    assert_api_line("062 - Transitions.rb:11", "alias update_KGC_SpecialTransition update")
  end

  def test_229_TurboNuevo_rb_40_alias_fast_forward_update
    return unless scripts_disponibles?
    assert_api_line("229 - TurboNuevo.rb:40", "alias fast_forward_update update")
  end

  def test_229_TurboNuevo_rb_54_redefine_update
    return unless scripts_disponibles?
    assert_api_line("229 - TurboNuevo.rb:54", "def update")
  end

  # --- 054 - TextEntry.rb: prompt de IP ------------------------------------
  def test_054_TextEntry_rb_816_pbMessageFreeText
    return unless scripts_disponibles?
    assert_api_line("054 - TextEntry.rb:816",
      "def Kernel.pbMessageFreeText(message,currenttext,passwordbox,maxlength,width=240,&block)")
  end

  # --- El codigo no debe usar APIs que NO existen en el juego ---------------
  def test_fuentes_sin_API_inexistentes_ni_prohibidas
    prohibidas = /Window_Base|Window_Command\.new|Input::F8|require_relative|JSON\.|Marshal\.(load|dump)|Thread\.new/
    archivos = Dir[File.join(ROOT, "src/p2p", "*.rb")]
    ["src/p2p_loader.rb", "src/p2p_preload.rb"].each do |nombre|
      ruta = File.join(ROOT, nombre)
      assert(File.exist?(ruta), "falta #{nombre} (contrato del loader)") if nombre.end_with?("p2p_preload.rb")
      archivos << ruta if File.exist?(ruta)
    end
    assert(archivos.length >= 6, "no se encontraron las fuentes para escanear")
    archivos.each do |ruta|
      encontrado = File.read(ruta)[prohibidas]
      assert_nil(encontrado, "#{ruta} usa la API inexistente/prohibida #{encontrado.inspect}")
    end
  end
end
