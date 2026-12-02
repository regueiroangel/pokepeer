# PokePeer - generador del arte pixel del menu Online (Ruby 1.8.7 compatible).
#
# Todo el arte de src/gfx/ sale de aqui: no se dibuja a mano ni se copia nada
# del juego. Es determinista (LCG propio, mismo resultado en 1.8.7 y 3.x), asi
# que regenerar no cambia ningun byte si no cambia el codigo.
#
# Se dibuja en un lienzo "logico" (un pixel de arte) y se guarda a 2x, que es
# la escala de los graficos del juego (pantallas de 256x192 de DS a 512x384).
#
# Uso:  ruby tools/gen_ui_art.rb            (escribe src/gfx y dist/P2P/gfx)
#       ruby tools/gen_ui_art.rb --preview  (ademas, preview.png con todo junto)
require "zlib"

module ArtGen
  ROOT = File.expand_path(File.join(File.dirname(__FILE__), ".."))
  OUT_DIRS = [File.join(ROOT, "src", "gfx"), File.join(ROOT, "dist", "P2P", "gfx")]
  SCALE = 2

  # ---------------------------------------------------------------------------
  # Lienzo RGBA minimo
  # ---------------------------------------------------------------------------
  class Canvas
    attr_reader :w, :h

    def initialize(w, h, color = nil)
      @w = w
      @h = h
      @px = Array.new(w * h) { color ? color.dup : [0, 0, 0, 0] }
    end

    def get(x, y)
      return nil if x < 0 || y < 0 || x >= @w || y >= @h
      @px[y * @w + x]
    end

    def set(x, y, c)
      return if x < 0 || y < 0 || x >= @w || y >= @h || c.nil?
      if c[3] >= 255
        @px[y * @w + x] = [c[0], c[1], c[2], 255]
      elsif c[3] > 0
        @px[y * @w + x] = ArtGen.over(@px[y * @w + x], c)
      end
    end

    # Igual que set pero envolviendo en horizontal (capas que se repiten).
    def set_wrap(x, y, c)
      set(x % @w, y, c)
    end

    def rect(x, y, w, h, c)
      h.times { |j| w.times { |i| set(x + i, y + j, c) } }
    end

    def circle(cx, cy, r, c)
      (cy - r - 1).to_i.upto((cy + r + 1).to_i) do |y|
        (cx - r - 1).to_i.upto((cx + r + 1).to_i) do |x|
          dx = x + 0.5 - cx
          dy = y + 0.5 - cy
          set(x, y, c) if dx * dx + dy * dy <= r * r
        end
      end
    end

    # Poligono convexo o no, relleno por scanline (regla par-impar).
    def poly(points, c)
      ys = points.map { |p| p[1] }
      ys.min.floor.upto(ys.max.ceil) do |y|
        yc = y + 0.5
        xs = []
        points.each_with_index do |a, i|
          b = points[(i + 1) % points.size]
          next if a[1] == b[1]
          lo, hi = a[1] < b[1] ? [a, b] : [b, a]
          next if yc < lo[1] || yc >= hi[1]
          xs << lo[0] + (yc - lo[1]) * (hi[0] - lo[0]) / (hi[1] - lo[1]).to_f
        end
        xs.sort!
        i = 0
        while i + 1 < xs.size
          (xs[i]).round.upto((xs[i + 1]).round - 1) { |x| set(x, y, c) }
          i += 2
        end
      end
    end

    # Dibuja arte ASCII: cada caracter es una clave de palette ("." = nada).
    def ascii(x, y, rows, palette)
      rows.each_with_index do |row, j|
        row.split(//).each_with_index do |ch, i|
          set(x + i, y + j, palette[ch]) if palette[ch]
        end
      end
    end

    # Contorno de 1 pixel alrededor de todo lo opaco (estilo sprites de DS).
    def outline(c, diagonal = false)
      add = []
      @h.times do |y|
        @w.times do |x|
          next if get(x, y)[3] > 0
          n = [[1, 0], [-1, 0], [0, 1], [0, -1]]
          n += [[1, 1], [-1, 1], [1, -1], [-1, -1]] if diagonal
          hit = n.any? { |d| (q = get(x + d[0], y + d[1])) && q[3] > 0 }
          add << [x, y] if hit
        end
      end
      add.each { |p| set(p[0], p[1], c) }
      self
    end

    def blit(src, ox, oy)
      src.h.times { |y| src.w.times { |x| set(ox + x, oy + y, src.get(x, y)) } }
      self
    end

    def map!
      @px.map! { |c| yield(c) }
      self
    end

    def scaled(k)
      out = Canvas.new(@w * k, @h * k)
      @h.times do |y|
        @w.times do |x|
          c = get(x, y)
          k.times { |j| k.times { |i| out.raw_set(x * k + i, y * k + j, c) } }
        end
      end
      out
    end

    def raw_set(x, y, c)
      @px[y * @w + x] = c.dup
    end

    def to_png
      raw = "".dup
      raw.force_encoding("ASCII-8BIT") if raw.respond_to?(:force_encoding)
      @h.times do |y|
        raw << 0.chr
        row = @px[y * @w, @w]
        raw << row.flatten.pack("C*")
      end
      chunk = lambda do |type, data|
        t = type.dup
        d = data.dup
        t.force_encoding("ASCII-8BIT") if t.respond_to?(:force_encoding)
        d.force_encoding("ASCII-8BIT") if d.respond_to?(:force_encoding)
        [d.size].pack("N") + t + d + [Zlib.crc32(t + d)].pack("N")
      end
      png = "\x89PNG\r\n\x1a\n".dup
      png.force_encoding("ASCII-8BIT") if png.respond_to?(:force_encoding)
      png +
        chunk.call("IHDR", [@w, @h, 8, 6, 0, 0, 0].pack("NNCCCCC")) +
        chunk.call("IDAT", Zlib::Deflate.deflate(raw, 9)) +
        chunk.call("IEND", "")
    end
  end

  def self.over(dst, src)
    a = src[3] / 255.0
    b = dst[3] / 255.0
    o = a + b * (1 - a)
    return [0, 0, 0, 0] if o <= 0
    c = (0..2).map { |i| ((src[i] * a + dst[i] * b * (1 - a)) / o).round }
    c + [(o * 255).round]
  end

  def self.mix(a, b, t)
    (0..3).map { |i| (a[i] + (b[i] - a[i]) * t).round }
  end

  # LCG propio: Kernel#rand cambia entre versiones de Ruby.
  class Rng
    def initialize(seed)
      @s = seed & 0x7fffffff
    end

    def next_int
      @s = (@s * 1103515245 + 12345) & 0x7fffffff
    end

    def int(n)
      (next_int >> 8) % n
    end

    def float
      (next_int >> 8) / 8388608.0
    end
  end

  BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

  def self.dither?(x, y, t)
    t * 16 > BAYER[y % 4][x % 4] + 0.5
  end

  # Interpola entre paradas [y, color] y cuantiza en "levels" tonos con
  # tramado ordenado 4x4 entre tonos vecinos: el degradado tipico de pixel art.
  def self.gradient_color(stops, y)
    stops.each_with_index do |s, i|
      n = stops[i + 1]
      return s[1] if n.nil?
      if y < n[0]
        t = (y - s[0]) / (n[0] - s[0]).to_f
        return [s[1], n[1], t]
      end
    end
    stops.last[1]
  end

  # ---------------------------------------------------------------------------
  # Paleta (los grises/pizarra y el naranja son los del menu de pausa del juego:
  # Graphics/Pictures/DP Pause Menu, medidos pixel a pixel)
  # ---------------------------------------------------------------------------
  K   = [28, 26, 40, 255]
  CLR = [0, 0, 0, 0]

  # ---------------------------------------------------------------------------
  # Cielo nocturno con luna
  # ---------------------------------------------------------------------------
  SKY_STOPS = [
    [0,   [10, 12, 36, 255]],
    [40,  [20, 24, 64, 255]],
    [80,  [38, 36, 96, 255]],
    [112, [72, 52, 120, 255]],
    [134, [130, 70, 130, 255]],
    [150, [204, 102, 122, 255]],
    [164, [244, 150, 116, 255]],
    [192, [252, 190, 128, 255]]
  ]

  def self.sky
    c = Canvas.new(256, 192)
    192.times do |y|
      g = gradient_color(SKY_STOPS, y)
      256.times do |x|
        if g.is_a?(Array) && g.size == 3
          a, b, t = g
          # Cuantizar en 3 subtonos por tramo y tramar entre ellos.
          steps = 3
          f = t * steps
          i = f.floor
          frac = f - i
          lo = mix(a, b, i / steps.to_f)
          hi = mix(a, b, [(i + 1) / steps.to_f, 1.0].min)
          c.set(x, y, dither?(x, y, frac) ? hi : lo)
        else
          c.set(x, y, g)
        end
      end
    end
    moon(c, 206, 34)
    c
  end

  def self.moon(c, cx, cy)
    # Halo tramado: dos aros con menos densidad hacia fuera.
    halo = [96, 92, 160, 255]
    (cy - 20).upto(cy + 20) do |y|
      (cx - 20).upto(cx + 20) do |x|
        d = Math.sqrt((x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2)
        next if d < 11 || d > 19
        t = 1 - (d - 11) / 8.0
        base = c.get(x, y)
        c.set(x, y, mix(base, halo, 0.45)) if dither?(x, y, t * 0.8)
      end
    end
    c.circle(cx, cy, 10.5, [250, 244, 214, 255])
    # Sombra de cuarto creciente: disco del color del cielo desplazado.
    shade = [236, 226, 190, 255]
    (cy - 11).upto(cy + 11) do |y|
      (cx - 11).upto(cx + 11) do |x|
        d1 = Math.sqrt((x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2)
        d2 = Math.sqrt((x + 0.5 - cx + 4) ** 2 + (y + 0.5 - cy + 3) ** 2)
        next if d1 > 10.5
        c.set(x, y, shade) if d2 > 10.5
      end
    end
    # Crateres
    [[cx + 3, cy - 3, 2.2], [cx - 2, cy + 4, 1.6], [cx + 5, cy + 4, 1.2],
     [cx - 4, cy - 2, 1.0]].each do |p|
      c.circle(p[0], p[1], p[2], [222, 212, 178, 255])
    end
    c.set(cx - 5, cy - 6, [255, 255, 240, 255])
    c.set(cx - 6, cy - 5, [255, 255, 240, 255])
  end

  # ---------------------------------------------------------------------------
  # Estrellas en tres grupos (el juego anima la opacidad de cada grupo)
  # ---------------------------------------------------------------------------
  def self.stars(seed)
    rng = Rng.new(seed)
    c = Canvas.new(256, 140)
    colors = [[200, 210, 255, 255], [255, 255, 255, 255], [255, 236, 200, 255],
              [170, 190, 255, 200]]
    40.times do
      x = rng.int(256)
      y = rng.int(132)
      # Ni sobre la luna ni pegadas al horizonte (la densidad baja con y).
      next if (x - 206).abs < 22 && (y - 34).abs < 22
      next if rng.float < y / 160.0
      col = colors[rng.int(colors.size)]
      c.set(x, y, col)
      if rng.int(9) == 0
        dim = [col[0], col[1], col[2], 150]
        c.set(x - 1, y, dim)
        c.set(x + 1, y, dim)
        c.set(x, y - 1, dim)
        c.set(x, y + 1, dim)
      end
    end
    c
  end

  # Destello grande en cruz (4 brazos), para las estrellas que parpadean.
  def self.sparkle
    c = Canvas.new(9, 9)
    w = [255, 255, 255, 255]
    s = [210, 220, 255, 200]
    f = [170, 180, 255, 110]
    c.set(4, 4, w)
    [[1, w], [2, s], [3, f]].each do |d, col|
      c.set(4 + d, 4, col)
      c.set(4 - d, 4, col)
      c.set(4, 4 + d, col)
      c.set(4, 4 - d, col)
    end
    c.set(3, 3, f)
    c.set(5, 3, f)
    c.set(3, 5, f)
    c.set(5, 5, f)
    c
  end

  # ---------------------------------------------------------------------------
  # Nubes alargadas (se repiten en horizontal)
  # ---------------------------------------------------------------------------
  def self.clouds
    rng = Rng.new(77)
    c = Canvas.new(256, 40)
    body = [118, 92, 170, 150]
    lite = [168, 128, 190, 170]
    6.times do |n|
      x0 = n * 43 + rng.int(18)
      y0 = 6 + rng.int(26)
      len = 28 + rng.int(34)
      thick = 2 + rng.int(3)
      thick.times do |j|
        inset = (j - thick / 2).abs * 4 + rng.int(3)
        (inset...(len - inset)).each do |i|
          c.set_wrap(x0 + i, y0 + j, j == 0 ? lite : body)
        end
      end
    end
    c
  end

  # ---------------------------------------------------------------------------
  # Montanas lejanas: dos cordilleras con perfil periodico (k entero -> tileable)
  # ---------------------------------------------------------------------------
  def self.mountains
    c = Canvas.new(256, 80)
    ridges = [
      [26, [[2, 9, 0.3], [5, 4, 1.7], [11, 2, 0.9]], [70, 54, 118, 255], [104, 84, 156, 255]],
      [40, [[3, 7, 2.1], [7, 3, 0.4], [13, 1.5, 2.8]], [46, 34, 88, 255], [66, 50, 112, 255]]
    ]
    ridges.each do |base, waves, fill, rim|
      tops = []
      256.times do |x|
        y = base
        waves.each { |k, a, ph| y -= a * Math.sin(2 * Math::PI * k * x / 256.0 + ph) }
        tops << y.round
      end
      256.times do |x|
        top = tops[x]
        top.upto(79) { |y| c.set(x, y, fill) }
        # Luz de luna en las laderas que miran a la izquierda (hacia la luna
        # queda a la derecha en pantalla, pero el borde claro arriba basta).
        prev = tops[(x - 1) % 256]
        c.set(x, top, rim)
        c.set(x, top + 1, rim) if prev > top
      end
    end
    c
  end

  # ---------------------------------------------------------------------------
  # Ciudad: siluetas con ventanas encendidas y una torre de antena (el "Online")
  # ---------------------------------------------------------------------------
  def self.city
    rng = Rng.new(2026)
    c = Canvas.new(256, 72)
    body = [24, 18, 50, 255]
    edge = [40, 30, 74, 255]
    lit = [[255, 214, 124, 255], [255, 176, 92, 255], [255, 236, 170, 255]]
    dim = [74, 56, 110, 255]
    x = 0
    while x < 256
      w = 9 + rng.int(16)
      w = 256 - x if x + w > 256 || 256 - (x + w) < 8
      h = 16 + rng.int(30)
      # Hueco para la torre central.
      h = 14 + rng.int(8) if x > 110 && x < 146
      top = 72 - h
      w.times do |i|
        top.upto(71) { |y| c.set(x + i, y, body) }
        c.set(x + i, top, edge)
      end
      c.set(x, top, edge)
      # Ventanas en rejilla de 3 px.
      (top + 3).step(66, 3) do |wy|
        (x + 2).step(x + w - 3, 3) do |wx|
          r = rng.float
          if r < 0.22
            c.set(wx, wy, lit[rng.int(lit.size)])
          elsif r < 0.4
            c.set(wx, wy, dim)
          end
        end
      end
      # Algunas azoteas con antena y luz roja.
      if rng.int(4) == 0 && w > 10
        ax = x + 2 + rng.int(w - 4)
        4.times { |k| c.set(ax, top - 1 - k, edge) }
        c.set(ax, top - 5, [240, 70, 70, 255])
      end
      x += w
    end
    tower(c, 128)
    # Suelo y reflejo
    66.upto(71) { |y| 256.times { |i| c.set(i, y, [16, 12, 34, 255]) } }
    256.times { |i| c.set(i, 66, [36, 28, 66, 255]) }
    c
  end

  # Torre de comunicaciones esbelta (silueta propia, no la de ningun juego).
  def self.tower(c, cx)
    body = [30, 22, 60, 255]
    edge = [62, 48, 104, 255]
    glow = [255, 222, 120, 255]
    base_y = 71
    top_y = 6
    (top_y..base_y).each do |y|
      t = (y - top_y) / (base_y - top_y).to_f
      half = (1 + t * t * 9).round
      (cx - half).upto(cx + half) { |x| c.set(x, y, body) }
      c.set(cx - half, y, edge)
    end
    # Plataformas con luces
    [[24, 4], [40, 6], [54, 8]].each do |y, hw|
      (cx - hw).upto(cx + hw) { |x| c.set(x, y, edge) }
      (cx - hw + 1).step(cx + hw - 1, 2) { |x| c.set(x, y + 1, glow) }
    end
    # Mastil y baliza
    (top_y - 5).upto(top_y) { |y| c.set(cx, y, edge) }
    c.set(cx, top_y - 6, [255, 96, 96, 255])
  end

  # Ondas que salen de la baliza de la torre (3 fotogramas en tira).
  def self.waves
    c = Canvas.new(3 * 24, 14)
    col = [255, 236, 170, 255]
    3.times do |f|
      ox = f * 24 + 12
      oy = 12
      [4, 7, 10].each_with_index do |r, i|
        next if i > f
        a = [255, 200, 130][i]
        (-r).upto(r) do |dx|
          dy = Math.sqrt([r * r - dx * dx, 0].max)
          next if dx.abs > r * 0.8
          c.set(ox + dx, oy - dy.round, [col[0], col[1], col[2], a])
        end
      end
    end
    c
  end

  # Estrella fugaz
  def self.shooting
    c = Canvas.new(28, 10)
    20.times do |i|
      a = (255 * (i + 1) / 20.0).round
      x = i
      y = 9 - (i * 9 / 20.0).round
      c.set(x, y, [255, 240, 210, a])
      c.set(x, y + 1, [200, 180, 255, a / 3]) if i > 6
    end
    c.set(20, 0, [255, 255, 255, 255])
    c.set(21, 0, [255, 255, 255, 180])
    c
  end

  # ---------------------------------------------------------------------------
  # Iconos (17x17 logicos = 34x34, como los del menu de pausa del juego)
  # Variante "a" en gris (sin seleccionar) y "b" en color, igual que alli.
  # ---------------------------------------------------------------------------
  def self.icon_battle
    c = Canvas.new(17, 17)
    c.circle(8.5, 8.5, 7.6, [214, 57, 0, 255])
    c.circle(8.5, 8.0, 6.6, [255, 107, 0, 255])
    c.circle(6.5, 5.5, 1.6, [255, 170, 90, 255])
    c.outline(K)
    bolt = Canvas.new(17, 17)
    bolt.poly([[9.5, 2], [4.5, 9.5], [8, 9.5], [6.5, 15], [12.5, 7], [9, 7], [10.5, 2]],
              [255, 222, 70, 255])
    bolt.poly([[9.5, 2], [10.5, 2], [9, 7], [8.2, 7]], [255, 248, 190, 255])
    bolt.outline(K)
    c.blit(bolt, 0, 0)
    c
  end

  def self.arrow(c, y, dir, fill, shade, lite)
    # Flecha horizontal: cuerpo de 3 px de alto y punta triangular.
    if dir > 0
      c.rect(2, y - 1, 9, 3, fill)
      c.poly([[10, y - 4], [15, y + 0.5], [10, y + 5]], fill)
      2.upto(10) { |x| c.set(x, y - 1, lite) }
      2.upto(10) { |x| c.set(x, y + 1, shade) }
    else
      c.rect(6, y - 1, 9, 3, fill)
      c.poly([[7, y - 4], [2, y + 0.5], [7, y + 5]], fill)
      6.upto(14) { |x| c.set(x, y - 1, lite) }
      6.upto(14) { |x| c.set(x, y + 1, shade) }
    end
  end

  def self.icon_trade
    top = Canvas.new(17, 17)
    arrow(top, 4, 1, [56, 144, 248, 255], [32, 92, 196, 255], [150, 200, 255, 255])
    top.outline(K)
    bot = Canvas.new(17, 17)
    arrow(bot, 12, -1, [72, 200, 112, 255], [36, 142, 74, 255], [170, 240, 180, 255])
    bot.outline(K)
    c = Canvas.new(17, 17)
    c.blit(top, 0, 0)
    c.blit(bot, 0, 0)
    c
  end

  # Logo: Poke Ball con un eslabon de cadena en la franja (el de docs/assets).
  def self.icon_logo
    c = Canvas.new(19, 19)
    c.circle(9.5, 9.5, 8.6, [248, 248, 248, 255])
    top = Canvas.new(19, 19)
    top.circle(9.5, 9.5, 8.6, [232, 48, 56, 255])
    top.h.times { |y| top.w.times { |x| top.raw_set(x, y, CLR) if y >= 9 } }
    c.blit(top, 0, 0)
    c.circle(6.5, 5.0, 1.8, [255, 150, 150, 255])
    c.set(5, 4, [255, 230, 230, 255])
    # Sombra de la mitad blanca
    c.h.times do |y|
      c.w.times do |x|
        d = Math.sqrt((x + 0.5 - 9.5) ** 2 + (y + 0.5 - 9.5) ** 2)
        c.set(x, y, [196, 200, 214, 255]) if y > 11 && d > 6.8 && d <= 8.6
      end
    end
    c.rect(1, 9, 17, 1, K)
    c.outline(K)
    # Eslabones: dos anillos blancos entrelazados en el centro de la franja.
    chain = Canvas.new(19, 19)
    chain.ascii(4, 7, [".WWWW.WWWW.",
                       "W....WW...W",
                       "W...W..W..W",
                       "W....WW...W",
                       ".WWWW.WWWW."],
                { "W" => [255, 255, 255, 255] })
    chain.outline(K)
    c.blit(chain, 0, 0)
    c
  end

  def self.grey(canvas)
    out = Canvas.new(canvas.w, canvas.h)
    canvas.h.times do |y|
      canvas.w.times do |x|
        p = canvas.get(x, y)
        next if p[3] == 0
        if p[0] < 50 && p[1] < 50 && p[2] < 60
          out.raw_set(x, y, p)
        else
          l = (p[0] * 0.3 + p[1] * 0.59 + p[2] * 0.11)
          v = (96 + l * 0.42).round
          out.raw_set(x, y, [v, v, v + 4, p[3]])
        end
      end
    end
    out
  end

  # ---------------------------------------------------------------------------
  def self.assets
    battle = icon_battle
    trade = icon_trade
    {
      "sky" => sky,
      "stars_a" => stars(11),
      "stars_b" => stars(23),
      "stars_c" => stars(57),
      "sparkle" => sparkle,
      "clouds" => clouds,
      "mountains" => mountains,
      "city" => city,
      "waves" => waves,
      "shooting" => shooting,
      "icon_battle_a" => grey(battle),
      "icon_battle_b" => battle,
      "icon_trade_a" => grey(trade),
      "icon_trade_b" => trade,
      "icon_logo" => icon_logo
    }
  end

  def self.write_all(preview = false)
    list = assets
    OUT_DIRS.each do |dir|
      Dir.mkdir(dir) unless File.directory?(dir)
      list.keys.sort.each do |name|
        File.open(File.join(dir, name + ".png"), "wb") do |f|
          f.write(list[name].scaled(SCALE).to_png)
        end
      end
    end
    write_preview(list) if preview
    list.keys.sort
  end

  # Composicion aproximada de las capas, solo para mirar el resultado.
  def self.write_preview(list)
    c = Canvas.new(256, 192)
    c.blit(list["sky"], 0, 0)
    c.blit(list["stars_a"], 0, 0)
    c.blit(list["stars_b"], 0, 0)
    c.blit(list["clouds"], 0, 64)
    c.blit(list["mountains"], 0, 112)
    c.blit(list["city"], 0, 120)
    x = 2
    ["icon_logo", "icon_battle_a", "icon_battle_b", "icon_trade_a", "icon_trade_b",
     "sparkle", "shooting"].each do |n|
      c.blit(list[n], x, 2)
      x += list[n].w + 3
    end
    File.open(File.join(ROOT, "tools", "gen_ui_art_preview.png"), "wb") do |f|
      f.write(c.scaled(SCALE).to_png)
    end
  end
end

if __FILE__ == $0
  names = ArtGen.write_all(ARGV.include?("--preview"))
  puts "generados #{names.size} graficos en src/gfx y dist/P2P/gfx: #{names.join(', ')}"
end
