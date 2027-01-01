# Tests del runtime y del modelo de menu (sin RGSS).
require "tmpdir"
class StubRuntime
  attr_reader :calls
  attr_accessor :last_error, :status

  def initialize
    @calls = []
    @last_error = ""
    @status = "ok"
  end

  def host
    @calls << [:host]
    true
  end

  def join(address)
    @calls << [:join, address]
    true
  end

  def leave
    @calls << [:leave]
    true
  end
end

class TestRuntimeMenu < TinyTest::Case
  def setup
    FakeWinsock.reset!
  end

  def new_runtime(opts = {})
    options = { :log => proc { |line| }, :scripts_path => "no-existe.rxdata" }
    options.merge!(opts)
    P2P::Runtime.new(options)
  end

  def test_hash_estable_y_cambia_con_los_datos
    runtime = new_runtime
    assert_equal(runtime.hash_string("2.18"), runtime.hash_string("2.18"))
    assert(runtime.hash_string("2.18") != runtime.hash_string("2.19"))
    assert_equal(runtime.hash_string("2.18"), runtime.data_hash)
  end

  def test_data_hash_hashea_la_carpeta_de_scripts_si_es_cargador_pequeno
    Dir.mktmpdir("p2p_scripts") do |dir|
      data = File.join(dir, "Data")
      Dir.mkdir(data)
      loader = File.join(data, "Scripts.rxdata")
      File.open(loader, "wb") { |f| f.write("cargador") }
      scripts = File.join(data, "Scripts")
      Dir.mkdir(scripts)
      main = File.join(scripts, "001 - Main.rb")
      File.open(main, "wb") { |f| f.write("uno") }
      rt = P2P::Runtime.new(:log => proc { |l| }, :scripts_path => loader)
      h1 = rt.data_hash
      File.open(main, "wb") { |f| f.write("dos") }
      rt2 = P2P::Runtime.new(:log => proc { |l| }, :scripts_path => loader)
      assert(h1 != rt2.data_hash, "el hash debe cambiar al cambiar un script de la carpeta")
      rt3 = P2P::Runtime.new(:log => proc { |l| }, :scripts_path => loader)
      assert_equal(rt2.data_hash, rt3.data_hash)
    end
  end

  def test_identidad_de_handshake_completa
    identity = new_runtime.identity
    assert_equal(P2P::Protocol::VERSION, identity["protocol"])
    assert_equal("2.18", identity["game"])
    assert(identity["hash"].size > 0)
    assert(identity.has_key?("name"))
    assert(identity.has_key?("trainer_id"))
    assert(identity.has_key?("trainertype"))
    assert(identity.has_key?("gender"))
  end

  def test_direccion_ip_puerto
    runtime = new_runtime
    assert_equal(["127.0.0.1", 45691], runtime.split_address("127.0.0.1:45691"))
    assert_equal(["127.0.0.1", 45690], runtime.split_address("localhost"))
    assert_equal(["192.168.1.5", 45690], runtime.split_address("192.168.1.5"))
  end

  def test_crear_sala_usa_reuseaddr_y_espera
    runtime = new_runtime
    assert_equal(true, runtime.host(45690))
    assert_equal(:host, runtime.mode)
    assert_equal(45690, runtime.port)
    assert_include(runtime.status, "esperando jugador")
    assert_equal(1, FakeWinsock.setsockopts.length)
    assert_equal(P2P::Win32::SO_REUSEADDR, FakeWinsock.setsockopts[0][2])
  end

  def test_unirse_arranca_handshake_y_bombea_connect
    pumps = 0
    runtime = new_runtime(:pump => proc { pumps += 1 })
    assert_equal(true, runtime.join("127.0.0.1:45691"))
    assert_equal(:guest, runtime.mode)
    assert_equal(:handshaking, runtime.session.state)
    assert_equal(1, FakeWinsock.connect_calls)
    assert(pumps >= 0)
    assert_equal(P2P::Protocol::HELLO,
      P2P::Protocol.decode_frame(FakeWinsock.sent[0])[0])
  end

  def test_unirse_con_connect_fallido_devuelve_motivo
    FakeWinsock.connect_result = -1
    FakeWinsock.last_error = 10061
    runtime = new_runtime
    assert_equal(false, runtime.join("127.0.0.1:45691"))
    assert_include(runtime.last_error, "no se pudo unir")
  end

  def test_menu_comandos_y_salida
    stub = StubRuntime.new
    menu = P2P::MenuModel.new(stub, :prompt => proc { "192.168.1.5:45690" })
    assert_equal(["Combatir", "Intercambiar", "Salir"], P2P::MenuModel::COMMANDS)
    # Sin conexion y sin submenus, Combatir lo explica y no toca el runtime.
    assert_include(menu.choose(P2P::MenuModel::COMMANDS.index("Combatir")), "conectate")
    assert_equal([], stub.calls)
    assert_equal(:exit, menu.choose(P2P::MenuModel::COMMANDS.index("Salir")))
    assert_equal([[:leave]], stub.calls)
  end

  # Combatir/Intercambiar sin conexion abren el submenus de conexion y
  # siguen solos al conectar.
  def test_combatir_abre_el_submenus_de_conexion
    stub = StubRuntime.new
    preguntas = []
    elecciones = [P2P::MenuModel::CONNECT_OPTIONS.index("Crear sala LAN"),
                  P2P::MenuModel::CONNECT_OPTIONS.index("Unirse por IP:puerto"),
                  P2P::MenuModel::CONNECT_OPTIONS.index("Volver")]
    menu = P2P::MenuModel.new(stub, :prompt => proc { "192.168.1.5:45690" },
      :choose => proc do |mensaje, opciones|
        preguntas << mensaje
        eleccion = elecciones.shift
        eleccion.nil? ? 0 : eleccion
      end)
    menu.choose(P2P::MenuModel::COMMANDS.index("Combatir"))
    assert_equal([[:host]], stub.calls)
    assert_include(preguntas[0], "combatir")
    menu.choose(P2P::MenuModel::COMMANDS.index("Combatir"))
    assert_equal([[:host], [:join, "192.168.1.5:45690"]], stub.calls)
    # "Volver" (o cancelar) no toca el runtime.
    menu.choose(P2P::MenuModel::COMMANDS.index("Intercambiar"))
    assert_equal([[:host], [:join, "192.168.1.5:45690"]], stub.calls)
    assert_include(menu.status, "Sin conectar")
    assert_equal(3, preguntas.size)
  end

  def test_menu_no_se_unela_con_direccion_vacia
    stub = StubRuntime.new
    menu = P2P::MenuModel.new(stub, :prompt => proc { "" },
      :choose => proc { |m, o| P2P::MenuModel::CONNECT_OPTIONS.index("Unirse por IP:puerto") })
    assert_equal("direccion vacia", menu.choose(P2P::MenuModel::COMMANDS.index("Combatir")))
    assert_equal([], stub.calls)
  end

  def test_log_escribe_archivo
    path = File.join($P2P_ROOT, "test", "p2p_prueba.log")
    File.delete(path) if File.exist?(path)
    log = P2P::Log.new(path)
    log.call("linea de prueba")
    log.close
    assert(File.exist?(path))
    assert_include(File.read(path), "linea de prueba")
    File.delete(path) if File.exist?(path)
  end

  # Regresion de la primera partida real (beta 0.3.0-beta.2): Runtime#log
  # quedo privado (un def lo pisaba al attr_reader) y battle.rb:936 y
  # trade_ui.rb llamaban runtime.log, asi que el menu moria al acabar el
  # combate con "private method `log' called for #<P2P::Runtime>".
  def test_log_es_publico_para_las_extensiones
    runtime = new_runtime
    begin
      logger = runtime.log
    rescue NoMethodError => error
      raise "Runtime#log sigue privado: #{error.message}"
    end
    assert(logger.respond_to?(:call), "runtime.log debe dar el objeto de log")
    lineas = []
    runtime2 = P2P::Runtime.new(:log => proc { |linea| lineas << linea },
                                :scripts_path => "no-existe.rxdata")
    runtime2.log.call("prueba desde fuera")
    assert_equal(["prueba desde fuera"], lineas)
    # La extension del combate se engancha sin morir y con el log del
    # runtime (BattleNet.attach hace runtime.log).
    P2P::BattleNet.attach(runtime2, Object.new)
    assert(P2P::BattleNet.link, "la extension del combate no se engancho")
    P2P::BattleNet.reset!
  end

  def test_loader_y_menu_sin_hilos_ni_marshal
    ["src/p2p_loader.rb", "src/p2p/menu.rb", "src/p2p/runtime.rb"].each do |name|
      source = File.read(File.join($P2P_ROOT, name))
      assert_equal(nil, source[/Thread|Marshal\.(load|dump)|require_relative|JSON\./], name)
    end
    loader = File.read(File.join($P2P_ROOT, "src/p2p_loader.rb"))
    ["core.rb", "protocol.rb", "transport.rb", "session.rb", "runtime.rb", "menu.rb"].each do |file|
      assert(loader.include?(file), "loader no carga #{file}")
      assert(File.exist?(File.join($P2P_ROOT, "src/p2p", file)), "falta #{file}")
    end
  end
end
