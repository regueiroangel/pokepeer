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

  # --- Combate link (battle.rb / battle_engine.rb) --------------------------
  # Lo que el lockstep sustituye o usa, con la linea exacta del juego.
  COMBATE = [
    ["085 - PokeBattle_Battle.rb:257", "def pbAbort"],
    ["085 - PokeBattle_Battle.rb:264", "def pbRandom(x)"],
    ["085 - PokeBattle_Battle.rb:265", "return rand(x)"],
    ["085 - PokeBattle_Battle.rb:268", "def pbAIRandom(x)"],
    ["085 - PokeBattle_Battle.rb:687", "def pbHasMegaRing(battlerIndex)"],
    ["085 - PokeBattle_Battle.rb:1083", "def pbAutoChooseMove(idxPokemon,showMessages=true)"],
    ["085 - PokeBattle_Battle.rb:1120", "def pbRegisterMove(idxPokemon,idxMove,showMessages=true)"],
    ["085 - PokeBattle_Battle.rb:1396", "def pbRegisterSwitch(idxPokemon,idxOther)"],
    ["085 - PokeBattle_Battle.rb:1417", "def pbSwitch(favorDraws=false)"],
    ["085 - PokeBattle_Battle.rb:1708", "def pbRecallAndReplace(index,newpoke,newpokename=-1,batonpass=false,moldbreaker=false)"],
    ["085 - PokeBattle_Battle.rb:1756", "def pbSwitchInBetween(index,lax,cancancel)"],
    ["085 - PokeBattle_Battle.rb:1764", "def pbSwitchPlayer(index,lax,cancancel)"],
    ["085 - PokeBattle_Battle.rb:2062", "def pbRegisterMegaEvolution(index)"],
    ["085 - PokeBattle_Battle.rb:2151", "def pbGainEXP"],
    ["085 - PokeBattle_Battle.rb:2753", "rescue BattleAbortedException"],
    ["085 - PokeBattle_Battle.rb:2941", "($game_switches[279] && @turncount>=2) || ($game_switches[453] && @turncount>=3)"],
    ["085 - PokeBattle_Battle.rb:2996", "def pbCommandPhase"],
    ["085 - PokeBattle_Battle.rb:4408", "def pbEndOfBattle(canlose=false)"],
    ["081 - PokeBattle_Battler.rb:3764", "newpoke=@battle.pbSwitchInBetween(i,true,false)"],
    ["084 - PokeBattle_MoveEffects.rb:10158", "move = pool[rand(pool.length)]"],
    ["043 - PBDebug.rb:2", "def PBDebug.logonerr"],
    ["043 - PBDebug.rb:5", "rescue"],
    ["088 - PokeBattle_Scene.rb:1336", "MESSAGEBOX = 1"],
    ["088 - PokeBattle_Scene.rb:1357", "def pbGraphicsUpdate"],
    ["088 - PokeBattle_Scene.rb:1487", "def pbShowCommands(msg,commands,defaultValue)"],
    ["088 - PokeBattle_Scene.rb:1528", "def pbFrameUpdate(cw=nil)"],
    ["088 - PokeBattle_Scene.rb:2098", "def pbEndBattle(result)"],
    ["088 - PokeBattle_Scene.rb:2331", "def pbCommandMenu(index)"],
    ["088 - PokeBattle_Scene.rb:2402", "def pbFightMenu(index)"],
    ["088 - PokeBattle_Scene.rb:2649", "def pbSwitch(index,lax,cancancel)"],
    ["088 - PokeBattle_Scene.rb:2651", "partypos=@battle.party1order"],
    ["207 - Menu Mejorado.rb:1104", "def rand(a = nil, b = nil)"],
    ["099 - PField_Field.rb:469", "def pbNewBattleScene"],
    ["099 - PField_Field.rb:473", "def pbSceneStandby"],
    ["191 - Transiciones.rb:1360", "def pbBattleAnimation(bgm=nil,trainerid=-1,trainername=\"\")"],
    ["172 - PSystem_Utilities NUEVO.rb:1540", "def pbGetTrainerBattleBGM(trainer)"],
    ["113 - PokeBattle_Trainer.rb:274", "def initialize(name,trainertype)"],
    ["011 - Game_Switches.rb:13", "@data = []"],
    ["012 - Game_Variables.rb:13", "@data = []"],
    ["053 - Messages.rb:1022", "def Kernel.pbConfirmMessage(message,&block)"],
    ["123 - PokeBattle_Pokemon.rb:765", "def heal"],
    ["231 - Sistema de Puntos.rb:37", "def pbFaint(showMessage=true)"],
    ["249 - Combate Inverso.rb:404", "def initialize(scene,p1,p2,player,opponent,inverse=false)"]
  ]

  def test_combate_apis_reales
    return unless scripts_disponibles?
    COMBATE.each { |spec, fragmento| assert_api_line(spec, fragmento) }
  end

  # --- Modo aleatorio del combate (random_team.rb) --------------------------
  # El generador de la Fabrica de Batalla que se reutiliza y el reto
  # aleatorio de Z que se apaga mientras genera y durante el combate.
  ALEATORIO = [
    ["158 - PBattle_OrgBattleGenerator.rb:318", "def pbRandomPokemonFromRule(rule,trainer)"],
    ["158 - PBattle_OrgBattleGenerator.rb:335", "next if level<minimumLevel(species)"],
    ["157 - PBattle_OrgBattleRules.rb:1425", "def pbBattleFactoryRules(double,openlevel)"],
    ["157 - PBattle_OrgBattleRules.rb:574", "class SpeciesClause"],
    ["157 - PBattle_OrgBattleRules.rb:639", "class ItemClause"],
    ["156 - PBattle_OrgBattle.rb:193", "def createPokemon(level,iv,trainer)"],
    ["127 - Pokemon_Evolution.rb:71", "def pbGetEvolvedFormData(species)"],
    ["127 - Pokemon_Evolution.rb:151", "def pbGetMinimumLevel(species)"],
    ["123 - PokeBattle_Pokemon.rb:59", "EVSTATLIMIT = 252"],
    ["123 - PokeBattle_Pokemon.rb:129", "def level=(value)"],
    ["123 - PokeBattle_Pokemon.rb:851", "def calcStats"],
    ["248 - RandomMain.rb:6", "SWITCH = 409"],
    ["248 - RandomMain.rb:849", "def random_enabled?"],
    ["248 - RandomMain.rb:1010", "alias randomized_init initialize"],
    ["248 - RandomMain.rb:1014", "species = random_species unless wild_paused? || random_species_paused?"],
    ["248 - RandomMain.rb:1052", "alias type1_random type1"],
    ["248 - RandomMain.rb:1154", "alias random_getAbilityList getAbilityList"],
    # Movimientos, objetos, habilidad, equilibrio, megas y formas.
    ["158 - PBattle_OrgBattleGenerator.rb:72", "def pbGetLegalMoves2(species,maxlevel)"],
    ["158 - PBattle_OrgBattleGenerator.rb:153", "def baseStatTotal(move)"],
    ["158 - PBattle_OrgBattleGenerator.rb:218", "class NonlegendaryRestriction"],
    ["072 - PBEggGroups.rb:16", "Undiscovered = 15"],
    ["065 - PBMove.rb:41", "def initialize(moveid)"],
    ["123 - PokeBattle_Pokemon.rb:267", "def setAbility(value)"],
    ["123 - PokeBattle_Pokemon.rb:277", "def getAbilityList"],
    ["248 - RandomMain.rb:222", "POKEMON_MEGA_STONES = {"],
    ["248 - RandomMain.rb:362", "POKEMON_WITH_FORMS = {"],
    ["124 - Pokemon_MultipleForms.rb:132", "def initialize(*args)"],
    ["124 - Pokemon_MultipleForms.rb:324", "MultipleForms.register(:WORMADAM,{"],
    ["124 - Pokemon_MultipleForms.rb:325", "\"getFormOnCreation\"=>proc{|pokemon|"],
    ["124 - Pokemon_MultipleForms.rb:713", "\"getForm\"=>proc{|pokemon|"],
    ["124 - Pokemon_MultipleForms.rb:750", "\"getForm\"=>proc{|pokemon|"],
    ["124 - Pokemon_MultipleForms.rb:1711", "\"getFormOnCreation\"=>proc{|pokemon|"],
    ["124 - Pokemon_MultipleForms.rb:1712", "next $Trainer.secretID%18"],
    ["124 - Pokemon_MultipleForms.rb:1820", "\"getForm\"=>proc{|pokemon|"],
    ["001 - Settings.rb:309", "NO_MEGA_EVOLUTION = 34"],
    ["085 - PokeBattle_Battle.rb:2050", "return false if $game_switches[NO_MEGA_EVOLUTION]"],
    ["172 - PSystem_Utilities NUEVO.rb:1204", "def pbLoadPokemonIcon(pokemon)"]
  ]

  def test_aleatorio_apis_reales
    return unless scripts_disponibles?
    ALEATORIO.each { |spec, fragmento| assert_api_line(spec, fragmento) }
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
