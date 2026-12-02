# Stubs con las firmas REALES de Pokemon Z v2.18. No se ejecuta RGSS aquí:
# solo se comprueba que nuestro codigo llama a las APIs que existen.
module Graphics
  class << self
    attr_accessor :updates

    def width
      640
    end

    def height
      360
    end

    attr_accessor :draws

    # Semantica de mkxp-z 1.3.0 (src/graphics.cpp:589-627): update no dibuja
    # mientras hay freeze; transition lo levanta.
    def update
      @updates = (@updates || 0) + 1
      @draws = (@draws || 0) + 1 unless @frozen
    end

    def freeze
      @frozen = true
    end

    def transition(duration = 8, filename = "", vague = 20)
      @frozen = false
    end

    def frozen?
      !!@frozen
    end

    def reset!
      @updates = 0
      @draws = 0
      @frozen = false
    end
  end
end

module Input
  C  = 13
  B  = 12
  F7 = 27   # 169 - PSystem_Controls.rb:31
  F8 = 28   # ocupado por el turbo (229 - TurboNuevo.rb:96)

  class << self
    attr_accessor :triggers, :updates

    def trigger?(button)
      (@triggers || []).include?(button)
    end

    def update
      @updates = (@updates || 0) + 1
    end

    def reset!
      @triggers = []
      @updates = 0
    end
  end
end

class Scene_Map
  def update; end
end

# 051 - SpriteWindow.rb:3232 / :3235 / :3252
class Window_CommandPokemon
  attr_accessor :x, :y, :index
  attr_reader :commands, :width

  # Sin ancho, el real calcula uno por el texto (getAutoDims); aqui 240.
  def initialize(commands, width = nil)
    @commands = commands
    @width = width || 240
    @index = 0
  end

  # Como el real (getAutoDims): una linea de 32 por comando mas el marco.
  def height
    @commands.size * 32 + 32
  end

  def update; end

  def dispose; end
end

# 051 - SpriteWindow.rb:3435 / :3442 / :3457
class Window_UnformattedTextPokemon
  attr_accessor :x, :y, :width
  attr_reader :text

  def initialize(text = "")
    @text = text
  end

  def text=(value)
    @text = value
  end

  def dispose; end
end

# 054 - TextEntry.rb:816 (firma de Kernel, no la de PScreen_Party.rb:816).
module Kernel
  class << self
    attr_accessor :free_text_args, :pb_message_args, :pb_message_index

    def pbMessageFreeText(message, currenttext, passwordbox, maxlength, width = 240, &block)
      @free_text_args = [message, currenttext, passwordbox, maxlength, width]
      "127.0.0.1:45690"
    end

    # 053 - Messages.rb:996. Devuelve el indice elegido (pb_message_index);
    # cancelar devuelve la ultima (como el real con commandIfCancel).
    def pbMessage(message, commands = nil, cancel = 0)
      @pb_message_args = [message, commands]
      @pb_message_index.to_i
    end
  end
end

# Se carga una sola vez con los stubs ya definidos para que el guard de
# menu.rb cree P2POnlineMenu (en el helper se cargo sin stubs).
load File.join($P2P_ROOT, "src/p2p/menu.rb")

class MenuApiRuntime
  attr_reader :calls

  def initialize
    @calls = []
  end

  def update
    @calls << :update
  end

  def host
    @calls << :host
    true
  end

  def join(address)
    @calls << [:join, address]
    true
  end

  def leave
    @calls << :leave
    true
  end

  def status
    "estado: connected"
  end

  def last_error
    ""
  end
end

