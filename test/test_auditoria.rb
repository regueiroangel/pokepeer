# Regresiones de la auditoria F1.5. Cada test
# reproduce un fallo real encontrado en el codigo y debe fallar sin su parche.
#
# Opcional (no hace falta para el verde):
#   P2P_RUBY18=/ruta/ruby1.8.7  -> repite la suite de logica con Ruby 1.8.7 real
#   P2P_PWSH=/ruta/pwsh         -> ejecuta el bloque PowerShell real de los .bat
require "fileutils"
require "rbconfig"

class TestAuditoria < TinyTest::Case
  ROOT = $P2P_ROOT

  def setup
    FakeWinsock.reset!
  end

  def teardown
    FakeWinsock.reset!
  end

  # --- Ruby 1.8.7 ---------------------------------------------------------

  # Float#round no admite argumentos en 1.8.7 (ArgumentError 1 for 0). En
  # session.rb:99 rompia la deteccion de caida por timeout.
  def test_fuentes_sin_round_con_argumento
    Dir[File.join(ROOT, "src", "**", "*.rb")].each do |ruta|
      encontrado = File.read(ruta)[/\.round\(\s*[^)\s]/]
      assert_nil(encontrado, "#{ruta} usa round con argumento (no existe en 1.8.7)")
    end
  end

  def test_timeout_formatea_sin_round_con_argumento
    a = P2P::Transport::FakeTransport.new
    reloj = [1000.0]
    sesion = P2P::Session.new(a, {}, :role => :host, :clock => proc { reloj[0] })
    sesion.start
    reloj[0] += 4.623
    sesion.update
    assert_equal(:disconnected, sesion.state)
    assert_include(sesion.last_error, "4.62")
  end

  def test_suite_de_logica_con_ruby_187_real
    ruby18 = ENV["P2P_RUBY18"]
    return if ruby18.nil? || ruby18.empty?
    tests = ["test_core.rb", "test_protocol.rb", "test_transport.rb",
             "test_session.rb", "test_runtime_menu.rb", "test_menu_api.rb",
             "test_link.rb", "test_npc.rb"]
    codigo = "require 'test_helper'; " +
             tests.map { |t| "load '#{File.join(ROOT, 'test', t)}'" }.join("; ") +
             "; TinyTest.run"
    salida = `#{ruby18} -I#{File.join(ROOT, 'test')} -e "#{codigo}" 2>&1`
    assert($?.exitstatus == 0, "la suite falla con Ruby 1.8.7:\n#{salida}")
    assert_include(salida, "TODO EN VERDE")
  end

  # --- MiniFFI devuelve sin signo ----------------------------------------------

  # "VAR=valor comando" es sintaxis de sh: cmd.exe no la entiende y el test
  # fallaba en Windows con "no se reconoce como un comando interno".
  def self.con_entorno(entorno, comando)
    if RUBY_PLATFORM =~ /mswin|mingw/
      prefijo = entorno.map { |clave, valor| "set \"#{clave}=#{valor}\" &&" }.join(" ")
      `#{prefijo} #{comando} 2>&1`
    else
      prefijo = entorno.map { |clave, valor| "#{clave}=#{valor}" }.join(" ")
      `#{prefijo} #{comando} 2>&1`
    end
  end

  # mkxp-z 1.3.0: Win32API es MiniFFI y devuelve ULONG2NUM(ret). El -1 de
  # Winsock llega como 4294967295; core.rb/link.rb comprobaban "< 0".
  def test_winsock_sin_signo_como_minifi
    tests = ["test_core.rb", "test_transport.rb", "test_session.rb",
             "test_runtime_menu.rb", "test_link.rb"]
    codigo = "require 'test_helper'; " +
             tests.map { |t| "load '#{File.join(ROOT, 'test', t)}'" }.join("; ") +
             "; TinyTest.run"
    ruby = p2p_ruby_exe
    salida = self.class.con_entorno({ "P2P_UNSIGNED" => "1" },
      "#{ruby.inspect} -I#{File.join(ROOT, 'test')} -e \"#{codigo}\"")
    assert($?.exitstatus == 0, "con Win32API sin signo falla:\n#{salida[-2000, 2000] || salida}")
  end

  def test_recv_from_sin_datos_con_minifi_devuelve_nil
    antes = ENV["P2P_UNSIGNED"]
    ENV["P2P_UNSIGNED"] = "1"
    begin
      Win32API.define("recvfrom") { |*a| FakeWinsock.last_error = 10035; -1 }
      sock = P2P::UdpSocket.new(77)
      assert_nil(sock.recv_from, "recvfrom = 4294967295 (sin datos) no debe parecer un paquete")
      Win32API.define("recv") { |*a| FakeWinsock.last_error = 10035; -1 }
      assert_equal(:wouldblock, P2P::Socket.new(78).recv_nonblock)
      Win32API.define("send") { |*a| FakeWinsock.last_error = 10035; -1 }
      assert_equal(:wouldblock, P2P::Socket.new(79).send_nonblock("x"))
    ensure
      ENV["P2P_UNSIGNED"] = antes
    end
  end

  # --- Sesion -------------------------------------------------------------

  # Un segundo HELLO con la sesion ya conectada reenviaba WELCOME y cambiaba
  # la identidad del peer sin avisar.
  def test_hello_duplicado_no_reabre_el_handshake
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b
    b.peer = a
    host = P2P::Session.new(a, { "name" => "Host" }, :role => :host)
    guest = P2P::Session.new(b, { "name" => "Guest" }, :role => :guest)
    host.start
    guest.start
    host.update
    guest.update
    assert_equal(:connected, host.state)
    impostor = P2P::Protocol.encode_message(P2P::Protocol::HELLO,
      P2P::Protocol.normalize_identity("name" => "Impostor"))
    a.test_receive(impostor)
    host.update
    welcomes = a.sent.select { |f| P2P::Protocol.decode_frame(f)[0] == P2P::Protocol::WELCOME }
    assert_equal(1, welcomes.length, "WELCOME reenviado en un segundo HELLO")
    assert(host.peer.nil? || host.peer["name"] != "Impostor",
      "el segundo HELLO cambio la identidad del peer")
  end

  # El anfitrion que rechaza debe cerrar el transporte: la sala descarta la
  # sesion rechazada y, si no, el socket quedaba abierto.
  def test_anfitrion_cierra_tras_rechazar
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b
    b.peer = a
    host = P2P::Session.new(a, {}, :role => :host)
    guest = P2P::Session.new(b, { "game" => "2.19" }, :role => :guest)
    host.start
    guest.start
    host.update
    assert_equal(:rejected, host.state)
    assert(a.closed?, "el anfitrion no cerro el transporte tras REJECT")
    guest.update
    assert_equal(:rejected, guest.state)
    assert_include(guest.last_error, "version del juego distinta")
  end

  # --- core.rb ------------------------------------------------------------

  # Si el peer cierra, pump_incoming marca @closed y close() salia antes de
  # llamar a closesocket: el SOCKET quedaba abierto (CLOSE_WAIT) para siempre.
  def test_cierre_del_peer_libera_el_socket
    Win32API.define("recv") { |fd, buf, len, flags| 0 }
    conn = P2P::Connection.new(P2P::Socket.new(321))
    assert_equal([], conn.poll_frames)
    assert(conn.closed?)
    conn.close
    assert(FakeWinsock.closed.include?(321), "closesocket no se llamo tras el cierre del peer")
  end

  # En Winsock un connect no bloqueante que FALLA se notifica en exceptfds,
  # no en writefds (documentacion de select). Sin exceptfds un "connection
  # refused" esperaba los 5 s enteros y se mostraba como timeout.
  def test_connect_vigila_exceptfds
    FakeWinsock.connect_result = -1
    FakeWinsock.last_error = P2P::Win32::WSAEWOULDBLOCK
    excepts = []
    Win32API.define("select") do |nfds, readfds, writefds, exceptfds, timeout|
      excepts << exceptfds
      1
    end
    FakeWinsock.so_error = 10061
    sock = P2P::Socket.tcp
    error = nil
    begin
      sock.connect("127.0.0.1", 45691, 5.0)
    rescue P2P::ConnectionError => e
      error = e
    end
    assert(error, "connect deberia fallar con SO_ERROR=10061")
    assert_include(error.message, "10061")
    assert(excepts[0].is_a?(String), "select no recibe exceptfds")
    assert_equal([1, sock.fd], excepts[0].unpack("ll"))
  end

  # El tope de buffer cerraba frames legales de MAX_FRAME bytes.
  def test_frame_de_tamano_maximo_no_cierra_la_conexion
    payload = "x" * (P2P::Protocol::MAX_FRAME - 1)
    frame = P2P::Protocol.encode(P2P::Protocol::PING, payload)
    trozos = []
    pos = 0
    while pos < frame.size
      trozos << frame[pos, 65536]
      pos += 65536
    end
    Win32API.define("recv") do |fd, buf, len, flags|
      if trozos.empty?
        FakeWinsock.last_error = 10035
        -1
      else
        data = trozos.shift
        buf[0, data.size] = data
        data.size
      end
    end
    conn = P2P::Connection.new(P2P::Socket.new(400))
    frames = []
    (trozos.length + 2).times { frames.concat(conn.poll_frames) }
    assert(!conn.closed?, "un frame de MAX_FRAME cerro la conexion")
    assert_equal(1, frames.length)
  end

  # --- Runtime --------------------------------------------------------------

  def nuevo_runtime
    P2P::Runtime.new(:log => proc { |line| }, :scripts_path => "no-existe.rxdata")
  end

  # Tras una sesion fallida (version distinta, cierre, timeout) la sala dejaba
  # de aceptar conexiones: el invitado conectaba al backlog y nunca recibia
  # WELCOME.
  def test_la_sala_sigue_aceptando_tras_una_sesion_fallida
    runtime = nuevo_runtime
    assert(runtime.host(45690))
    FakeWinsock.accept_queue << 501
    runtime.update
    assert_equal(:handshaking, runtime.session.state)
    Win32API.define("recv") { |fd, buf, len, flags| 0 }  # el peer cierra
    runtime.update
    FakeWinsock.install                                  # recv normal otra vez
    FakeWinsock.accept_queue << 502
    runtime.update
    runtime.update
    assert(FakeWinsock.accept_queue.empty?, "la sala no volvio a llamar a accept")
    assert(runtime.session && runtime.session.state == :handshaking,
      "no hay sesion nueva tras el fallo (estado #{runtime.session && runtime.session.state})")
    assert(FakeWinsock.closed.include?(501), "el socket de la sesion fallida no se cerro")
  end

  # El bombeo durante connect (Graphics.update) vuelve a entrar en
  # Runtime#update: no debe anidarse.
  def test_runtime_update_no_reentra
    runtime = nuevo_runtime
    profundidad = [0, 0]
    runtime.instance_variable_set(:@session, Object.new)
    sesion = runtime.session
    sesion.instance_eval do
      @r = runtime
      @p = profundidad
    end
    def sesion.state; :connected; end
    def sesion.update
      @p[0] += 1
      @p[1] = @p[0] if @p[0] > @p[1]
      @r.update
      @p[0] -= 1
    end
    runtime.update
    assert_equal(1, profundidad[1], "Runtime#update se anido")
  end

  # --- Escena del menu y contrato RGSS ---------------------------------------

  # Scene_Map#main hace Graphics.freeze al salir (057 - Scene_Map.rb:73) y en
  # mkxp-z 1.3.0 Graphics.update no dibuja mientras hay freeze
  # (src/graphics.cpp:598). Sin Graphics.transition el menu era invisible.
  def test_menu_hace_transition_y_freeze
    return unless defined?(P2POnlineMenu)
    guardado = P2P::Runtime.instance_variable_get(:@instance)
    P2P::Runtime.instance_variable_set(:@instance, MenuApiRuntime.new)
    previo = Scene_Map.new
    Graphics.reset!
    Input.reset!
    begin
      menu = P2POnlineMenu.new(previo)
      Graphics.freeze           # lo que hace Scene_Map#main al romper el bucle
      $scene = menu
      Input.triggers = [Input::B]
      menu.main
      assert(Graphics.draws >= 1, "el menu nunca se dibujo (pantalla congelada)")
      assert(Graphics.frozen?, "el menu debe dejar Graphics.freeze para la transicion de Scene_Map")
      assert($scene.equal?(previo))
    ensure
      P2P::Runtime.instance_variable_set(:@instance, guardado)
      $scene = nil
    end
  end

  # --- Instalador -------------------------------------------------------------

  # Emula el -Command de los .bat: busca el marcador igual que PowerShell
  # (IndexOf = primera aparicion, LastIndexOf = ultima) y comprueba que el
  # codigo que se pasa a Invoke-Expression es el bloque PowerShell.
  def test_bats_extraen_el_bloque_powershell_correcto
    ["instalar.bat", "desinstalar.bat"].each do |nombre|
      texto = File.open(File.join(ROOT, "dist", nombre), "rb") { |f| f.read }
      comando = texto[/^\s*powershell .*-Command "(.*)"\r?$/, 1]
      assert(comando, "#{nombre}: no se encuentra la linea de powershell")
      metodo, marcador = comando.match(/\$t\.(IndexOf|LastIndexOf)\('([^']+)'\)/).captures
      indice = (metodo == "IndexOf") ? texto.index(marcador) : texto.rindex(marcador)
      resto = texto[indice..-1]
      resto = resto[(resto.index("\n") + 1)..-1]
      primera = resto.split("\n")[0].to_s.strip
      assert_equal("$ErrorActionPreference = 'Stop'", primera,
        "#{nombre}: Invoke-Expression recibiria #{primera.inspect}")
      assert_nil(comando[/'%~f0'/],
        "#{nombre}: la ruta del .bat entre comillas simples rompe con apostrofes")
    end
  end

  def test_choice_no_usa_D_sin_T
    texto = File.read(File.join(ROOT, "dist", "desinstalar.bat"))
    texto.scan(/^\s*choice .*$/).each do |linea|
      if linea =~ /\/D\s/i
        assert(linea =~ /\/T\s+\d+/i, "choice con /D necesita /T: #{linea.strip}")
      end
    end
  end

  # Con P2P_PWSH ejecuta el bloque real contra mkxp.json de prueba (incluido
  # el mkxp.json real del juego si existe) y valida el JSON resultante.
  def test_bloque_powershell_real_sobre_mkxp_json
    pwsh = ENV["P2P_PWSH"]
    return if pwsh.nil? || pwsh.empty?
    require "json"
    base = File.join(ENV["TMPDIR"] || "/tmp", "p2p_pwsh_#{Process.pid}")
    dir = File.join(base, "carpeta con espacios y O'Brien acentuada á")
    FileUtils.mkdir_p(dir)
    begin
      casos = mkxp_fixtures
      casos.each do |etiqueta, contenido|
        destino = File.join(dir, "mkxp.json.p2p.tmp")
        File.open(destino, "wb") { |f| f.write(contenido) }
        2.times do |vuelta|  # instalar dos veces no duplica la entrada
          ejecutar_bat(pwsh, dir, "instalar.bat", destino)
        end
        resultado = File.read(destino)
        datos = JSON.parse(json5_a_json(resultado))
        activos = datos["preloadScript"]
        assert_equal(1, activos.count { |ruta| ruta == "P2P/p2p_preload.rb" },
          "#{etiqueta}: entrada ausente o duplicada en la clave activa")
        # Un cambio del usuario posterior a la instalacion debe sobrevivir a
        # desinstalar (el .bak no se restaura en bloque).
        if resultado.include?('"vsync": false')
          File.open(destino, "wb") { |f| f.write(resultado.sub('"vsync": false', '"vsync": true')) }
          ejecutar_bat(pwsh, dir, "desinstalar.bat", destino)
          sin = File.read(destino)
          assert_include(sin, '"vsync": true',
            "#{etiqueta}: desinstalar perdio un cambio posterior del usuario")
        else
          ejecutar_bat(pwsh, dir, "desinstalar.bat", destino)
          sin = File.read(destino)
        end
        sin_datos = JSON.parse(json5_a_json(sin))
        assert(!sin_datos["preloadScript"].to_a.include?("P2P/p2p_preload.rb"),
          "#{etiqueta}: desinstalar no quita la entrada activa")

      end
    ensure
      FileUtils.rm_rf(base)
    end
  end

  def ejecutar_bat(pwsh, dir, nombre, destino)
    origen = File.join(ROOT, "dist", nombre)
    copia = File.join(dir, nombre)
    FileUtils.cp(origen, copia)
    texto = File.open(copia, "rb") { |f| f.read }
    comando = texto[/^\s*powershell .*-Command "(.*)"\r?$/, 1]
    comando = comando.gsub("%~f0", copia)
    env = { "P2P_MKXP" => destino, "P2P_SELF" => copia }
    salida = IO.popen([env, pwsh, "-NoProfile", "-Command", comando], :err => [:child, :out]) { |io| io.read }
    assert($?.exitstatus == 0, "#{nombre} fallo en PowerShell: #{salida}")
  end

  # Quita comentarios // y comas finales (lo que tolera el parser de mkxp-z).
  def json5_a_json(texto)
    sin = texto.split(/\r?\n/).map { |l| quitar_comentario(l) }.join("\n")
    sin.gsub(/,(\s*[\]}])/, '\1')
  end

  def quitar_comentario(linea)
    dentro = false
    i = 0
    while i < linea.length - 1
      dentro = !dentro if linea[i, 1] == '"' && (i == 0 || linea[i - 1, 1] != "\\")
      return linea[0, i] if !dentro && linea[i, 2] == "//"
      i += 1
    end
    linea
  end

  def mkxp_fixtures
    casos = []
    real = File.join(ENV["HOME"].to_s, "work/games/pokemon-z/v2.18/Pokemon Z V2.18/mkxp.json")
    casos << ["mkxp.json real", File.open(real, "rb") { |f| f.read }] if File.exist?(real)
    casos << ["sin preload", "{\r\n  // comentario\r\n  \"rgssVersion\": 1,\r\n  \"vsync\": false\r\n}\r\n"]
    casos << ["preload en una linea", "{\n  \"preloadScript\": [\"otro.rb\"],\n  \"vsync\": false\n}\n"]
    casos << ["preload multilinea", "{\n  \"preloadScript\": [\n    \"a.rb\",\n    \"b.rb\"\n  ],\n  \"vsync\": false\n}\n"]
    casos << ["preload vacio", "{\n  \"preloadScript\": [],\n  \"vsync\": false\n}\n"]
    casos << ["comentario al final", "{\r\n  \"rgssVersion\": 1,\r\n  \"vsync\": false // sin vsync\r\n}\r\n"]
    casos << ["multilinea con comentario", "{\n  \"preloadScript\": [\n    \"a.rb\" // el mio\n  ],\n  \"windowTitle\": \"http://x//y\"\n}\n"]
    # Falso positivo del issue P0: la entrada solo aparece comentada. El
    # instalador debe anadir la entrada real a la clave activa.
    casos << ["entrada solo en comentario", "{\n  // \"P2P/p2p_preload.rb\"\n  \"vsync\": false\n}\n"]
    casos << ["entrada en bloque comentado", "{\n  /* \"P2P/p2p_preload.rb\" */\n  \"vsync\": false\n}\n"]
    casos
  end
end
