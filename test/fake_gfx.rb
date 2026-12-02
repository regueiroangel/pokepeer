# Clases graficas FALSAS de RGSS (Sprite, Bitmap, Viewport...) para las
# pruebas de humo de las pantallas propias en un subproceso: ui_fake_game.rb
# (menu Online) y hud_fake_game.rb (HUD del combate). Se cargan solo ahi para
# que Sprite/Bitmap no existan en el resto de la suite. Llevan la cuenta de
# lo que se crea para comprobar que todo se libera.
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
  attr_reader :width, :height, :font, :texts, :path, :blts, :fills

  # Bitmap.new(ancho, alto) o Bitmap.new(ruta) (lee el tamano del PNG).
  def initialize(*args)
    @font = Font.new
    @texts = []
    @blts = 0
    @fills = 0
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
    @fills += 1
  end

  def clear
    check!
    @texts = []
  end

  def blt(x, y, src, rect, opacity = 255)
    check!
    raise "blt de un bitmap liberado" if src.disposed?
    @blts += 1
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
