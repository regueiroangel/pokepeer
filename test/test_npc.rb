# Acceso al menu Online desde la recepcionista de los Centros Pokemon
# (src/p2p/npc.rb). Stubs con las firmas reales de Pokemon Z v2.18; el
# Interpreter falso reproduce lo que importa de 053 - Messages.rb:565-648 y
# 039 - Interpreter.rb:644 (command_402). La integracion con el loader
# (Scene_Map#update abre el menu) esta en test_preload.rb.

# RPG::EventCommand de RGSS1: code, indent, parameters.
class NpcEventCommand
  attr_accessor :code, :indent, :parameters

  def initialize(code, indent, parameters)
    @code = code
    @indent = indent
    @parameters = parameters
  end
end

# Game_Event: solo lo que lee npc.rb (character_name, 020 - Game_Character.rb).
class NpcFakeEvent
  attr_reader :character_name

  def initialize(character_name)
    @character_name = character_name
  end
end

# Game_Map: map_id, events y name (016 - Game_Map.rb:495).
class NpcFakeMap
  attr_accessor :map_id, :events, :name

  def initialize(map_id, name, events)
    @map_id = map_id
    @name = name
    @events = events
  end
end

# Interpreter reducido. command_101 tiene la misma forma que el de Essentials:
# absorbe el Show Choices siguiente, llama a Kernel.pbMessage(message,
# cmdlist, commands[1]) y guarda el indice en @branch[indent].
class NpcFakeInterpreter
  class << self
    attr_accessor :shown, :choose, :fail_inside
  end

  attr_reader :branch, :index

  def setup(list, event_id, map_id)
    @list = list
    @event_id = event_id
    @map_id = map_id
    @index = 0
    @branch = {}
  end

  def command_101
    message = @list[@index].parameters[0]
    commands = nil
    next_index = @index + 1
    while @list[next_index].code == 401
      message += " " + @list[next_index].parameters[0]
      next_index += 1
      @index = next_index - 1
    end
    if @list[next_index].code == 102
      commands = @list[next_index].parameters
      @index = next_index
    end
    if commands
      cmdlist = []
      commands[0].each { |cmd| cmdlist.push(cmd) }
      self.class.shown = [message, cmdlist, commands[1]]
      raise "fallo dentro de pbMessage" if self.class.fail_inside
      command = self.class.choose.call(cmdlist)
      @branch[@list[@index].indent] = command
    else
      self.class.shown = [message, nil, nil]
    end
    true
  end

  # 039 - Interpreter.rb:644: el When n solo entra si @branch[indent] == n.
  def command_402(n)
    if @branch[@list[@index].indent] == n
      @branch.delete(@list[@index].indent)
      return true
    end
    false
  end
end

