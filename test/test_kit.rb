# El kit que instala PokePeer sale tal cual de src/: el arte tiene que ser el
# propio y no puede colarse nada del juego original (assets, DLL, Data, partidas).
class TestKit < TinyTest::Case
  ROOT = $P2P_ROOT
  SRC = File.join(ROOT, "src")
  GFX = File.join(SRC, "gfx")

  # El arte del menu sale entero de tools/gen_ui_art.rb (ningun grafico del
  # juego) y regenerarlo da los mismos bytes.
  def test_gfx_propio
    load File.join(ROOT, "tools", "gen_ui_art.rb")
    assets = ArtGen.assets
    nombres = assets.keys.map { |n| n + ".png" }.sort
    assert_equal(nombres, Dir[File.join(GFX, "*")].map { |r| File.basename(r) }.sort,
                 "src/gfx no coincide con lo que genera tools/gen_ui_art.rb")
    assets.each do |nombre, lienzo|
      datos = lienzo.scaled(ArtGen::SCALE).to_png.dup
      datos.force_encoding("ASCII-8BIT") if datos.respond_to?(:force_encoding)
      ruta = File.join(GFX, nombre + ".png")
      assert(File.open(ruta, "rb") { |f| f.read } == datos,
             "#{ruta} no es lo que genera tools/gen_ui_art.rb; regeneralo")
    end
    P2P::UI::REQUIRED.each do |nombre|
      assert(nombres.include?(nombre + ".png"), "falta el grafico imprescindible #{nombre}")
    end
  end

  # Solo codigo Ruby y el arte propio de gfx/ (lo comprueba test_gfx_propio).
  def test_no_contiene_archivos_del_juego
    archivos = Dir[File.join(SRC, "**", "*")].select { |ruta| File.file?(ruta) }
    malos = archivos.reject do |ruta|
      ruta =~ /\.rb$/ || (File.dirname(ruta) == GFX && ruta =~ /\.png$/)
    end
    assert_equal([], malos, "src/ contiene algo que no es del mod: #{malos.inspect}")
  end

  def test_guia_explica_lan_tailscale_y_la_instalacion
    texto = File.read(File.join(ROOT, "docs", "jugadores.md"))
    ["LAN", "Tailscale", "F7", "45690", "Instalar PokePeer", "Quitar", "100."].each do |tema|
      assert_include(texto, tema, "docs/jugadores.md no menciona #{tema}")
    end
  end
end
