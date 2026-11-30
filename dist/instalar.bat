@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title PokePeer - Instalar en Pokemon Z v2.18

echo ==========================================================
echo   PokePeer - Instalador para Pokemon Z v2.18 (Windows)
echo   No necesita Ruby ni repackear Scripts.rxdata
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

rem --- 3) Validar que el kit este completo ---
if not exist "%~dp0P2P\p2p_preload.rb" goto :incompletekit
where powershell >nul 2>&1
if errorlevel 1 goto :nopowershell

rem --- 4) Copiar la carpeta P2P (no borra nada ajeno) ---
echo Copiando P2P\* a la carpeta del juego...
xcopy "%~dp0P2P\*" "%GAME%\P2P\" /E /I /Y >nul
if errorlevel 1 goto :copyfail

rem --- 5) Backup de mkxp.json (una sola vez) ---
if not exist "%GAME%\mkxp.json.p2p.bak" (
    copy /Y "%GAME%\mkxp.json" "%GAME%\mkxp.json.p2p.bak" >nul
    if errorlevel 1 goto :backupfail
    echo Backup creado: mkxp.json.p2p.bak
) else (
    echo Backup existente conservado: mkxp.json.p2p.bak
)

rem --- 6) Editar una copia temporal y reemplazar al final ---
set "TMPJSON=%GAME%\mkxp.json.p2p.tmp"
copy /Y "%GAME%\mkxp.json" "%TMPJSON%" >nul
if errorlevel 1 goto :tmpfail
set "P2P_MKXP=%TMPJSON%"
echo Anadiendo P2P/p2p_preload.rb a la clave activa preloadScript...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath '%~f0' -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
if errorlevel 1 goto :psfail

findstr /C:"P2P/p2p_preload.rb" "%TMPJSON%" >nul
if errorlevel 1 goto :verifyfail
if not exist "%GAME%\P2P\p2p_preload.rb" goto :verifyfail

move /Y "%TMPJSON%" "%GAME%\mkxp.json" >nul
if errorlevel 1 goto :movefail
set "TMPJSON="

echo.
echo ==========================================================
echo   INSTALADO
echo ==========================================================
echo.
echo Pasos siguientes:
echo   1) Abre Game.exe desde la carpeta del juego.
echo   2) Carga tu partida y quedate en el mapa.
echo   3) Pulsa F7 para abrir el menu Online (F8 es el turbo).
echo   4) Un PC: Crear sala. El otro: Unirse por IP:puerto.
echo   5) El puerto por defecto es 45690.
echo.
echo Si algo falla, revisa P2P\p2p.log y dist\README.md.
echo Para deshacer los cambios, ejecuta desinstalar.bat.
echo.
exit /b 0

:nofolder
echo ERROR: no se indico la carpeta del juego.
goto :fail
:invalid
echo ERROR: esa carpeta no parece ser una instalacion de Pokemon Z v2.18.
echo Deben existir: Game.exe, mkxp.json y Data\Scripts.rxdata.
echo Ruta indicada: %GAME%
goto :fail
:incompletekit
echo ERROR: el kit no contiene P2P\p2p_preload.rb (kit incompleto).
echo No se ha modificado nada. Pide el kit completo.
goto :fail
:nopowershell
echo ERROR: PowerShell no esta disponible en este Windows.
echo No se ha tocado mkxp.json. Hazlo a mano con un editor de texto:
echo   antes de la ultima } anade esta linea (con coma si hace falta):
echo     "preloadScript": ["preload.rb", "P2P/p2p_preload.rb"]
echo   y copia la carpeta P2P junta a Game.exe.
goto :fail
:copyfail
echo ERROR: no se pudo copiar la carpeta P2P.
goto :fail
:backupfail
echo ERROR: no se pudo crear el backup de mkxp.json.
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
echo INSTALACION CANCELADA. Revisa el mensaje de error anterior.
exit /b 1

rem P2PPSBEGIN - bloque PowerShell embebido (no se ejecuta como batch)
$ErrorActionPreference = 'Stop'
$target = $env:P2P_MKXP
try {
    if (-not $target -or -not (Test-Path -LiteralPath $target)) { throw 'No se encontro la copia temporal de mkxp.json' }
    $gameDir = Split-Path -Parent $target
    $needPreload = Test-Path -LiteralPath (Join-Path $gameDir 'preload.rb')
    $entries = @()
    if ($needPreload) { $entries += '"preload.rb"' }
    $entries += '"P2P/p2p_preload.rb"'
    $text = [IO.File]::ReadAllText($target)
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $pat = '(?ms)^[ \t]*"preloadScript"[ \t]*:[ \t]*\[(.*?)\]'
    $m = [regex]::Match($text, $pat)
    if ($m.Success) {
        $body = $m.Groups[1].Value
        $missing = @()
        foreach ($e in $entries) { if (-not $body.Contains($e)) { $missing += $e } }
        if ($missing.Count -eq 0) { exit 0 }
        $trim = $body.TrimEnd()
        $add = ($missing -join ', ')
        if ($trim.Length -eq 0 -or $trim.EndsWith(',')) { $newBody = $body + $add }
        else { $newBody = $body + ', ' + $add }
        $open = $m.Value.Substring(0, $m.Value.Length - $body.Length - 1)
        $newText = $text.Substring(0, $m.Index) + $open + $newBody + ']' + $text.Substring($m.Index + $m.Length)
    } else {
        $lines = $text -split "`r?`n"
        $last = -1
        for ($i = $lines.Count - 1; $i -ge 0; $i--) {
            $lt = $lines[$i].TrimStart()
            if (-not $lt.StartsWith('//') -and $lt.Contains('}')) { $last = $i; break }
        }
        if ($last -lt 0) { throw 'mkxp.json no tiene llave de cierre' }
        $p = $last - 1
        while ($p -ge 0 -and ($lines[$p].Trim() -eq '' -or $lines[$p].TrimStart().StartsWith('//'))) { $p-- }
        if ($p -ge 0) {
            $pt = $lines[$p].TrimEnd()
            if (-not $pt.EndsWith(',') -and -not $pt.EndsWith('{')) { $lines[$p] = $pt + ',' }
        }
        $cl = $lines[$last]
        $indent = $cl.Substring(0, $cl.Length - $cl.TrimStart().Length)
        if ($indent -match '\S') { $indent = '' }
        $value = '[' + ($entries -join ', ') + ']'
        $newLines = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($i -eq $last) { $newLines.Add($indent + '  "preloadScript": ' + $value) }
            $newLines.Add($lines[$i])
        }
        $newText = $newLines -join $nl
    }
    if (-not $newText.Contains('"P2P/p2p_preload.rb"')) { throw 'No se pudo anadir la entrada P2P' }
    [IO.File]::WriteAllText($target, $newText)
    exit 0
} catch {
    [Console]::Error.WriteLine('ERROR PowerShell: ' + $_.Exception.Message)
    exit 1
}