class TestNpc < TinyTest::Case
  CHOICES = ["Recordar movimiento", "Niveles de los l\303\255deres", "Exportar equipo"]

  def lista(choices = CHOICES, texto = "Hola, Aspirante! Que necesitas?")
    [NpcEventCommand.new(101, 0, [texto]),
     NpcEventCommand.new(102, 0, [choices, 0]),
     NpcEventCommand.new(402, 0, [0, choices[0]]),
     NpcEventCommand.new(0, 1, []),
     NpcEventCommand.new(404, 0, []),
     NpcEventCommand.new(0, 0, [])]
  end

  def setup
    @saved_map = $game_map
    @saved_switches = $game_switches
    $game_switches = []
    @pedidos = []
    @origenes = []
    @preguntas = []
    pedidos = @pedidos
    origenes = @origenes
    preguntas = @preguntas
    @respuesta = [true]
    respuesta = @respuesta
    P2P::Npc.on_online = proc { |origen| pedidos << :menu; origenes << origen }
    P2P::Npc.confirm = proc { |pregunta| preguntas << pregunta; respuesta[0] }
    NpcFakeInterpreter.shown = nil
    NpcFakeInterpreter.fail_inside = false
    NpcFakeInterpreter.choose = proc { |cmds| cmds.index("Online") }
    P2P::Npc.install(NpcFakeInterpreter)
  end

  def teardown
    $game_map = @saved_map
    $game_switches = @saved_switches
    P2P::Npc.on_online = nil
    P2P::Npc.confirm = nil
  end

  def hablar(sprite, map_id, map_name, list = lista)
    $game_map = NpcFakeMap.new(map_id, map_name, { 8 => NpcFakeEvent.new(sprite) })
    interprete = NpcFakeInterpreter.new
    interprete.setup(list, 8, map_id)
    interprete.command_101
    interprete
  end

  def test_recepcionista_muestra_online_y_pide_el_menu
    list = lista
    interprete = hablar("campesinaw", 10, "Centro Pok\303\251mon", list)
    _mensaje, opciones, cancelar = NpcFakeInterpreter.shown
    assert_equal(CHOICES + ["Online"], opciones)
    assert_equal(0, cancelar, "no debe cambiar el tipo de cancelacion")
    assert_equal([:menu], @pedidos)
    assert_equal(CHOICES, list[1].parameters[0], "las opciones del evento no se restauraron")
    assert_equal(nil, interprete.branch[0], "Online no debe dejar rama: ningun When entra")
    assert_equal(1, interprete.index, "command_101 debe absorber el Show Choices")
  end

  def test_todos_los_centros_y_por_nombre_de_mapa
    P2P::Npc::CENTER_MAPS.each do |id|
      hablar("campesinaw", id, "", lista)
    end
    assert_equal(P2P::Npc::CENTER_MAPS.length, @pedidos.length)
    assert_equal(23, P2P::Npc::CENTER_MAPS.length)
    # Mapa nuevo o con otra numeracion: basta el nombre.
    hablar("campesinaw", 999, "Centro Pok\303\251mon")
    assert_equal(24, @pedidos.length)
  end

  def test_seguir_con_sus_opciones_no_rompe_el_evento
    NpcFakeInterpreter.choose = proc { |cmds| 0 } # Recordar movimiento
    list = lista
    interprete = hablar("campesinaw", 18, "Centro Pok\303\251mon", list)
    assert_equal(CHOICES + ["Online"], NpcFakeInterpreter.shown[1])
    assert_equal([], @pedidos)
    assert_equal(0, interprete.branch[0])
    assert_equal(CHOICES, list[1].parameters[0])
    assert(interprete.instance_eval { @index = 2; command_402(0) },
           "el When 0 (Recordar movimiento) debe seguir entrando")
    NpcFakeInterpreter.choose = proc { |cmds| 2 } # Exportar equipo
    interprete = hablar("campesinaw", 18, "Centro Pok\303\251mon")
    assert_equal(2, interprete.branch[0])
    assert_equal([], @pedidos)
  end

  def test_otra_npc_no_muestra_online
    hablar("enfermera2", 10, "Centro Pok\303\251mon")
    assert_equal(CHOICES, NpcFakeInterpreter.shown[1], "otro sprite no debe tener Online")
    # Mismo sprite fuera de un Centro (Gran Hotel Luminalia, mapa 405).
    hablar("campesinaw", 405, "Gran Hotel Luminalia")
    assert_equal(CHOICES, NpcFakeInterpreter.shown[1])
    # Mismo sprite en un Centro pero con otras opciones (p. ej. Si/No).
    hablar("campesinaw", 10, "Centro Pok\303\251mon", lista(["S\303\255", "No"]))
    assert_equal(["S\303\255", "No"], NpcFakeInterpreter.shown[1])
    # Texto sin Show Choices.
    solo_texto = [NpcEventCommand.new(101, 0, ["Hola"]), NpcEventCommand.new(0, 0, [])]
    hablar("campesinaw", 10, "Centro Pok\303\251mon", solo_texto)
    assert_equal(nil, NpcFakeInterpreter.shown[1])
    assert_equal([], @pedidos)
  end

  def test_evento_comun_sin_event_id_no_muestra_online
    $game_map = NpcFakeMap.new(10, "Centro Pok\303\251mon", { 8 => NpcFakeEvent.new("campesinaw") })
    interprete = NpcFakeInterpreter.new
    interprete.setup(lista, 0, 10)
    interprete.command_101
    assert_equal(CHOICES, NpcFakeInterpreter.shown[1])
  end

  def test_excepcion_dentro_restaura_las_opciones
    NpcFakeInterpreter.fail_inside = true
    list = lista
    lanzada = false
    begin
      hablar("campesinaw", 10, "Centro Pok\303\251mon", list)
    rescue RuntimeError
      lanzada = true
    end
    assert(lanzada, "la excepcion del original debe propagarse")
    assert_equal(CHOICES, list[1].parameters[0], "opciones no restauradas tras la excepcion")
    assert_equal([], @pedidos)
  end

  def test_install_idempotente
    P2P::Npc.install(NpcFakeInterpreter)
    P2P::Npc.install(NpcFakeInterpreter)
    hablar("campesinaw", 10, "Centro Pok\303\251mon")
    assert_equal(CHOICES + ["Online"], NpcFakeInterpreter.shown[1], "Online duplicado")
    assert_equal([:menu], @pedidos)
    assert(P2P::Npc.installed?(NpcFakeInterpreter))
  end

  def test_cancelar_que_coincide_con_online_no_se_toca
    # Cancelar = opcion 4 devolveria el indice 3, el mismo que "Online".
    list = lista
    list[1].parameters[1] = 4
    hablar("campesinaw", 10, "Centro Pok\303\251mon", list)
    assert_equal(CHOICES, NpcFakeInterpreter.shown[1])
  end

  # --- respaldo: Tablon de Misiones con el interruptor 759 ---------------------

  TABLON = "En este <b>Tabl\303\263n de Misiones</b> encontrar\303\241s algunos encargos " +
           "pendientes con los que te hayas topado en tu aventura."

  # Lista real del evento "size(2,1)" en (5,5) de los Centros: texto y
  # llamada al evento comun 51 (lista de encargos).
  def tablon
    [NpcEventCommand.new(101, 0, [TABLON]),
     NpcEventCommand.new(117, 0, [51]),
     NpcEventCommand.new(0, 0, [])]
  end

  def leer_tablon(map_id, map_name, event_id = 15)
    $game_map = NpcFakeMap.new(map_id, map_name, { event_id => NpcFakeEvent.new("") })
    interprete = NpcFakeInterpreter.new
    interprete.setup(tablon, event_id, map_id)
    interprete.command_101
    interprete
  end

  def test_tablon_sin_recepcionista_ofrece_online_y_salta_los_encargos
    $game_switches[759] = true
    interprete = leer_tablon(10, "Centro Pok\303\251mon")
    assert_equal([TABLON, nil, nil], NpcFakeInterpreter.shown, "el texto del tablon debe salir igual")
    assert_equal(1, @preguntas.size)
    assert_include(@preguntas[0], "menu Online")
    assert_equal([:menu], @pedidos)
    assert_equal(["el tablon de misiones"], @origenes)
    # El Interpreter suma 1 tras command_101: llega al final y cierra el
    # evento sin ejecutar la llamada al evento comun 51.
    assert_equal(1, interprete.index)
  end

  def test_tablon_decir_que_no_sigue_con_los_encargos
    $game_switches[759] = true
    @respuesta[0] = false
    interprete = leer_tablon(10, "Centro Pok\303\251mon")
    assert_equal(1, @preguntas.size)
    assert_equal([], @pedidos)
    assert_equal(0, interprete.index, "el evento debe seguir (evento comun 51)")
  end

  # Con la recepcionista en su sitio el tablon funciona como siempre.
  def test_tablon_con_recepcionista_no_pregunta
    interprete = leer_tablon(10, "Centro Pok\303\251mon")
    assert_equal([], @preguntas)
    assert_equal([], @pedidos)
    assert_equal(0, interprete.index)
  end

  # El mismo tablon existe en Pueblo Acrilico (mapa 25), que no es un Centro.
  def test_tablon_fuera_de_un_centro_no_pregunta
    $game_switches[759] = true
    leer_tablon(25, "Pueblo Acr\303\255lico")
    assert_equal([], @preguntas)
    # Ni en un evento comun (sin evento del mapa).
    leer_tablon(10, "Centro Pok\303\251mon", 0)
    assert_equal([], @preguntas)
    # Ni con otro texto en un Centro.
    $game_map = NpcFakeMap.new(10, "Centro Pok\303\251mon", { 6 => NpcFakeEvent.new("hombre1") })
    interprete = NpcFakeInterpreter.new
    interprete.setup([NpcEventCommand.new(101, 0, ["Ten cuidado si sales"]), NpcEventCommand.new(0, 0, [])], 6, 10)
    interprete.command_101
    assert_equal([], @preguntas)
    assert_equal([], @pedidos)
  end

  def test_tablon_en_todos_los_centros_con_759
    $game_switches[759] = true
    P2P::Npc::CENTER_MAPS.each { |id| leer_tablon(id, "") }
    assert_equal(P2P::Npc::CENTER_MAPS.size, @pedidos.size)
  end

  # Si la pregunta falla (p. ej. ventana), el evento no se rompe.
  def test_tablon_error_en_la_pregunta_no_rompe_el_evento
    $game_switches[759] = true
    P2P::Npc.confirm = proc { |q| raise "ventana rota" }
    interprete = leer_tablon(10, "Centro Pok\303\251mon")
    assert_equal([TABLON, nil, nil], NpcFakeInterpreter.shown)
    assert_equal(0, interprete.index)
    assert_equal([], @pedidos)
  end

  # Fallo 2 ("Online aparece pero no hace nada"): la lista del evento se
  # guarda con la partida ($MapFactory, 143 - PScreen_Save.rb:184) y se
  # carga tal cual (142 - PScreen_Load.rb:563). Si alguna vez quedo guardada
  # con "Online" dentro, choices_match? la descartaba: "Online" salia (venia
  # en los datos) pero no pedia el menu. Ciclo guardar -> cargar con Marshal.
  def test_online_que_vino_en_una_partida_guardada_sigue_abriendo_el_menu
    tocada = lista(CHOICES + ["Online"])
    cargada = Marshal.load(Marshal.dump(tocada))
    assert_equal(CHOICES + ["Online"], cargada[1].parameters[0])
    interprete = hablar("campesinaw", 10, "Centro Pok\303\251mon", cargada)
    assert_equal(CHOICES + ["Online"], NpcFakeInterpreter.shown[1], "Online duplicado o perdido")
    assert_equal([:menu], @pedidos, "Online salio pero no pidio el menu")
    assert_equal(nil, interprete.branch[0])
    assert_equal(CHOICES + ["Online"], cargada[1].parameters[0], "no se deben tocar los datos")
  end

  # Lo normal: guardar despues de hablar con ella no deja nada nuestro en
  # la partida (las opciones se restauran y no se anaden objetos).
  def test_guardar_tras_elegir_online_no_deja_rastro
    list = lista
    antes = Marshal.dump(list)
    hablar("campesinaw", 10, "Centro Pok\303\251mon", list)
    assert_equal([:menu], @pedidos)
    assert_equal(antes, Marshal.dump(list), "la lista guardada cambio")
    cargada = Marshal.load(Marshal.dump(list))
    hablar("campesinaw", 10, "Centro Pok\303\251mon", cargada)
    assert_equal([:menu, :menu], @pedidos, "tras guardar y cargar Online dejo de funcionar")
  end

  def test_fuente_sin_apis_prohibidas_en_187
    fuente = File.read(File.join($P2P_ROOT, "src/p2p/npc.rb"))
    prohibidas = /\bThread\b|require_relative|JSON\.|\bsleep\b|Marshal\.(load|dump)|\.round\(\s*[^)\s]/
    assert_nil(fuente[prohibidas])
    assert_include(fuente, "053 - Messages.rb:565")
  end
end
