# Pegar el codigo del amigo (fallo "Con Control+V, con el codigo de tu amigo,
# no funciona") y "Online aparece pero no hace nada".
#
# Reproduce lo que pasa en el juego:
#   * La caja de texto (054 - TextEntry.rb:754-785) solo lee Input.gets; en
#     mkxp-z 1.3.0 eso son eventos SDL_TEXTINPUT y Ctrl+V no genera ninguno.
#     PegarCajaJuego imita ese update: sin el enganche, Ctrl+V no hace nada.
#   * Lo copiado de WhatsApp/Discord/navegador: mensaje alrededor, espacios
#     duros, zero-width, \r\n, comillas, codigo partido en dos lineas.
#   * Win32API de mkxp-z (MiniFFI) devuelve enteros sin signo: handles y
#     punteros >= 0x80000000.

# Window_TextEntry_Keyboard reducido a lo que importa (054 - TextEntry.rb:
# 72-76 text=, 159-200 Window_TextEntry, 754-785 update).
class PegarHelper
  attr_accessor :cursor, :text
  def initialize(text)
    @text = text
    @cursor = text.size
  end
end

class PegarCajaJuego
  class << self
    attr_accessor :gets_text
  end

  def initialize(text)
    @helper = PegarHelper.new(text)
  end

  def text
    @helper.text
  end

  def text=(value)
    @helper.text = value
  end

  def helper
    @helper
  end

  # Como el original: solo inserta lo que llega por Input.gets.
  def update
    string = PegarCajaJuego.gets_text.to_s
    PegarCajaJuego.gets_text = ""
    string.split("").each do |c|
      @helper.text = @helper.text[0, @helper.cursor] + c + @helper.text[@helper.cursor..-1].to_s
      @helper.cursor += 1
    end
  end
end

# Input de mkxp-z para las teclas: pressex?/triggerex? con codigos virtuales.
class PegarTeclas
  def initialize(pressed, triggered)
    @pressed = pressed
    @triggered = triggered
  end

  def pressex?(key)
    @pressed.include?(key)
  end

  def triggerex?(key)
    @triggered.include?(key)
  end
end

class PegarPortapapeles
  attr_accessor :text, :written, :reads

  def initialize(text = nil)
    @text = text
    @written = []
    @reads = 0
  end

  def read
    @reads += 1
    @text
  end

  def write(value)
    @written << value
    @text = value
    true
  end
end

# Runtime de verdad (pick_code, own_code?) sin red.
class PegarRuntime < P2P::Runtime
  attr_reader :joined, :accepted, :hosts
  attr_accessor :waiting, :guest_code, :host_code

  def initialize
    super(:log => proc { |line| (@lines ||= []) << line }, :scripts_path => "no")
    @hosts = 0
    @waiting = false
  end

  def lines
    @lines || []
  end

  def link_join(text)
    code, info, problem = pick_code(text, P2P::LinkCode::HOST)
    return link_error(problem) unless code
    version = P2P::LinkCode.version_error(info)
    return link_error(version) if version
    @joined = code
    remember_own(@guest_code)
    @guest_code
  end

  def link_host
    @hosts += 1
    remember_own(@host_code)
    @waiting = true
    @host_code
  end

  def link_waiting_code?
    @waiting
  end

  def link
    code = @host_code
    o = Object.new
    (class << o; self; end).send(:define_method, :code) { code }
    o
  end

  def link_accept(text)
    code, info, problem = pick_code(text, P2P::LinkCode::GUEST)
    return link_error(problem) unless code
    @accepted = code
    true
  end

  def status
    "estado"
  end

  public :remember_own if private_method_defined?(:remember_own)
end

