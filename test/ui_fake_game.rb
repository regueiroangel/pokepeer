# Prueba de humo de la pantalla nueva del menu Online (ui.rb) con clases
# graficas FALSAS de RGSS. Se ejecuta en un subproceso (test_ui.rb) para que
# Sprite/Bitmap no existan en el resto de la suite, que prueba el menu con
# las ventanas de siempre. Imprime "UI-OK <paso>" por cada paso superado.
# Uso: ruby test/ui_fake_game.rb   (desde cualquier carpeta)
$LOAD_PATH.unshift(File.dirname(__FILE__))
require "test_helper"

module FakeGfx
  class << self
    attr_accessor :sprites, :bitmaps, :viewports
  end
  self.sprites = []
  self.bitmaps = []
  self.viewports = []

  def self.alive(list)
    list.reject { |o| o.disposed? }.size
  end
end

class Color
  attr_accessor :red, :green, :blue, :alpha
  def initialize(r = 0, g = 0, b = 0, a = 255)
    @red, @green, @blue, @alpha = r, g, b, a
  end
end

class Tone
  def initialize(*args); end
end

class Rect
  attr_accessor :x, :y, :width, :height
  def initialize(x = 0, y = 0, w = 0, h = 0)
    set(x, y, w, h)
  end

  def set(x, y, w, h)
    @x, @y, @width, @height = x, y, w, h
    self
  end
end

class Font
  attr_accessor :name, :size, :color, :bold
  def initialize
    @size = 24
    @color = Color.new
  end
end

class Bitmap
  attr_reader :width, :height, :font, :texts, :path

  # Bitmap.new(ancho, alto) o Bitmap.new(ruta) (lee el tamano del PNG).
  def initialize(*args)
    @font = Font.new
    @texts = []
    if args.size == 1
      @path = args[0].to_s
      raise "Bitmap: no existe #{@path}" unless File.exist?(@path)
      data = File.open(@path, "rb") { |f| f.read(32) }
      @width, @height = data[16, 8].unpack("NN")
    else
      @width, @height = args[0].to_i, args[1].to_i
    end
    raise ArgumentError, "Bitmap vacio #{@width}x#{@height}" if @width <= 0 || @height <= 0
    @disposed = false
    FakeGfx.bitmaps << self
  end

  def rect
    Rect.new(0, 0, @width, @height)
  end

  def check!
    raise "Bitmap usado despues de dispose" if @disposed
  end

  def fill_rect(*args)
    check!
    raise ArgumentError, "fill_rect sin color" unless args.last.is_a?(Color)
  end

  def clear
    check!
    @texts = []
  end

  def blt(x, y, src, rect, opacity = 255)
    check!
    raise "blt de un bitmap liberado" if src.disposed?
  end

  def text_size(text)
    Rect.new(0, 0, text.to_s.scan(/./mu).size * (@font.size.to_i / 2 + 1), @font.size.to_i)
  end

  def draw_text(*args)
    check!
    text = args.size >= 5 ? args[4] : args[1]
    @texts << text.to_s
  end

  def dispose
    @disposed = true
  end

  def disposed?
    @disposed
  end
end

class Viewport
  attr_accessor :z, :rect
  def initialize(*args)
    @rect = Rect.new(*args)
    @z = 0
    @disposed = false
    FakeGfx.viewports << self
  end

  def dispose
    @disposed = true
  end

  def disposed?
    @disposed
  end
end

class Sprite
  attr_accessor :x, :y, :z, :ox, :oy, :zoom_x, :zoom_y, :angle, :opacity,
                :visible, :color, :tone, :viewport
  attr_reader :bitmap, :src_rect

  def initialize(viewport = nil)
    @viewport = viewport
    @x = @y = @z = @ox = @oy = @angle = 0
    @zoom_x = @zoom_y = 1.0
    @opacity = 255
    @visible = true
    @src_rect = Rect.new
    @disposed = false
    FakeGfx.sprites << self
  end

  def bitmap=(value)
    raise "Sprite#bitmap= con un bitmap liberado" if value && value.disposed?
    @bitmap = value
    @src_rect = value ? value.rect : Rect.new
  end

  def opacity=(value)
    @opacity = [[value.to_i, 0].max, 255].min
  end

  def dispose
    @disposed = true
  end

  def disposed?
    @disposed
  end
end

module Graphics
  class << self
    attr_accessor :frames
    def width; 512; end
    def height; 384; end
    def update
      @frames = (@frames || 0) + 1
    end
    def freeze; end
    def transition(*args); end
  end
end

# Teclas: una cola de pulsaciones; cada Input.update avanza un frame.
module Input
  DOWN = 2
  LEFT = 4
  RIGHT = 6
  UP = 8
  A = 11
  B = 12
  C = 13
  F7 = 27
  class << self
    attr_accessor :script
    def update
      @current = (@script || []).shift
    end
    def trigger?(button)
      @current == button
    end
    def repeat?(button)
      @current == button
    end
    # Unos frames vacios delante: los dialogos no aceptan teclas mientras
    # aparecen (8 frames).
    def press(*buttons)
      @script = [nil] * 10
      buttons.each { |b| @script << nil << b }
      @script << nil
    end

    def pending?
      !(@script || []).empty?
    end
  end
end

# Funciones del juego que usa la pantalla (firmas de Pokemon Z v2.18).
$se = []
def pbSetSystemFont(bitmap); bitmap.font.size = 29; end
def pbSetSmallFont(bitmap); bitmap.font.size = 25; end
def pbDrawShadowText(bitmap, x, y, w, h, string, base, shadow = nil, align = 0)
  raise ArgumentError, "pbDrawShadowText sin Color" unless base.is_a?(Color)
  bitmap.draw_text(x, y, w, h, string, align)