class TestMenuApi < TinyTest::Case
  def setup
    @saved_instance = P2P::Runtime.instance_variable_get(:@instance)
    @saved_scene = $scene
    @runtime = MenuApiRuntime.new
    P2P::Runtime.instance_variable_set(:@instance, @runtime)
    @previous = Scene_Map.new
    $scene = @previous
    Graphics.reset!
    Input.reset!
    Kernel.free_text_args = nil
  end

  def teardown
    P2P::Runtime.instance_variable_set(:@instance, @saved_instance)
    $scene = @saved_scene
  end

  def test_constructor_de_comandos_y_ventana_de_estado
    scene = P2POnlineMenu.new(@previous)
    command = scene.instance_variable_get(:@command)
    status = scene.instance_variable_get(:@status)
    assert_equal(Window_CommandPokemon, command.class)
    assert_equal(["Combatir", "Intercambiar", "Salir"], command.commands)
    # Menú a pantalla completa: comandos a todo lo ancho arriba y estado
    # llenando el resto, sin solape posible.
    assert_equal(Graphics.width, command.width, "el menu ocupa todo el ancho")
    assert_equal(0, command.x)
    assert_equal(0, command.y)
    assert_equal(Graphics.height - (Graphics.height - command.height), status.y,
                 "el estado empieza donde acaban los comandos")
    assert_equal(Graphics.width, status.width)
    assert_equal(Window_UnformattedTextPokemon, status.class)
    assert_include(status.text, "Online - PokePeer")
    assert_equal("Online - PokePeer #{P2P::MOD_VERSION}", status.text.split("\n")[0],
      "la primera linea debe mostrar la version del mod")
  end

  # Regresión del fallo real del 1/12 (log 17:03:46): MenuModel#ask_code
  # llama al prompt con 3 argumentos (mensaje, texto inicial y tipo de
  # código) y el proc de la escena tenía 2. En Ruby 1.8.7 un proc de 2
  # parámetros con 3 argumentos lanza ArgumentError, así que la caja de
  # pegar el código no llegaba a abrirse.
  def test_pedir_codigo_abre_la_caja_con_tres_argumentos
    scene = P2POnlineMenu.new(@previous)
    model = scene.instance_variable_get(:@model)
    Kernel.free_text_args = nil
    model.send(:ask_code, "Codigo de tu amigo", P2P::LinkCode::GUEST)
    args = Kernel.free_text_args
    assert(args.is_a?(Array), "la caja de texto no se llegó a abrir")
    assert_equal("Codigo de tu amigo", args[0])
  end

  def test_prompt_usa_la_firma_de_kernel_pbmessagefreetext
    scene = P2POnlineMenu.new(@previous)
    command = scene.instance_variable_get(:@command)
    # Combatir sin conexion abre el submenus de conexion; se elige
    # "Unirse por IP:puerto" (indice 3) en el dialogo de opciones.
    Kernel.pb_message_index = P2P::MenuModel::CONNECT_OPTIONS.index("Unirse por IP:puerto")
    command.index = P2P::MenuModel::COMMANDS.index("Combatir")
    Input.triggers = [Input::C]
    scene.update
    assert_equal([[:join, "127.0.0.1:45690"]], @runtime.calls.select { |c| c.is_a?(Array) })
    args = Kernel.free_text_args
    assert(args.is_a?(Array))
    assert_equal(5, args.length) # 4 obligatorios + width
    assert_equal("", args[1])
    assert_equal(false, args[2])
    assert_equal(48, args[3])
    assert_equal(640 - 64, args[4])
  end

  # En Essentials v21 (Pokemon Anil) pbMessageFreeText es un def de primer
  # nivel: metodo privado de Object, no de Kernel. El helper debe encontrarlo.
  def test_prompt_funciona_con_pbmessagefreetext_de_object_como_en_anil
    tenia_kernel = Kernel.respond_to?(:pbMessageFreeText)
    (class << Kernel; self; end).send(:remove_method, :pbMessageFreeText) if tenia_kernel
    args = nil
    Object.send(:define_method, :pbMessageFreeText) do |message, currenttext, passwordbox, maxlength, width = 240|
      args = [message, currenttext, passwordbox, maxlength, width]
      "10.0.0.1:45690"
    end
    begin
      scene = P2POnlineMenu.new(@previous)
      model = scene.instance_variable_get(:@model)
      model.send(:ask_code, "Codigo de tu amigo", P2P::LinkCode::GUEST)
      assert(args.is_a?(Array), "el helper no encontro el metodo de Object")
      assert_equal(5, args.length)
      assert_equal(48, args[3])
    ensure
      Object.send(:remove_method, :pbMessageFreeText)
      if tenia_kernel
        (class << Kernel; self; end).send(:define_method, :pbMessageFreeText) do |message, currenttext, passwordbox, maxlength, width = 240|
          Kernel.free_text_args = [message, currenttext, passwordbox, maxlength, width]
          "127.0.0.1:45690"
        end
      end
    end
  end

  def test_main_vuelve_a_la_instancia_anterior_al_salir
    scene = P2POnlineMenu.new(@previous)
    $scene = scene
    command = scene.instance_variable_get(:@command)
    command.index = P2P::MenuModel::COMMANDS.index("Salir") # por nombre, no por posicion
    Input.triggers = [Input::C]
    scene.main
    assert($scene.equal?(@previous))
    assert(Graphics.updates >= 1)
    assert(Input.updates >= 1)
    assert(@runtime.calls.include?(:leave))
  end

  def test_b_vuelve_sin_cerrar_la_sesion
    scene = P2POnlineMenu.new(@previous)
    $scene = scene
    Input.triggers = [Input::B]
    scene.main
    assert($scene.equal?(@previous))
    assert_equal(false, @runtime.calls.include?(:leave))
  end

  # Fallo 2: si el bucle del menu lanza, antes volvia al mapa sin decir
  # nada (parecia que "Online" no hacia nada). Ahora lo explica.
  def test_error_en_el_menu_se_explica_en_pantalla
    Kernel.pb_message_args = nil
    scene = P2POnlineMenu.new(@previous)
    $scene = scene
    def @runtime.status; raise NoMethodError, "estado roto"; end
    scene.main
    assert($scene.equal?(@previous))
    args = Kernel.pb_message_args
    assert(args.is_a?(Array), "no se explico el error en pantalla")
    assert_include(args[0].to_s, "estado roto")
    Kernel.pb_message_args = nil
  end

  # F7 queda solo para depuracion: el acceso normal es la recepcionista del
  # Centro Pokemon (npc.rb). El parche de Scene_Map#update solo mira la tecla
  # con $DEBUG y nunca usa F8 (turbo).
  def test_loader_f7_solo_con_debug_y_fuentes_no_usan_apis_inexistentes
    menu = File.read(File.join($P2P_ROOT, "src/p2p/menu.rb"))
    loader = File.read(File.join($P2P_ROOT, "src/p2p_loader.rb"))
    assert(menu.include?("Window_CommandPokemon.new"))
    assert_equal(nil, menu[/Window_Command\.new|Window_Base/])
    assert(menu.include?("p2p_call_game(:pbMessageFreeText"),
           "la caja de texto debe usar el helper compatible con Z y Anil")
    assert(loader.include?("Input::F7"))
    assert(loader.include?("$DEBUG"))
    assert(loader.include?("P2P::Loader.debug_key_enabled? && P2P::Loader.menu_triggered?"),
           "F7 debe depender de $DEBUG")
    assert(loader.include?("P2P::Npc.install"), "el loader no instala la recepcionista")
    assert(loader.include?('"npc.rb"'), "el loader no carga npc.rb")
    assert_equal(nil, loader[/Input::F8/])
    assert(Kernel.respond_to?(:pbMessageFreeText))
    arity = Kernel.method(:pbMessageFreeText).arity
    assert(arity == -5 || arity >= 4)
  end
end
