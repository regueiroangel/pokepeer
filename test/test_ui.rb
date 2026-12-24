# Tests de la pantalla nueva del menu Online (src/p2p/ui.rb).
# La logica pura se prueba aqui; la parte grafica, con clases RGSS falsas en
# un subproceso (ui_fake_game.rb) para no definir Sprite/Bitmap en la suite.
class TestUi < TinyTest::Case
  # Ancho falso: 10 px por caracter.
  def medir
    proc { |s| P2P::UI.chars(s).size * 10 }
  end

  def test_partir_texto_respeta_ancho_y_saltos
    m = medir
    lineas = P2P::UI.wrap("Para combatir necesitas estar conectado.\nComo quieres conectar?", 120) { |s| m.call(s) }
    lineas.each { |l| assert(m.call(l) <= 120, "linea demasiado larga: #{l.inspect}") }
    assert_equal("Para", lineas[0].split(" ").first)
    assert(lineas.include?("Como quieres"), lineas.inspect)
    assert_equal("Para combatir necesitas estar conectado. Como quieres conectar?",
                 lineas.join(" ").gsub(/\s+/, " "))
  end

  def test_partir_corta_palabras_que_no_caben_ni_solas
    m = medir
    codigo = "ABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789"
    lineas = P2P::UI.wrap(codigo, 100) { |s| m.call(s) }
    assert_equal(codigo, lineas.join)
    lineas.each { |l| assert(m.call(l) <= 100) }
  end

  def test_partir_no_rompe_letras_con_tilde
    m = medir
    lineas = P2P::UI.wrap("Conexi\303\263n", 30) { |s| m.call(s) }
    assert_equal("Conexi\303\263n", lineas.join)
    lineas.each { |l| assert(l.unpack("U*").size > 0, "UTF-8 roto en #{l.inspect}") }
  end

  def test_recortar_con_puntos
    m = medir
    assert_equal("Serena", P2P::UI.ellipsis("Serena", 100) { |s| m.call(s) })
    corto = P2P::UI.ellipsis("Entrenadora Serena", 100) { |s| m.call(s) }
    assert(corto =~ /\.\.\.\z/)
    assert(m.call(corto) <= 100)
  end

  def test_codigo_de_sala_se_separa_del_mensaje
    texto = "Tu codigo de sala (ya esta copiado):\nABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789\nMandaselo."
    codigo, resto = P2P::UI.split_code(texto)
    assert_equal("ABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789", codigo)
    assert_equal("Tu codigo de sala (ya esta copiado):\nMandaselo.", resto)
    assert_equal(["ABCD-EFGH-JKMN-PQRS", "TVWX-YZ01-2345-6789"], P2P::UI.code_lines(codigo))
    assert_equal([nil, "sin codigo"], P2P::UI.split_code("sin codigo"))
  end

  def test_el_codigo_real_de_linkcode_se_reconoce
    return unless defined?(P2P::LinkCode) && P2P::LinkCode.respond_to?(:encode)
    code = P2P::LinkCode.encode(P2P::LinkCode::HOST, "203.0.113.7", 50000,
                                "192.168.1.5", 45690, "\001\002\003\004\005\006")
    assert_equal(code, P2P::UI.split_code("Tu codigo:\n#{code}")[0])
  end

  def test_todas_las_opciones_tienen_ayuda
    opciones = P2P::MenuModel::COMMANDS + P2P::MenuModel::CONNECT_OPTIONS +
               P2P::MenuModel::HOST_OPTIONS + P2P::MenuModel::LEVEL_OPTIONS
    opciones.each do |nombre|
      assert(!P2P::UI.help(nombre).to_s.empty?, "sin ayuda para #{nombre}")
      assert(!P2P::UI.label(nombre).empty?)
    end
    assert_equal("Como est\303\241n", P2P::UI.label("Como estan"))
    assert_equal("Combatir", P2P::UI.label("Combatir"))
  end

  class Sesion
    attr_accessor :state, :peer, :latency
  end

  class Enlace
    attr_accessor :state, :recon
    def reconnecting?
      !!@recon
    end
  end

  class Rt
    attr_accessor :session, :link, :mode, :server, :status
  end

  def test_estado_del_enlace
    rt = Rt.new
    assert_equal(:offline, P2P::UI.link_state(nil))
    assert_equal(:offline, P2P::UI.link_state(rt))
    rt.mode = :host
    rt.server = Object.new
    assert_equal(:waiting, P2P::UI.link_state(rt))
    rt.mode = nil
    rt.link = Enlace.new
    rt.link.state = :wait_code
    assert_equal(:waiting, P2P::UI.link_state(rt))
    rt.link.state = :punching
    assert_equal(:connecting, P2P::UI.link_state(rt))
    rt.link.state = :failed
    assert_equal(:closed, P2P::UI.link_state(rt))
    rt.session = Sesion.new
    rt.session.state = :handshaking
    assert_equal(:connecting, P2P::UI.link_state(rt))
    rt.session.state = :connected
    assert_equal(:connected, P2P::UI.link_state(rt))
    rt.link.recon = true
    assert_equal(:reconnecting, P2P::UI.link_state(rt))
    rt.link.recon = false
    rt.session.state = :rejected
    assert_equal(:closed, P2P::UI.link_state(rt))
    P2P::UI::STATES.each_key { |k| assert(P2P::UI::STATES[k][0].size > 0) }
  end

  def test_mensaje_de_espera_caduca_al_conectar
    [:offline, :waiting, :connecting, :closed].each do |antes|
      assert(P2P::UI.message_expired?(antes, :connected), "#{antes} -> conectado")
    end
    assert(!P2P::UI.message_expired?(:connected, :connected), "un reto enviado se queda")
    assert(!P2P::UI.message_expired?(:reconnecting, :connected))
    assert(P2P::UI.message_expired?(:connecting, :closed))
    assert(!P2P::UI.message_expired?(:closed, :closed), "el motivo del fallo se queda")
    assert(!P2P::UI.message_expired?(:waiting, :connecting), "el codigo de sala sigue a la vista")
  end

  def test_tarjeta_de_enlace_conectado
    rt = Rt.new
    rt.session = Sesion.new
    rt.session.state = :connected
    rt.session.peer = { "name" => "Serena", "trainertype" => 3, "gender" => 1, "mod" => "0.4.0" }
    rt.session.latency = 85
    info = P2P::UI.peer_info(rt)
    assert_equal("Serena", info[:name])
    assert_equal(3, info[:trainertype])
    assert_equal("LAN/IP", info[:via])
    lineas = P2P::UI.link_lines(rt)
    assert_equal("Latencia: 85 ms", lineas[0])
    # La tarjeta solo tiene sitio para dos lineas con la letra del juego.
    assert_equal(2, lineas.size)
    assert_equal(false, P2P::UI.security_label(rt)[0], "LAN/IP no va cifrada")
    assert_include(P2P::UI.security_label(rt)[1], "sin cifrar")
    rt.link = Enlace.new
    assert_equal(true, P2P::UI.security_label(rt)[0], "el enlace por codigos va cifrado")
    assert_equal(nil, P2P::UI.security_label(Rt.new), "sin conexion no se anuncia nada")
    assert_equal(3, P2P::UI.signal_bars(85))
    assert_equal(4, P2P::UI.signal_bars(10))
    assert_equal(1, P2P::UI.signal_bars(900))
    assert_equal(0, P2P::UI.signal_bars(nil))
  end

  def test_tarjeta_de_enlace_sin_prefijos_tecnicos
    rt = Rt.new
    rt.link = Enlace.new
    rt.link.state = :wait_code
    rt.status = "online: esperando el codigo de vuelta\ntu codigo: ABCD"
    assert_equal(["esperando el codigo de vuelta", "tu codigo: ABCD"], P2P::UI.link_lines(rt))
  end

  def test_sin_arte_no_se_monta_la_pantalla
    # En la suite no hay P2P/gfx relativo a la carpeta actual ni Sprite.
    assert_equal(false, P2P::UI.available?)
    assert(P2P::UI.missing_gfx.include?("sky") || !defined?(::Sprite))
  end

  def test_ui_sin_apis_prohibidas_y_en_el_loader
    fuente = File.read(File.join($P2P_ROOT, "src/p2p/ui.rb"))
    assert_equal(nil, fuente[/Thread|Marshal\.(load|dump)|require_relative|JSON\.|__dir__|\.then\b|&\./])
    loader = File.read(File.join($P2P_ROOT, "src/p2p_loader.rb"))
    assert(loader.include?('UI_FILES = ["ui.rb", "menu.rb"]'), "ui.rb debe cargarse antes que menu.rb")
    # El menu sigue teniendo el camino de las ventanas del juego.
    menu = File.read(File.join($P2P_ROOT, "src/p2p/menu.rb"))
    assert(menu.include?("p2p_build_view"))
    assert(menu.include?("Window_CommandPokemon.new"))
  end

  # Pantalla completa con clases graficas falsas: entrada animada, cursor,
  # dialogos propios (elegir/leer), escena real y que no quede nada vivo.
  def test_pantalla_con_graficos_falsos
    script = File.join($P2P_ROOT, "test", "ui_fake_game.rb")
    salida = `#{p2p_ruby_exe.inspect} #{script.inspect} 2>&1`
    assert($?.exitstatus == 0, "la pantalla nueva falla:\n#{salida.split("\n").grep(/UI-|Error|error/).join("\n")}")
    assert_include(salida, "UI TODO OK")
  end
end