end
def pbPlayCursorSE; $se << :cursor; end
def pbPlayDecisionSE; $se << :decision; end
def pbPlayCancelSE; $se << :cancel; end

class Scene_Map
  def update; end
end

class Window_CommandPokemon
  attr_accessor :x, :y, :index
  def initialize(commands, width = nil)
    raise "con la pantalla nueva no se crean ventanas"
  end
end

class Window_UnformattedTextPokemon
  def initialize(text = "")
    raise "con la pantalla nueva no se crean ventanas"
  end
end

module Kernel
  def self.pbMessage(*args)
    raise "con la pantalla nueva los dialogos son propios (pbMessage: #{args[0]})"
  end
end

def ui_step(name)
  puts "UI-OK #{name}"
  STDOUT.flush
end

def ui_fail(message)
  puts "UI-FALLO #{message}"
  exit 1
end

# El arte se busca en P2P/gfx relativo a la carpeta del juego: la del kit.
Dir.chdir(File.join($P2P_ROOT, "dist"))
load File.join($P2P_ROOT, "src/p2p/ui.rb")
load File.join($P2P_ROOT, "src/p2p/menu.rb")
ui_fail("P2P::UI no se puede montar: faltan #{P2P::UI.missing_gfx.inspect}") unless P2P::UI.available?
ui_step("disponible")

class UiStubSession
  attr_accessor :state, :peer, :latency
  def initialize
    @state = :connected
    @peer = { "name" => "Serena", "trainertype" => 3, "gender" => 1, "mod" => P2P::MOD_VERSION }
    @latency = 41
  end

  def connected?
    @state == :connected
  end
end

class UiStubRuntime
  attr_accessor :session, :link, :mode, :server, :status
  def initialize
    @status = "sin conexion"
  end
end

runtime = UiStubRuntime.new
view = P2P::UI::MenuView.new(P2P::MenuModel::COMMANDS, runtime, "9.9.9")
30.times { view.update }
ui_fail("no termina la entrada") unless view.ready?
ui_step("entrada")

Input.press(Input::DOWN, Input::DOWN)
while Input.pending?
  Input.update
  view.update
end
ui_fail("el cursor no baja (indice #{view.index})") unless view.index == 2
Input.press(Input::DOWN)
while Input.pending?
  Input.update
  view.update
end
ui_fail("el cursor no da la vuelta (indice #{view.index})") unless view.index == 0
ui_fail("sin sonido de cursor") unless $se.include?(:cursor)
ui_step("cursor")

view.message = "Reto enviado a Serena. Esperando respuesta..."
view.update
ui_fail("la barra no ensena el mensaje") unless view.message.to_s.include?("Reto enviado")
ui_step("mensaje")

runtime.session = UiStubSession.new
10.times { view.update }
ui_fail("estado #{P2P::UI.link_state(runtime)}") unless P2P::UI.link_state(runtime) == :connected
ui_step("conectado")

ticker = proc { view.update(false) }
Input.press(Input::DOWN, Input::C)
choice = P2P::UI::Picker.run("Como quieres conectar?", P2P::MenuModel::CONNECT_OPTIONS, ticker)
ui_fail("Picker devolvio #{choice}") unless choice == 1
Input.press(Input::B)
choice = P2P::UI::Picker.run("Tu sala sigue abierta. Tu codigo:\nABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789",
                             P2P::MenuModel::HOST_OPTIONS, ticker)
ui_fail("cancelar no devuelve la ultima (#{choice})") unless choice == P2P::MenuModel::HOST_OPTIONS.size - 1
ui_step("picker")

Input.press(Input::C)
P2P::UI::Notice.run("Tu codigo de sala (ya esta copiado):\nABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789\n" +
                    "Mandaselo a tu amigo por chat.", ticker)
ui_step("notice")

view.dispose
vivos = FakeGfx.alive(FakeGfx.sprites)
ui_fail("quedan #{vivos} sprites sin liberar") unless vivos == 0
ui_fail("quedan viewports sin liberar") unless FakeGfx.alive(FakeGfx.viewports) == 0
ui_fail("quedan bitmaps sin liberar") unless FakeGfx.alive(FakeGfx.bitmaps) == 0
ui_step("dispose")

# Escena completa: P2POnlineMenu monta la pantalla nueva, Combatir sin
# conexion abre el Picker de conexion (no pbMessage) y "Volver" no conecta.
class << P2P::Runtime
  def instance
    @ui_stub ||= UiStubRuntime.new
  end
end
class UiStubRuntime
  def leave; true; end
  def respond_to?(name, all = false)
    return false if name.to_s == "describe"
    super
  end
end
previous = Scene_Map.new
$scene = nil
menu = P2POnlineMenu.new(previous)
ui_fail("P2POnlineMenu no usa la pantalla nueva") unless menu.view
20.times { Input.update; menu.update }
volver = P2P::MenuModel::CONNECT_OPTIONS.index("Volver")
keys = [Input::C] + [nil] * 6 + [Input::DOWN] * volver + [Input::C]
Input.press(*keys)
while Input.pending?
  Input.update
  menu.update
end
ui_fail("Combatir sin conexion no explica que falta: #{menu.view.message.inspect} picker? #{$se.inspect[-80..-1]}") unless menu.view.message.to_s.include?("Sin conectar")
ui_step("escena")
Input.press(Input::B)
while Input.pending? && !$scene.equal?(previous)
  Input.update
  menu.update
end
ui_fail("X no vuelve al mapa") unless $scene.equal?(previous)
menu.dispose
ui_fail("la escena deja sprites vivos") unless FakeGfx.alive(FakeGfx.sprites) == 0
ui_step("salir")
puts "UI TODO OK"
