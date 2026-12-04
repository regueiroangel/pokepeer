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

rem --- 3) Validar el kit COMPLETO antes de tocar nada ---
rem Lista unica: se usa antes de copiar y despues de copiar. Debe coincidir
rem con TestDistKit::MAPA (test/test_dist_kit.rb).
set "P2P_RB=p2p_preload.rb p2p_loader.rb core.rb core_anil.rb protocol.rb transport.rb crypto.rb link.rb session.rb runtime.rb game.rb anil.rb pokemon_codec.rb trade.rb trade_ui.rb battle.rb battle_anil.rb battle_engine.rb battle_hud.rb random_team.rb random_anil.rb menu.rb ui.rb npc.rb"
for %%F in (%P2P_RB%) do (
    if not exist "%~dp0P2P\%%F" (
        echo ERROR: falta P2P\%%F en el kit.
        goto :incompletekit
    )
)
where powershell >nul 2>&1
if errorlevel 1 goto :nopowershell

rem --- 3b) Abortar si Game.exe esta en ejecucion ---
rem tasklist imprime "INFO: No tasks are running..." cuando no hay proceso;
rem solo cuenta una linea que EMPIECE por Game.exe (findstr /B).
if not defined TEMP set "TEMP=%WINDIR%\Temp"
set "P2P_TASKS=%TEMP%\p2p_tasklist_%RANDOM%.txt"
tasklist /FI "IMAGENAME eq Game.exe" > "%P2P_TASKS%" 2>&1
findstr /I /B /C:"Game.exe" "%P2P_TASKS%" >nul
if not errorlevel 1 (
    del /Q "%P2P_TASKS%" >nul 2>&1
    goto :gamerunning
)
del /Q "%P2P_TASKS%" >nul 2>&1

rem --- 4) Copiar la carpeta P2P (no borra nada ajeno) ---
echo Copiando P2P\* a la carpeta del juego...
xcopy "%~dp0P2P\*" "%GAME%\P2P\" /E /I /Y >nul
if errorlevel 1 goto :copyfail

rem --- 4b) Verificar que TODOS los .rb llegaron al juego (antes de mkxp.json) ---
for %%F in (%P2P_RB%) do (
    if not exist "%GAME%\P2P\%%F" (
        echo ERROR: no se copio P2P\%%F a la carpeta del juego.
        goto :copyverifyfail
    )
)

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
set "P2P_VERIFY=0"
echo Anadiendo P2P/p2p_preload.rb a la clave activa preloadScript...
rem La ruta va por entorno (apostrofes) y LastIndexOf salta esta linea, que tambien contiene el marcador.
set "P2P_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
if errorlevel 1 goto :psfail

rem Verificacion real: PowerShell parsea la clave activa (ignora comentarios).
rem exit 2 = el texto esta solo en comentarios / no esta en preloadScript.
set "P2P_VERIFY=1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
if errorlevel 2 goto :verifyfail
if errorlevel 1 goto :verifyfail
set "P2P_VERIFY=0"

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
echo ERROR: el kit no contiene todos los .rb de P2P (kit incompleto).
echo No se ha modificado nada. Pide el kit completo.
goto :fail
:gamerunning
echo ERROR: Game.exe esta en ejecucion.
echo Cierra el juego antes de instalar; no se ha modificado nada.
goto :fail
:copyverifyfail
echo ERROR: la copia del kit en la carpeta del juego quedo incompleta.
echo No se ha tocado mkxp.json. Vuelve a ejecutar el instalador.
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
$entry = '"P2P/p2p_preload.rb"'
$pat = '(?m)^([ \t]*"preloadScript"[ \t]*:[ \t]*\[)([^\]]*?)(\])'

