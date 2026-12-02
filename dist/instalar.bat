@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title PokePeer - Instalar en Pokemon Z / Pokemon Anil

echo ==========================================================
echo   PokePeer - Instalador para Pokemon Z v2.18 / Pokemon Anil v4.14 (Windows)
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
rem La ruta va por entorno (apostrofes) y LastIndexOf salta esta linea, que tambien contiene el marcador.
set "P2P_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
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
echo   3) Abre el menu Online: en Z, hablando con la recepcionista;
echo      en Anil, pulsando F7 en el mapa (F8 es el turbo).
echo   4) Por Internet: Crear sala online / Unirse online (codigos por chat).
echo   5) En LAN o Tailscale: Crear sala LAN / Unirse por IP:puerto (45690).
echo.
echo Si algo falla, revisa P2P\p2p.log y dist\README.md.
echo Para deshacer los cambios, ejecuta desinstalar.bat.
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
:incompletekit
echo ERROR: el kit no contiene P2P\p2p_preload.rb (kit incompleto).
echo No se ha modificado nada. Pide el kit completo.
goto :fail
:nopowershell
echo ERROR: PowerShell no esta disponible en este Windows.
echo No se ha tocado mkxp.json. Hazlo a mano con un editor de texto:
echo   antes de la ultima } anade esta linea (con coma si hace falta):
echo     "preloadScript": ["P2P/p2p_preload.rb"]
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
    if ($text.Contains($entry)) { exit 0 }
    # Separa un comentario // final (fuera de comillas) para poner la coma
    # antes de el y no dentro del comentario.
    function Add-Comma([string]$s) {
        $q = $false
        for ($k = 0; $k -lt $s.Length - 1; $k++) {
            if ($s[$k] -eq '"' -and ($k -eq 0 -or $s[$k - 1] -ne '\')) { $q = -not $q }
            if (-not $q -and $s[$k] -eq '/' -and $s[$k + 1] -eq '/') {
                $code = $s.Substring(0, $k).TrimEnd()
                if ($code.EndsWith(',') -or $code.EndsWith('{') -or $code.EndsWith('[')) { return $s }
                return $code + ', ' + $s.Substring($k)
            }
        }
        $t2 = $s.TrimEnd()
        if ($t2.EndsWith(',') -or $t2.EndsWith('{') -or $t2.EndsWith('[')) { return $s }
        return $t2 + ','
    }
    $pat = '(?m)^([ \t]*"preloadScript"[ \t]*:[ \t]*\[)([^\]]*?)(\])'
    $m = [regex]::Match($text, $pat)
    if ($m.Success) {
        $open = $m.Groups[1].Value
        $body = $m.Groups[2].Value
        $close = $m.Groups[3].Value
        if ($body.Contains("`n")) {
            $parts = $body -split "`r?`n"
            $li = -1
            for ($i = 0; $i -lt $parts.Count; $i++) { if ($parts[$i].Trim().Length -gt 0) { $li = $i } }
            $indent = ''
            if ($li -ge 0) {
                $lp = $parts[$li]
                $indent = $lp.Substring(0, $lp.Length - $lp.TrimStart().Length)
                $parts[$li] = Add-Comma $lp
            } else {
                $indent = $parts[$parts.Count - 1]
            }
            $insertAt = $parts.Count - 1
            $out = New-Object System.Collections.Generic.List[string]
            for ($i = 0; $i -lt $parts.Count; $i++) {
                if ($i -eq $insertAt) { $out.Add($indent + $entry) }
                $out.Add($parts[$i])
            }
            $newBody = $out -join $nl
        } else {
            $bt = $body.TrimEnd()
            if ($bt.Length -eq 0 -or $bt.EndsWith(',')) { $add = $entry } else { $add = ', ' + $entry }
            $newBody = $bt + $add
        }
        $newText = $text.Substring(0, $m.Index) + $open + $newBody + $close + $text.Substring($m.Index + $m.Length)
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
        if ($p -ge 0) { $lines[$p] = Add-Comma $lines[$p] }
        $cl = $lines[$last]
        $indent = $cl.Substring(0, $cl.Length - $cl.TrimStart().Length)
        if ($indent -match '\S') { $indent = '' }
        $newLines = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($i -eq $last) { $newLines.Add($indent + '  "preloadScript": [' + $entry + ']') }
            $newLines.Add($lines[$i])
        }
        $newText = $newLines -join $nl
    }
    if (-not $newText.Contains($entry)) { throw 'No se pudo anadir la entrada' }
    [IO.File]::WriteAllText($target, $newText)
    exit 0
} catch {
    [Console]::Error.WriteLine('ERROR PowerShell: ' + $_.Exception.Message)
    exit 1
}
