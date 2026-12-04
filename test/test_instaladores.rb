# Regresiones de los instaladores de dist/: kit completo, Game.exe cerrado,
# verificacion de la clave ACTIVA (sin falsos positivos por comentarios) y
# desinstalacion que no restaura un backup antiguo encima de mkxp.json.
class TestInstaladores < TinyTest::Case
  ROOT = $P2P_ROOT
  DIST = File.join(ROOT, "dist")

  def leer(nombre)
    File.open(File.join(DIST, nombre), "rb") { |file| file.read }
  end

  # La lista del .bat debe cubrir todos los .rb que hay en dist/P2P, para que
  # un kit incompleto falle antes de tocar la carpeta del juego.
  def test_instalador_valida_todos_los_rb_del_kit
    texto = leer("instalar.bat")
    linea = texto[/^set "P2P_RB=([^"]+)"/, 1]
    assert(linea, "instalar.bat no define la lista P2P_RB")
    en_bat = linea.split(/\s+/).sort
    en_disco = Dir[File.join(DIST, "P2P", "*.rb")].map { |ruta| File.basename(ruta) }.sort
    assert_equal(en_disco, en_bat,
      "P2P_RB no coincide con dist/P2P/*.rb; el kit incompleto pasaria la validacion")
    # Se comprueba antes de copiar y otra vez despues.
    assert_equal(2, texto.scan(/for %%F in \(%P2P_RB%\)/).length,
      "debe validarse el kit antes y despues de copiar")
  end

  def test_instalador_aborta_si_game_exe_esta_abierto
    texto = leer("instalar.bat")
    assert_include(texto, 'tasklist /FI "IMAGENAME eq Game.exe"')
    assert_include(texto, 'findstr /I /B /C:"Game.exe"')
    assert_include(texto, ":gamerunning")
    assert_include(texto, "Game.exe esta en ejecucion")
  end

  # El P0 era que un comentario // con la entrada se tomaba como instalado.
  # La comprobacion real debe enmascarar comentarios y mirar solo la clave
  # activa preloadScript; findstr no puede ser la unica prueba.
  def test_instalador_verifica_la_clave_activa_no_los_comentarios
    texto = leer("instalar.bat")
    assert_include(texto, "function Get-CodeMask")
    assert_include(texto, "function Test-ActiveEntry")
    assert_include(texto, "P2P_VERIFY")
    assert_nil(texto[/findstr \/C:"P2P\/p2p_preload\.rb"/],
      "findstr sobre todo el archivo vuelve a dar falsos positivos con comentarios")
    assert_include(texto, "no esta en la clave activa preloadScript")
  end

  def test_instalador_no_activa_el_preload_dormido_del_juego
    texto = leer("instalar.bat")
    assert_nil(texto[/"preload\.rb"/],
      "el instalador no debe activar el preload.rb dormido del juego")
  end

  # El P1 era que desinstalar copiaba .p2p.bak encima de mkxp.json y perdia
  # los cambios posteriores del usuario.
  def test_desinstalador_no_restaura_el_backup_en_bloque
    texto = leer("desinstalar.bat")
    assert_nil(texto[/copy \/Y "%GAME%\\mkxp\.json\.p2p\.bak" "%GAME%\\mkxp\.json"/i],
      "desinstalar vuelve a restaurar el backup en bloque")
    assert_nil(texto[/move \/Y "%GAME%\\mkxp\.json\.p2p\.bak"/i],
      "desinstalar no debe mover ni renombrar el backup")
    assert_nil(texto[/\.p2p\.restaurado/],
      "desinstalar no debe crear .p2p.restaurado (pisaria uno anterior)")
    assert_include(texto, "Quitando solo la entrada P2P/p2p_preload.rb")
    assert_include(texto, "NO se restaura en bloque")
  end

  def test_desinstalador_quita_solo_la_entrada_activa
    texto = leer("desinstalar.bat")
    assert_include(texto, "function Find-ActiveEntry")
    assert_include(texto, "P2P_VERIFY")
    assert_include(texto, "Solo se quito la entrada P2P")
  end
end