# Enmascara // y /* */ fuera de comillas conservando longitud y saltos de linea.
# Asi los indices del texto enmascarado sirven tambien para el texto original.
function Get-CodeMask([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    $q = $false; $line = $false; $block = $false
    $i = 0
    while ($i -lt $s.Length) {
        $ch = $s[$i]
        $nx = if ($i + 1 -lt $s.Length) { $s[$i + 1] } else { [char]0 }
        if ($line) {
            if ($ch -eq "`n" -or $ch -eq "`r") { [void]$sb.Append($ch) } else { [void]$sb.Append(' ') }
            if ($ch -eq "`n") { $line = $false }
            $i++; continue
        }
        if ($block) {
            if ($ch -eq '*' -and $nx -eq '/') {
                [void]$sb.Append(' '); [void]$sb.Append(' ')
                $i += 2; $block = $false; continue
            }
            if ($ch -eq "`n" -or $ch -eq "`r") { [void]$sb.Append($ch) } else { [void]$sb.Append(' ') }
            $i++; continue
        }
        if ($q) {
            [void]$sb.Append($ch)
            if ($ch -eq '\' -and $nx -eq '"') { [void]$sb.Append($nx); $i += 2; continue }
            if ($ch -eq '"') { $q = $false }
            $i++; continue
        }
        if ($ch -eq '"') { $q = $true; [void]$sb.Append($ch); $i++; continue }
        if ($ch -eq '/' -and $nx -eq '/') {
            [void]$sb.Append(' '); [void]$sb.Append(' ')
            $i += 2; $line = $true; continue
        }
        if ($ch -eq '/' -and $nx -eq '*') {
            [void]$sb.Append(' '); [void]$sb.Append(' ')
            $i += 2; $block = $true; continue
        }
        [void]$sb.Append($ch)
        $i++
    }
    return $sb.ToString()
}

function Test-ActiveEntry([string]$txt, [string]$ent) {
    $mk = Get-CodeMask $txt
    foreach ($m in [regex]::Matches($mk, $pat)) {
        if ($m.Groups[2].Value.Contains($ent)) { return $true }
    }
    return $false
}

# Separa un comentario // final (fuera de comillas) para poner la coma antes.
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

try {
    if (-not $target -or -not (Test-Path -LiteralPath $target)) { throw 'No se encontro la copia temporal de mkxp.json' }
    $text = [IO.File]::ReadAllText($target)
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }

    if ($env:P2P_VERIFY -eq '1') {
        if (Test-ActiveEntry $text $entry) { exit 0 }
        [Console]::Error.WriteLine('ERROR: P2P/p2p_preload.rb no esta en la clave activa preloadScript')
        exit 2
    }

    if (Test-ActiveEntry $text $entry) { exit 0 }

    $mask = Get-CodeMask $text
    $m = $null
    foreach ($cand in [regex]::Matches($mask, $pat)) { $m = $cand; break }
    if ($m -ne $null) {
        $bodyStart = $m.Groups[2].Index
        $body = $text.Substring($bodyStart, $m.Groups[2].Length)
        $maskBody = $m.Groups[2].Value
        $last = -1
        for ($i = 0; $i -lt $maskBody.Length; $i++) {
            if (-not [char]::IsWhiteSpace($maskBody[$i])) { $last = $i }
        }
        if ($last -ge 0) {
            $ins = $last + 1
            $before = $body.Substring(0, $ins)
            $after = $body.Substring($ins)
            if ($before.TrimEnd().EndsWith(',')) { $add = ' ' + $entry } else { $add = ', ' + $entry }
            $newBody = $before + $add + $after
        } else {
            $ins = 0
            $p = $body.IndexOf("`n")
            if ($p -ge 0) {
                $ins = $p + 1
                while ($ins -lt $body.Length -and ($body[$ins] -eq ' ' -or $body[$ins] -eq "`t")) { $ins++ }
            }
            $newBody = $body.Substring(0, $ins) + $entry + ' ' + $body.Substring($ins)
        }
        $newText = $text.Substring(0, $bodyStart) + $newBody + $text.Substring($bodyStart + $body.Length)
    } else {
        $lines = $text -split "`r?`n"
        $mlines = $mask -split "`r?`n"
        $last = -1
        for ($i = $lines.Count - 1; $i -ge 0; $i--) {
            if ($mlines[$i].Contains('}')) { $last = $i; break }
        }
        if ($last -lt 0) { throw 'mkxp.json no tiene llave de cierre' }
        $p = $last - 1
        while ($p -ge 0 -and ($mlines[$p].Trim() -eq '' -or $mlines[$p].TrimStart().StartsWith('//'))) { $p-- }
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
    if (-not (Test-ActiveEntry $newText $entry)) { throw 'No se pudo anadir la entrada activa' }
    [IO.File]::WriteAllText($target, $newText)
    exit 0
} catch {
    [Console]::Error.WriteLine('ERROR PowerShell: ' + $_.Exception.Message)
    exit 1
}
