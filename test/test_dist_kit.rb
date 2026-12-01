# Comprueba que el kit de dist/ esta completo, sincronizado con src/ y que no
# contiene nada del juego original (assets, DLL, Data, PBS ni partidas).
class TestDistKit < TinyTest::Case
  ROOT = $P2P_ROOT
  DIST = File.join(ROOT, "dist")

  # Los .rb del kit deben ser copias exactas de los fuentes del repo.
  MAPA = {
    "P2P/core.rb"       => "src/p2p/core.rb",
    "P2P/crypto.rb"     => "src/p2p/crypto.rb",
    "P2P/link.rb"       => "src/p2p/link.rb",
    "P2P/protocol.rb"   => "src/p2p/protocol.rb",
    "P2P/transport.rb"  => "src/p2p/transport.rb",
    "P2P/session.rb"    => "src/p2p/session.rb",
    "P2P/runtime.rb"    => "src/p2p/runtime.rb",
    "P2P/menu.rb"       => "src/p2p/menu.rb",
    "P2P/npc.rb"        => "src/p2p/npc.rb",
    "P2P/pokemon_codec.rb" => "src/p2p/pokemon_codec.rb",
    "P2P/trade.rb"      => "src/p2p/trade.rb",
    "P2P/trade_ui.rb"   => "src/p2p/trade_ui.rb",
    "P2P/battle.rb"     => "src/p2p/battle.rb",
    "P2P/battle_engine.rb" => "src/p2p/battle_engine.rb",
    "P2P/p2p_loader.rb" => "src/p2p_loader.rb",
    "P2P/p2p_preload.rb" => "src/p2p_preload.rb"
  }

  def test_kit_tiene_todos_los_rb_sincronizados
    MAPA.each do |destino, origen|
      ruta_destino = File.join(DIST, destino)
      ruta_origen = File.join(ROOT, origen)
      assert(File.exist?(ruta_origen), "falta el fuente #{origen}")
      assert(File.exist?(ruta_destino), "falta #{destino} en el kit")
      assert_equal(File.read(ruta_origen), File.read(ruta_destino),
        "#{destino} no coincide con #{origen}; resincroniza dist/P2P")
    end
    rb = Dir[File.join(DIST, "P2P", "*.rb")].map { |ruta| File.basename(ruta) }.sort
    assert_equal(MAPA.keys.map { |ruta| File.basename(ruta) }.sort, rb,
      "dist/P2P debe contener exactamente los .rb del kit")
  end

  def test_kit_no_contiene_archivos_del_juego
    prohibidas = /\.(exe|dll|rxdata|rxdata\.bak|rgssad|rgssad\.bak|rxproj|ini|sav|log|dat|png|jpg|jpeg|gif|ogg|mp3|wav|midi|ttf|otf)$/i
    archivos = Dir[File.join(DIST, "**", "*")].select { |ruta| File.file?(ruta) }
    malos = archivos.select { |ruta| ruta =~ prohibidas }
    assert_equal([], malos, "el kit contiene archivos del juego: #{malos.inspect}")
    carpetas = Dir[File.join(DIST, "**", "*")].select { |ruta| File.directory?(ruta) }
    nombres = carpetas.map { |ruta| File.basename(ruta).downcase }
    ["data", "pbs", "graphics", "audio", "fonts", "saves"].each do |nombre|
      assert(!nombres.include?(nombre), "el kit incluye la carpeta prohibida #{nombre}")
    end
  end

  def test_bats_en_crlf_y_con_las_comprobaciones_clave
    ["instalar.bat", "desinstalar.bat"].each do |nombre|
      ruta = File.join(DIST, nombre)
      assert(File.exist?(ruta), "falta dist/#{nombre}")
      datos = File.open(ruta, "rb") { |file| file.read }
      assert(datos.include?("\r\n"), "#{nombre} debe usar CRLF")
      # Sin lookbehind: Oniguruma de 1.8.7 no lo soporta (?<!...).
      assert(!datos.include?("\n") || datos.scan(/\r\n/).size == datos.scan(/\n/).size,
        "#{nombre} tiene saltos LF sueltos")
    end
    instalar = File.read(File.join(DIST, "instalar.bat"))
    assert_include(instalar, "P2P/p2p_preload.rb")
    assert_include(instalar, "mkxp.json.p2p.bak")
    assert_include(instalar, "Data\\Scripts.rxdata")
    # El preload.rb del juego es un fix Zlib dormido; activarlo puede romper
    # esta build. La prueba A/B queda en el issue #9.
    assert_equal(nil, instalar[/"preload\.rb"/],
      "el instalador no debe activar el preload.rb dormido del juego")
  end

  def test_readme_explica_lan_tailscale_y_desinstalacion
    texto = File.read(File.join(DIST, "README.md"))
    ["LAN", "Tailscale", "F7", "45690", "desinstalar.bat", "instalar.bat"].each do |tema|
      assert_include(texto, tema, "dist/README.md no menciona #{tema}")
    end
    assert(texto.include?("100."), "dist/README.md no explica la IP 100.x de Tailscale")
  end
end
