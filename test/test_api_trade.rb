# APIs del juego que usan el codec de Pokemon y el intercambio, contra los
# scripts REALES de Pokemon Z v2.18 (misma comprobacion que test_api_real.rb:
# la linea exacta citada en el codigo y en docs/intercambio.md).
# Override: P2P_GAME_SCRIPTS=/ruta/a/scripts
class TestApiTrade < TestApiReal
  CITAS = [
    # Pokemon y sus campos (pokemon_codec.rb)
    ["123 - PokeBattle_Pokemon.rb:5", "class PokeBattle_Pokemon"],
    ["123 - PokeBattle_Pokemon.rb:851", "def calcStats"],
    ["123 - PokeBattle_Pokemon.rb:888", "def initialize(species,level,player=nil,withMoves=true)"],
    ["124 - Pokemon_MultipleForms.rb:2", "attr_accessor(:formTime)"],
    ["126 - Pokemon_ShadowPokemon.rb:351", "attr_accessor :heartgauge"],
    ["203 - RepExp.rb:18", "attr_accessor(:expshare)"],
    ["065 - PBMove.rb:65", "class PBMove"],
    ["120 - PItem_Mail.rb:2", "class PokemonMail"],
    ["128 - Pokemon_Chatter.rb:2", "attr_accessor :chatter"],
    ["178 - Compiler.rb:727", "def getConstantName(mod,value)"],
    ["116 - PItem_Items.rb:19", "return false if !$ItemData"],
    ["069 - PBExperience.rb:125", "def PBExperience.pbGetMaxExperience(growth)"],
    # Intercambio (trade.rb / trade_ui.rb)
    ["147 - PScreen_Trading.rb:28", "def pbStartScreen(pokemon,pokemon2,trader1,trader2)"],
    ["147 - PScreen_Trading.rb:143", "def pbEndScreen"],
    ["147 - PScreen_Trading.rb:148", "newspecies=pbTradeCheckEvolution(@pokemon2,@pokemon)"],
    ["147 - PScreen_Trading.rb:157", "def pbTrade"],
    ["147 - PScreen_Trading.rb:186", "opponent.setForeignID($Trainer)"],
    ["147 - PScreen_Trading.rb:203", "yourPokemon.obtainMode=2"],
    ["134 - PScreen_Party.rb:1146", "def pbChooseAblePokemon(ableProc,allowIneligible=false)"],
    ["053 - Messages.rb:996", "def Kernel.pbMessage(message,commands=nil,cmdIfCancel=0"],
    ["135 - PScreen_Summary.rb:1159", "def pbStartScreen(party,partyindex)"],
    ["051 - SpriteWindow.rb:1235", "def pbFadeOutIn(z,nofadeout=false)"],
    ["051 - SpriteWindow.rb:594", "def self.getSaveFileName(fileName)"],
    ["172 - PSystem_Utilities NUEVO.rb:878", "def pbFadeOutInWithMusic(zViewport)"],
    ["172 - PSystem_Utilities NUEVO.rb:1902", "def pbSeenForm(poke,gender=0,form=0)"],
    ["143 - PScreen_Save.rb:160", "def pbSave(safesave=false)"],
    ["143 - PScreen_Save.rb:162", "if $game_variables[99]>1"],
    ["143 - PScreen_Save.rb:163", "savename=\"Game_\"+$game_variables[99].to_s+\".rxdata\""],
    ["145 - PScreen_Storage.rb:47", "def maxBoxes"],
    ["145 - PScreen_Storage.rb:73", "def maxPokemon(box)"],
    ["145 - PScreen_Storage.rb:78", "def [](x,y=nil)"],
    ["145 - PScreen_Storage.rb:89", "def []=(x,y,value)"],
    ["145 - PScreen_Storage.rb:173", "def pbStoreCaught(pkmn)"],
    ["113 - PokeBattle_Trainer.rb:9", "attr_accessor(:seen)"],
    ["113 - PokeBattle_Trainer.rb:10", "attr_accessor(:owned)"]
  ]

  def test_citas_del_codec_y_del_intercambio
    return unless scripts_disponibles?
    CITAS.each { |spec, fragmento| assert_api_line(spec, fragmento) }
  end

  # Todas las variables de instancia que los scripts del juego asignan en
  # PokeBattle_Pokemon estan en la lista blanca, en DERIVED o en DROPPED:
  # si una version del juego anade otra, este test lo dice antes de que un
  # intercambio falle con "campo no soportado".
  def test_lista_blanca_cubre_las_variables_del_juego
    return unless scripts_disponibles?
    conocidas = P2P::PokemonCodec::BY_IVAR.keys + P2P::PokemonCodec::DERIVED +
                P2P::PokemonCodec::DROPPED
    halladas = {}
    Dir[File.join(SCRIPTS, "*.rb")].each do |ruta|
      dentro = false
      nivel = 0
      File.readlines(ruta).each do |linea|
        if linea =~ /^class PokeBattle_Pokemon\b/
          dentro = true
          next
        end
        next unless dentro
        if linea =~ /^end\b/
          dentro = false
          next
        end
        linea.scan(/@([a-zA-Z_]\w*)\s*=[^=~]/) { |m| halladas["@" + m[0]] = File.basename(ruta) }
        linea.scan(/attr_accessor\s*\(?\s*:(\w+)/) { |m| halladas["@" + m[0]] = File.basename(ruta) }
      end
    end
    assert(halladas.size > 40, "deberia encontrar las variables del Pokemon (#{halladas.size})")
    faltan = halladas.keys.reject { |ivar| conocidas.include?(ivar) }
    # @heartgauges es de PokeBattle_Trainer (126:55) aunque este en el
    # mismo archivo.
    faltan -= ["@heartgauges"]
    assert_equal([], faltan.sort.map { |ivar| "#{ivar} (#{halladas[ivar]})" })
  end
end
