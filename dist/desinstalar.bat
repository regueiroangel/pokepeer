@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title PokePeer - Desinstalar de Pokemon Z / Pokemon Anil

echo ==========================================================
echo   PokePeer - Desinstalador para Pokemon Z v2.18 / Pokemon Anil v4.14
echo ==========================================================
echo.

rem --- 1) Elegir carpeta del juego (arrastrar o escribir) ---
set "GAME=%~1"
if not defined GAME goto :askfolder
goto :gotfolder
:askfolder
set /p "GAME=Arrastra la carpeta del juego aqui o escribe su ruta: "
:gotfolder
set "GAME=%GAME:"=%"
if "%GAME:~-1%"=="\" set "GAME=%GAME:~0,-1%"
if not defined GAME goto :nofolder

rem --- 2) Validar que sea una instalacion del juego ---
if not exist "%GAME%\Game.exe" goto :invalid
if not exist "%GAME%\mkxp.json" goto :invalid
if not exist "%GAME%\Data\Scripts.rxdata" goto :invalid
echo Juego detectado: %GAME%
echo.

set "TMPJSON=%GAME%\mkxp.json.p2p.tmp"

rem --- 3) Restaurar backup o quitar solo la entrada ---
if exist "%GAME%\mkxp.json.p2p.bak" (
    echo Restaurando mkxp.json desde mkxp.json.p2p.bak...
    copy /Y "%GAME%\mkxp.json.p2p.bak" "%GAME%\mkxp.json" >nul
    if errorlevel 1 goto :restorefail
    move /Y "%GAME%\mkxp.json.p2p.bak" "%GAME%\mkxp.json.p2p.restaurado" >nul
    echo Backup conservado como mkxp.json.p2p.restaurado.
) else (
    echo No hay backup: quitando solo la entrada P2P/p2p_preload.rb...
    where powershell >nul 2>&1
    if errorlevel 1 goto :nopowershell
    copy /Y "%GAME%\mkxp.json" "%TMPJSON%" >nul
    if errorlevel 1 goto :tmpfail
    set "P2P_MKXP=%TMPJSON%"
    rem La ruta va por entorno (apostrofes) y LastIndexOf salta esta linea, que tambien contiene el marcador.
    set "P2P_SELF=%~f0"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
    if errorlevel 1 goto :psfail
    findstr /C:"P2P/p2p_preload.rb" "%TMPJSON%" >nul
    if not errorlevel 1 goto :verifyfail
    move /Y "%TMPJSON%" "%GAME%\mkxp.json" >nul
    if errorlevel 1 goto :movefail
    set "TMPJSON="
)

echo.
rem --- 4) Borrar carpeta P2P solo si el usuario dice SI ---
choice /C SN /N /T 30 /D N /M "Borrar la carpeta P2P? [S/N, N si no respondes en 30 s]: "
if errorlevel 2 goto :keepp2p
if errorlevel 1 goto :delp2p
goto :keepp2p
:delp2p
if exist "%GAME%\P2P" (
    rmdir /S /Q "%GAME%\P2P"
    echo Carpeta P2P borrada.
) else (
    echo No habia carpeta P2P que borrar.
)
goto :done
:keepp2p
echo Carpeta P2P conservada.

:done
echo.
echo ==========================================================
echo   DESINSTALADO
echo ==========================================================
echo.
echo mkxp.json ha vuelto a su estado anterior.
echo Si quieres volver a instalar, ejecuta instalar.bat de nuevo.
echo.
echo Pulsa una tecla para cerrar esta ventana.
if not defined P2P_NOPAUSE pause >nul
exit /b 0