class TestPegar < TinyTest::Case
  SECRET_A = "\001\002\003\004\005\006"
  SECRET_B = "\011\012\013\014\015\016"
  SECRET_C = "\021\022\023\024\025\026"

  def setup
    @host_code = P2P::LinkCode.encode(P2P::LinkCode::HOST, "88.1.1.1", 50001,
                                      "192.168.1.10", 40000, SECRET_A)
    @guest_code = P2P::LinkCode.encode(P2P::LinkCode::GUEST, "95.2.2.2", 50002,
                                       "10.0.0.20", 40001, SECRET_B)
    @otro_host = P2P::LinkCode.encode(P2P::LinkCode::HOST, "77.3.3.3", 50003,
                                      "192.168.0.5", 40002, SECRET_C)
    @logs = []
    @shown = []
    @saved_input = P2P::Clipboard.instance_variable_get(:@input)
    @saved_api = P2P::Clipboard.instance_variable_get(:@api_class)
    # Sin Input.clipboard: va por Win32. (respond_to?: el test tambien se
    # ejecuta contra el codigo anterior para ver que fallaba.)
    P2P::Clipboard.input = Object.new if P2P::Clipboard.respond_to?(:input=)
    P2P::Clipboard.log = proc { |line| @logs << line } if P2P::Clipboard.respond_to?(:log=)
    PegarCajaJuego.gets_text = ""
    FakeWinsock.reset!
  end

  def teardown
    if P2P::Clipboard.respond_to?(:input=)
      P2P::Clipboard.input = @saved_input
      P2P::Clipboard.api_class = @saved_api
      P2P::Clipboard.log = nil
    end
    if defined?(P2P::Paste)
      P2P::Paste.finish
      P2P::Paste.keys = nil
    end
    FakeWinsock.reset!
  end

  # Lo que llega al copiar el mensaje del amigo en WhatsApp (UTF-8).
  def mensaje_whatsapp(code)
    nbsp = "\302\240"
    zwsp = "\342\200\213"
    "[18:02, 1/12/2026] Pablo: \302\241Ah\303\255 va mi c\303\263digo!\r\n" +
      "\302\253#{code.gsub('-', nbsp + '-' + zwsp)}\302\273 \360\237\230\216\r\n"
  end

  def utf16(text)
    text.unpack("U*").pack("v*") + "\0\0"
  end

  # --- LinkCode.scan ----------------------------------------------------------

  def test_el_codigo_dentro_de_un_mensaje_no_se_aceptaba
    # Antes: decode exige el texto exacto; con el mensaje alrededor, nil.
    assert_nil(P2P::LinkCode.decode(mensaje_whatsapp(@host_code)))
    found = P2P::LinkCode.scan(mensaje_whatsapp(@host_code))
    assert_equal(1, found.size)
    assert_equal(@host_code, found[0][0])
    assert_equal(P2P::LinkCode::HOST, found[0][1][:kind])
  end

  def test_codigo_partido_minusculas_y_comillas
    partido = "\"" + @host_code[0, 19].downcase + "\r\n" + @host_code[20..-1] + "\""
    assert_equal([@host_code], P2P::LinkCode.scan(partido).map { |c, i| c })
    sin_guiones = "codigo:" + @guest_code.delete("-") + "."
    assert_equal([@guest_code], P2P::LinkCode.scan(sin_guiones).map { |c, i| c })
    con_espacios = @guest_code.tr("-", " ")
    assert_equal([@guest_code], P2P::LinkCode.scan(con_espacios).map { |c, i| c })
  end

  def test_varios_codigos_y_ninguno
    dos = "el tuyo #{@host_code} y el mio #{@guest_code}"
    assert_equal([@host_code, @guest_code], P2P::LinkCode.scan(dos).map { |c, i| c })
    assert_equal([], P2P::LinkCode.scan("hola que tal, ahora te lo paso"))
    assert_equal([], P2P::LinkCode.scan(""))
    assert_equal([], P2P::LinkCode.scan(nil))
    roto = @host_code.sub(/^./, @host_code[0, 1] == "Z" ? "Y" : "Z")
    assert_equal([], P2P::LinkCode.scan("toma #{roto}"))
  end

  # --- Clipboard: Win32API sin signo y CF_UNICODETEXT -------------------------

  # WhatsApp/Discord/Chrome ponen CF_UNICODETEXT. Handles y punteros por
  # encima de 0x80000000, como los devuelve MiniFFI (ULONG2NUM).
  def portapapeles_win32(texto_utf8, formatos = [13])
    data = utf16(texto_utf8)
    handle = 0xC0001234
    ptr = 0x8F00A000
    llamadas = []
    @llamadas = llamadas
    Win32API.define("OpenClipboard") { |hwnd| 1 }
    Win32API.define("CloseClipboard") { 1 }
    Win32API.define("IsClipboardFormatAvailable") { |f| formatos.include?(f) ? 1 : 0 }
    Win32API.define("GetClipboardData") do |f|
      llamadas << [:get, f]
      formatos.include?(f) ? handle : 0
    end
    Win32API.define("GlobalLock") { |h| llamadas << [:lock, h]; h == handle ? ptr : 0 }
    Win32API.define("GlobalUnlock") { |h| llamadas << [:unlock, h]; 1 }
    Win32API.define("GlobalSize") { |h| h == handle ? data.size : 0 }
    Win32API.define("lstrlenA") { |p| 0 }
    Win32API.define("RtlMoveMemory") do |dest, src, len|
      llamadas << [:move, src, len]
      if src == ptr && dest.is_a?(String)
        dest[0, len] = data[0, len]
      end
      1
    end
  end

  def test_lee_cf_unicodetext_con_punteros_sin_signo
    portapapeles_win32(mensaje_whatsapp(@host_code))
    texto = P2P::Clipboard.read
    assert(texto, "no leyo nada: #{P2P::Clipboard.last_error}")
    assert_equal([@host_code], P2P::LinkCode.scan(texto).map { |c, i| c })
    assert(@llamadas.include?([:get, 13]), "deberia pedir CF_UNICODETEXT")
    assert(@llamadas.include?([:lock, 0xC0001234]), "el handle sin signo debe volver tal cual")
    assert(@llamadas.include?([:unlock, 0xC0001234]))
    move = @llamadas.find { |c| c[0] == :move }
    assert_equal(0x8F00A000, move[1], "el puntero va como numero sin signo")
  end

  def test_solo_cf_text_tambien_vale
    texto = "Codigo: #{@guest_code}\r\n"
    portapapeles_win32("", [1])
    Win32API.define("GlobalSize") { |h| texto.size + 1 }
    Win32API.define("RtlMoveMemory") do |dest, src, len|
      dest[0, len] = (texto + "\0")[0, len] if dest.is_a?(String)
      1
    end
    assert_equal(texto, P2P::Clipboard.read)
  end

  def test_portapapeles_ocupado_queda_en_el_log
    Win32API.define("OpenClipboard") { |hwnd| 0 }
    assert_nil(P2P::Clipboard.read)
    assert_include(P2P::Clipboard.last_error, "OpenClipboard")
    assert(@logs.any? { |l| l.include?("portapapeles") && l.include?("OpenClipboard") },
           "falta el detalle en el log: #{@logs.inspect}")
  end

  def test_usa_input_clipboard_de_mkxp_z_si_existe
    sdl = Object.new
    texto = mensaje_whatsapp(@host_code)
    (class << sdl; self; end).send(:define_method, :clipboard) { texto }
    P2P::Clipboard.input = sdl
    Win32API.define("OpenClipboard") { |hwnd| raise "no deberia usar Win32" }
    assert_equal([@host_code], P2P::LinkCode.scan(P2P::Clipboard.read).map { |c, i| c })
  end

  # --- Ctrl+V en la caja del juego --------------------------------------------

  def ctrl_v
    PegarTeclas.new([0x11], [0x56])
  end

  def test_teclas_de_pegar
    assert(P2P::Paste.key_triggered?(ctrl_v))
    assert(P2P::Paste.key_triggered?(PegarTeclas.new([0x10], [0x2D])), "Mayus+Insert")
    assert(!P2P::Paste.key_triggered?(PegarTeclas.new([], [0x56])), "solo V no pega")
    assert(!P2P::Paste.key_triggered?(PegarTeclas.new([0x11], [])))
    roto = Object.new
    def roto.pressex?(k); raise ArgumentError, "x"; end
    def roto.triggerex?(k); raise ArgumentError, "x"; end
    assert(!P2P::Paste.key_triggered?(roto))
  end

  # Caja del juego con el enganche de verdad (P2P::Paste.install_hook).
  class CajaEnganchada < PegarCajaJuego; end

  # Menu con una caja que imita la del juego. Cada elemento de frames es un
  # frame: :ctrl_v (el jugador pulsa Ctrl+V), un String (lo que teclea) o un
  # Proc (algo que pasa fuera del juego, p. ej. copiar en WhatsApp).
  def menu_con_caja(runtime, clipboard, frames, klass = CajaEnganchada)
    P2P::Paste.install_hook(klass) unless klass == PegarCajaJuego
    shown = @shown
    prompts = []
    @prompts = prompts
    prompt = proc do |message, prefill, kind|
      prompts << [message, prefill]
      caja = klass.new(prefill.to_s)
      frames.each do |frame|
        if frame == :ctrl_v
          P2P::Paste.keys = PegarTeclas.new([0x11], [0x56])
          caja.update
          P2P::Paste.keys = PegarTeclas.new([], [])
        elsif frame.is_a?(Proc)
          frame.call
        else
          PegarCajaJuego.gets_text = frame
          caja.update
        end
      end
      caja.text
    end
    P2P::MenuModel.new(runtime, :prompt => prompt, :clipboard => clipboard,
                       :show => proc { |m| shown << m },
                       :log => proc { |l| (@logs ||= []) << l },
                       :choose => @choose)
  end

  def runtime
    r = PegarRuntime.new
    r.guest_code = @guest_code
    r.host_code = @host_code
    r
  end

  # Antes del arreglo: la caja del juego sin enganche ignora Ctrl+V y el
  # jugador acaba con la caja vacia ("codigo vacio").
  def test_sin_enganche_ctrl_v_no_hacia_nada
    r = runtime
    clip = PegarPortapapeles.new(nil)
    copiar = proc { clip.text = mensaje_whatsapp(@otro_host) }
    viejo = proc { |message, prefill|
      caja = PegarCajaJuego.new(prefill.to_s)
      copiar.call
      caja.update # frame con Ctrl+V: Input.gets no trae nada
      caja.text
    }
    assert_equal("", viejo.call("x", ""))
  end

  def test_ctrl_v_pega_el_codigo_limpio_desde_un_mensaje
    r = runtime
    clip = PegarPortapapeles.new(nil)
    # La caja se abre vacia; el jugador copia en WhatsApp y pulsa Ctrl+V.
    copiar = proc { clip.text = mensaje_whatsapp(@otro_host) }
    model = menu_con_caja(r, clip, [copiar, :ctrl_v])
    model.send(:online_join)
    assert_equal("", @prompts[0][1], "no habia nada que pre-rellenar")
    assert_equal(@otro_host, r.joined, "status: #{model.status}")
    assert_equal([@guest_code], clip.written, "el codigo de vuelta se copia")
  end

  def test_enganche_solo_actua_en_nuestras_cajas_y_deja_el_cursor_al_final
    klass = Class.new(PegarCajaJuego)
    assert(P2P::Paste.install_hook(klass))
    assert(P2P::Paste.install_hook(klass), "idempotente")
    caja = klass.new("")
    clip = PegarPortapapeles.new("toma: #{@otro_host}")
    P2P::Paste.keys = PegarTeclas.new([0x11], [0x56])
    # Otra caja del juego (sin sesion de pegado): update original.
    PegarCajaJuego.gets_text = "ab"
    caja.update
    assert_equal("ab", caja.text)
    assert_equal(0, clip.reads)
    P2P::Paste.start(P2P::LinkCode::HOST, clip, runtime)
    caja.update
    assert_equal(@otro_host, caja.text)
    assert_equal(@otro_host.size, caja.helper.cursor, "el cursor queda al final")
  ensure
    P2P::Paste.keys = nil
  end

  def test_caja_vacia_usa_el_codigo_copiado_con_la_caja_abierta
    r = runtime
    clip = PegarPortapapeles.new(nil)
    copiar = proc { clip.text = "#{@otro_host}\r\n" }
    model = menu_con_caja(r, clip, [copiar]) # Intro sin Ctrl+V
    model.send(:online_join)
    assert_equal(@otro_host, r.joined, "status: #{model.status}")
  end

  def test_pre_relleno_desde_un_mensaje
    r = runtime
    clip = PegarPortapapeles.new(mensaje_whatsapp(@otro_host))
    model = menu_con_caja(r, clip, [])
    model.send(:online_join)
    assert_equal(@otro_host, @prompts[0][1])
    assert_equal(@otro_host, r.joined)
  end

  def test_portapapeles_vacio_lo_explica
    r = runtime
    clip = PegarPortapapeles.new("")
    model = menu_con_caja(r, clip, [:ctrl_v])
    model.send(:online_join)
    assert_equal("codigo vacio", model.status)
    assert_equal(1, @shown.size, "deberia explicar por que no pego: #{@shown.inspect}")
    assert_include(@shown[0], "vacio")
  end

  def test_tu_propio_codigo_lo_explica
    r = runtime
    r.remember_own(@otro_host) # este juego ya genero ese codigo
    clip = PegarPortapapeles.new("mi sala: #{@otro_host}")
    model = menu_con_caja(r, clip, [:ctrl_v])
    model.send(:online_join)
    assert_nil(r.joined)
    assert_include(@shown.join(" | "), "tu propio codigo")
  end

  def test_codigo_de_vuelta_al_unirse_lo_explica
    r = runtime
    clip = PegarPortapapeles.new(@guest_code)
    model = menu_con_caja(r, clip, [:ctrl_v])
    model.send(:online_join)
    assert_include(@shown.join(" | "), "codigo de VUELTA")
    # Escribirlo a mano tambien da el motivo claro.
    model = menu_con_caja(r, PegarPortapapeles.new(""), [@guest_code])
    model.send(:online_join)
    assert_include(model.status, "codigo de VUELTA")
  end

  def test_sin_codigo_en_lo_copiado_lo_explica
    r = runtime
    clip = PegarPortapapeles.new("vale, ahora te lo paso")
    model = menu_con_caja(r, clip, [:ctrl_v])
    model.send(:online_join)
    assert_include(@shown.join(" | "), "ningun codigo de PokePeer")
  end

  def test_portapapeles_ilegible_lo_explica_y_lo_registra
    r = runtime
    Win32API.define("OpenClipboard") { |hwnd| 0 }
    model = menu_con_caja(r, P2P::Clipboard, [:ctrl_v])
    model.send(:online_join)
    assert_include(@shown.join(" | "), "no se pudo leer el portapapeles")
    assert(@logs.any? { |l| l.include?("OpenClipboard") }, @logs.inspect)
  end

  def test_anfitrion_pega_el_codigo_de_vuelta_desde_un_mensaje
    r = runtime
    clip = PegarPortapapeles.new(nil)
    copiar = proc { clip.text = "ok, el mio:\r\n#{@guest_code.downcase}" }
    model = menu_con_caja(r, clip, [copiar, :ctrl_v])
    model.send(:online_host)
    assert_equal([@host_code], clip.written[0, 1], "el codigo de sala se copia al crear")
    assert_equal(@guest_code, r.accepted, "status: #{model.status}")
  end

  def test_anfitrion_con_su_propio_codigo_en_el_portapapeles
    r = runtime
    clip = PegarPortapapeles.new(nil)
    model = menu_con_caja(r, clip, [:ctrl_v])
    model.send(:online_host) # crea la sala: el portapapeles tiene SU codigo
    assert_equal("", @prompts[0][1], "no debe pre-rellenar con su propio codigo")
    assert_include(@shown.join(" | "), "tu propio codigo")
    assert_nil(r.accepted)
  end

  # --- Sala abierta: ya no es una trampa ---------------------------------------

  def test_sala_abierta_deja_crear_otra_o_copiar_el_codigo
    r = runtime
    r.waiting = true
    elegidas = []
    @choose = proc { |message, options| elegidas << [message, options]; 1 }
    model = menu_con_caja(r, PegarPortapapeles.new(nil), [])
    model.send(:online_host)
    assert_equal(1, elegidas.size, "deberia preguntar que hacer con la sala abierta")
    assert_include(elegidas[0][0], @host_code)
    assert_equal(P2P::MenuModel::HOST_OPTIONS, elegidas[0][1])
    assert_equal(1, r.hosts, "Crear sala nueva no creo la sala")
    clip = PegarPortapapeles.new(nil)
    @choose = proc { |message, options| 2 }
    model = menu_con_caja(r, clip, [])
    model.send(:online_host)
    assert_equal([@host_code], clip.written)
    assert_equal(0, @prompts.size, "copiar no debe abrir la caja")
    @choose = proc { |message, options| 3 }
    model = menu_con_caja(r, clip, [])
    model.send(:online_host)
    assert_include(model.status, "Sala abierta")
  end

  # --- La caja deja escribir aunque otra pantalla apagara la entrada de texto --

  def test_caja_activa_input_text_input_y_lo_restaura
    return unless defined?(P2POnlineMenu)
    saved_rt = P2P::Runtime.instance_variable_get(:@instance)
    P2P::Runtime.instance_variable_set(:@instance, MenuApiRuntime.new)
    class << Input
      attr_accessor :text_input
    end
    Input.text_input = false # 234 - DP Scripting Utilities.rb:84
    $p2p_text_input_seen = nil
    class << Kernel
      alias_method :p2p_test_free_text, :pbMessageFreeText
      def pbMessageFreeText(*args)
        $p2p_text_input_seen = Input.text_input
        p2p_test_free_text(*args)
      end
    end
    begin
      scene = P2POnlineMenu.new(Scene_Map.new)
      Kernel.pb_message_index = 3 # Unirse por IP:puerto
      scene.instance_variable_get(:@command).index = P2P::MenuModel::COMMANDS.index("Combatir")
      Input.triggers = [Input::C]
      scene.update
      assert_equal(true, $p2p_text_input_seen, "la caja se abrio sin entrada de texto")
      assert_equal(false, Input.text_input, "no se restauro el valor anterior")
    ensure
      class << Kernel
        alias_method :pbMessageFreeText, :p2p_test_free_text
      end
      Kernel.pb_message_index = nil
      Input.text_input = nil
      Input.triggers = []
      P2P::Runtime.instance_variable_set(:@instance, saved_rt)
    end
  end

  # --- Secuencia del p2p.log real de Windows (beta.3) --------------------------
  #   16:14:34 crear sala online ... codigo de sala listo (se copia)
  #   16:16:20 unirse online: abriendo enlace   <- con SU PROPIO codigo
  #   16:16:21 codigo de vuelta listo
  #   16:16:26 P2POnlineMenu: main end           <- sin rastro de los enlaces
  # Antes: el prompt de unirse salia relleno con el propio codigo
  # (clipboard_code(HOST) lo aceptaba), link_join no lo detectaba, reset_all
  # cerraba EN SILENCIO la sala propia y el invitado quedaba intentando
  # conectar consigo mismo.
  def test_secuencia_del_log_crear_unirse_con_el_propio_codigo_y_volver
    FakeNet.reset!
    a = FakeNet.machine("A", "192.168.18.10", "88.1.1.1")
    FakeNet.current = a
    lines = []
    r = P2P::Runtime.new(:log => proc { |l| lines << l }, :scripts_path => "no",
                         :link_opts => { :stun_servers => TestLink::STUNS,
                                         :local_ip => a.private_ip })
    clip = PegarPortapapeles.new(nil)
    shown = []
    prompts = []
    # El jugador acepta lo que salga en la caja (Intro) o pulsa Ctrl+V.
    enter = proc { |message, prefill, kind| prompts << prefill; prefill }
    model = P2P::MenuModel.new(r, :prompt => enter, :clipboard => clip,
                               :show => proc { |m| shown << m })
    model.send(:online_host) # Crear sala online
    propio = r.link.code
    assert(propio, "sin codigo de sala: #{r.last_error}")
    assert_equal([propio], clip.written, "el codigo de sala se copia")
    assert(r.link_waiting_code?)
    model.send(:online_join) # Unirse online, con su propio codigo en el portapapeles
    assert_equal("", prompts.last, "la caja de unirse no debe rellenarse con el propio codigo")
    assert_equal("codigo vacio", model.status)
    assert(r.link_waiting_code?, "la sala propia se cerro")
    # Escribiendolo/pegandolo a mano: rechazado con motivo y sin cerrar nada.
    pegar_propio = proc { |message, prefill, kind| propio }
    model = P2P::MenuModel.new(r, :prompt => pegar_propio, :clipboard => clip,
                               :show => proc { |m| shown << m })
    model.send(:online_join)
    assert_include(model.status, "tu propio codigo")
    assert(r.link_waiting_code?, "rechazar el propio codigo no debe cerrar la sala")
    assert_equal(:host, r.link.role)
    assert(lines.none? { |l| l.include?("unirse online: abriendo enlace") }, "se unio a si mismo")
    # Salir del menu: queda registrado lo que sigue abierto.
    assert_include(r.describe, "enlace host en estado wait_code")
    # Unirse de verdad a otra sala con la propia esperando: se cancela y
    # se registra.
    otro = P2P::LinkCode.encode(P2P::LinkCode::HOST, "95.2.2.2", 50002,
                                "10.0.0.20", 40001, SECRET_C)
    assert(r.link_join(otro), r.last_error.to_s)
    assert(lines.any? { |l| l.include?("enlace host cerrado (estado wait_code): se une a otra sala") },
           "no se registro la cancelacion de la sala propia: #{lines.inspect}")
    assert_equal(:guest, r.link.role)
    r.leave
  ensure
    FakeWinsock.reset!
  end

  # Tras eso, volver a la recepcionista y elegir Online abre el menu: ningun
  # enlace vivo en Runtime lo bloquea, y cada paso deja linea en el log.
  def test_volver_a_elegir_online_tras_salir_del_menu
    return unless defined?(P2POnlineMenu) && defined?(NpcFakeInterpreter)
    pedidos = []
    log = []
    saved_log = P2P::Npc.method(:log)
    (class << P2P::Npc; self; end).send(:define_method, :log) { |m| log << m }
    P2P::Npc.on_online = proc { |origen| pedidos << origen }
    P2P::Npc.install(NpcFakeInterpreter)
    saved_map = $game_map
    $game_map = NpcFakeMap.new(10, "Centro Pokemon", { 8 => NpcFakeEvent.new("campesinaw") })
    choices = ["Recordar movimiento", "Niveles de los lideres", "Exportar equipo"]
    list = [NpcEventCommand.new(101, 0, ["Hola"]), NpcEventCommand.new(102, 0, [choices, 0]),
            NpcEventCommand.new(404, 0, []), NpcEventCommand.new(0, 0, [])]
    begin
      NpcFakeInterpreter.choose = proc { |cmds| cmds.index("Online") }
      2.times do
        i = NpcFakeInterpreter.new
        i.setup(list, 8, 10)
        i.command_101
      end
      assert_equal(2, pedidos.size, "la segunda vez Online no pidio el menu")
      assert_equal(2, log.select { |l| l.include?("Online ofrecida") }.size)
      # Otra opcion: queda en el log por que no se abre el menu.
      NpcFakeInterpreter.choose = proc { |cmds| 0 }
      i = NpcFakeInterpreter.new
      i.setup(list, 8, 10)
      i.command_101
      assert_equal(2, pedidos.size)
      assert(log.any? { |l| l.include?("se eligio otra opcion (indice 0") }, log.inspect)
      # Mismas opciones en otra NPC: tambien queda en el log.
      $game_map.events[9] = NpcFakeEvent.new("enfermera")
      i = NpcFakeInterpreter.new
      i.setup(list, 9, 10)
      i.command_101
      assert(log.any? { |l| l.include?("no es campesinaw") }, log.inspect)
    ensure
      (class << P2P::Npc; self; end).send(:define_method, :log) { |m| saved_log.call(m) }
      P2P::Npc.on_online = nil
      $game_map = saved_map
    end
  end

  def test_fuentes_sin_apis_prohibidas
    ["src/p2p/menu.rb", "src/p2p/link.rb", "src/p2p/runtime.rb"].each do |f|
      src = File.read(File.join($P2P_ROOT, f))
      assert_nil(src[/require_relative|Thread\.new|Marshal\.|JSON|force_encoding\(|each_char|\.encoding\b/],
                 "#{f} usa una API que no existe o no se permite en el juego")
    end
  end
end