:nofolder
echo ERROR: no se indico la carpeta del juego.
goto :fail
:invalid
echo ERROR: esa carpeta no parece ser una instalacion de Pokemon Z o Pokemon Anil.
echo Deben existir: Game.exe, mkxp.json y Data\Scripts.rxdata.
echo Ruta indicada: %GAME%
goto :fail
:nopowershell
echo ERROR: PowerShell no esta disponible en este Windows.
echo No se ha tocado mkxp.json. Hazlo a mano con un editor de texto:
echo   quita "P2P/p2p_preload.rb" de la clave activa preloadScript.
goto :fail
:restorefail
echo ERROR: no se pudo restaurar mkxp.json desde el backup.
goto :fail
:tmpfail
echo ERROR: no se pudo crear la copia temporal de mkxp.json.
goto :fail
:psfail
echo ERROR: no se pudo editar mkxp.json. El original sigue intacto.
goto :fail
:verifyfail
echo ERROR: la verificacion fallo. El original sigue intacto.
goto :fail
:movefail
echo ERROR: no se pudo reemplazar mkxp.json. El original sigue intacto.
goto :fail
:fail
if defined TMPJSON if exist "%TMPJSON%" del /Q "%TMPJSON%" >nul 2>&1
echo.
echo DESINSTALACION CANCELADA. Revisa el mensaje de error anterior.
echo Pulsa una tecla para cerrar esta ventana.
if not defined P2P_NOPAUSE pause >nul
exit /b 1

rem P2PPSBEGIN - bloque PowerShell embebido (no se ejecuta como batch)
$ErrorActionPreference = 'Stop'
$target = $env:P2P_MKXP
try {
    if (-not $target -or -not (Test-Path -LiteralPath $target)) { throw 'No se encontro la copia temporal de mkxp.json' }
    $text = [IO.File]::ReadAllText($target)
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $entry = '"P2P/p2p_preload.rb"'
    if (-not $text.Contains($entry)) { exit 0 }
    $pat = '(?m)^([ \t]*"preloadScript"[ \t]*:[ \t]*\[)([^\]]*?)(\])'
    $m = [regex]::Match($text, $pat)
    if ($m.Success) {
        $open = $m.Groups[1].Value
        $body = $m.Groups[2].Value
        $close = $m.Groups[3].Value
        if ($body.Contains("`n")) {
            $parts = $body -split "`r?`n"
            $removedEndsComma = $false
            $out = New-Object System.Collections.Generic.List[string]
            foreach ($p in $parts) {
                if ($p.Contains($entry)) { $removedEndsComma = $p.TrimEnd().EndsWith(',') }
                else { $out.Add($p) }
            }
            $hasEntry = $false
            foreach ($p in $out) { if ($p -match '"[^"]+"') { $hasEntry = $true } }
            if (-not $hasEntry) {
                $newBody = ''
            } else {
                if (-not $removedEndsComma) {
                    for ($i = $out.Count - 1; $i -ge 0; $i--) {
                        $t = $out[$i]
                        if ($t.Trim().Length -gt 0) { $out[$i] = $t -replace ',\s*$', ''; break }
                    }
                }
                $newBody = $out -join $nl
            }
            $newText = $text.Substring(0, $m.Index) + $open + $newBody + $close + $text.Substring($m.Index + $m.Length)
        } else {
            $nb = $body
            $nb = [regex]::Replace($nb, '"P2P/p2p_preload\.rb"\s*,\s*', '')
            $nb = [regex]::Replace($nb, ',\s*"P2P/p2p_preload\.rb"', '')
            $nb = [regex]::Replace($nb, '"P2P/p2p_preload\.rb"', '')
            $newText = $text.Substring(0, $m.Index) + $open + $nb + $close + $text.Substring($m.Index + $m.Length)
        }
    } else {
        $nb = $text
        $nb = [regex]::Replace($nb, '"P2P/p2p_preload\.rb"\s*,\s*', '')
        $nb = [regex]::Replace($nb, ',\s*"P2P/p2p_preload\.rb"', '')
        $nb = [regex]::Replace($nb, '"P2P/p2p_preload\.rb"', '')
        $newText = $nb
    }
    if ($newText.Contains($entry)) { throw 'No se pudo quitar la entrada' }
    [IO.File]::WriteAllText($target, $newText)
    exit 0
} catch {
    [Console]::Error.WriteLine('ERROR PowerShell: ' + $_.Exception.Message)
    exit 1
}
