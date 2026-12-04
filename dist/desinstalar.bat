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

rem --- 3) Quitar SOLO la entrada activa del mkxp.json ACTUAL ---
rem mkxp.json.p2p.bak es solo una copia de seguridad: NO se restaura en bloque
rem porque borraria cambios del usuario (resolucion, controles, etc.).
echo Quitando solo la entrada P2P/p2p_preload.rb de la clave activa...
where powershell >nul 2>&1
if errorlevel 1 goto :nopowershell
copy /Y "%GAME%\mkxp.json" "%TMPJSON%" >nul
if errorlevel 1 goto :tmpfail
set "P2P_MKXP=%TMPJSON%"
set "P2P_VERIFY=0"
rem La ruta va por entorno (apostrofes) y LastIndexOf salta esta linea, que tambien contiene el marcador.
set "P2P_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
if errorlevel 1 goto :psfail

rem Verificacion con PowerShell: exit 2 = la entrada sigue activa.
set "P2P_VERIFY=1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:P2P_SELF -Raw; $i=$t.LastIndexOf('P2PPSBEGIN'); $c=$t.Substring($i); $c=$c.Substring($c.IndexOf([char]10)+1); Invoke-Expression $c"
if errorlevel 2 goto :verifyfail
if errorlevel 1 goto :verifyfail
set "P2P_VERIFY=0"
move /Y "%TMPJSON%" "%GAME%\mkxp.json" >nul
if errorlevel 1 goto :movefail
set "TMPJSON="
echo Entrada P2P quitada; tus demas cambios en mkxp.json se conservan.
if exist "%GAME%\mkxp.json.p2p.bak" echo Copia de seguridad conservada: mkxp.json.p2p.bak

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
echo Solo se quito la entrada P2P de la clave activa preloadScript.
echo Los cambios que hicieras despues de instalar se conservan.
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
$entry = '"P2P/p2p_preload.rb"'
$pat = '(?m)^([ \t]*"preloadScript"[ \t]*:[ \t]*\[)([^\]]*?)(\])'

# Enmascara // y /* */ fuera de comillas conservando longitud y saltos de linea.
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

function Find-ActiveEntry([string]$txt, [string]$ent) {
    $mk = Get-CodeMask $txt
    foreach ($m in [regex]::Matches($mk, $pat)) {
        if ($m.Groups[2].Value.Contains($ent)) { return $m }
    }
    return $null
}

try {
    if (-not $target -or -not (Test-Path -LiteralPath $target)) { throw 'No se encontro la copia temporal de mkxp.json' }
    $text = [IO.File]::ReadAllText($target)
    $m = Find-ActiveEntry $text $entry

    if ($env:P2P_VERIFY -eq '1') {
        if ($m -ne $null) { exit 2 }
        exit 0
    }
    # Texto solo en comentarios: no tocar nada (y no fallar).
    if ($m -eq $null) { exit 0 }

    for ($pass = 0; $pass -lt 10; $pass++) {
        $m = Find-ActiveEntry $text $entry
        if ($m -eq $null) { break }
        $bodyStart = $m.Groups[2].Index
        $body = $text.Substring($bodyStart, $m.Groups[2].Length)
        $maskBody = $m.Groups[2].Value
        $pos = $maskBody.IndexOf($entry)
        if ($pos -lt 0) { throw 'No se encontro la entrada activa' }
        $beforeMask = $maskBody.Substring(0, $pos)
        $afterMask = $maskBody.Substring($pos + $entry.Length)
        $tieneSiguiente = [regex]::IsMatch($afterMask, '"[^"]+"')
        if ($tieneSiguiente) {
            $c = $afterMask.IndexOf(',')
            $removeEnd = $pos + $entry.Length
            if ($c -ge 0) { $removeEnd = $pos + $entry.Length + $c + 1 }
            $newBody = $body.Substring(0, $pos) + $body.Substring($removeEnd)
        } else {
            $t = $beforeMask.TrimEnd()
            $removeStart = $pos
            if ($t.EndsWith(',')) { $removeStart = $pos - ($beforeMask.Length - $t.Length) - 1 }
            $newBody = $body.Substring(0, $removeStart) + $body.Substring($pos + $entry.Length)
        }
        $text = $text.Substring(0, $bodyStart) + $newBody + $text.Substring($bodyStart + $body.Length)
    }
    if ((Find-ActiveEntry $text $entry) -ne $null) { throw 'No se pudo quitar la entrada activa' }
    [IO.File]::WriteAllText($target, $text)
    exit 0
} catch {
    [Console]::Error.WriteLine('ERROR PowerShell: ' + $_.Exception.Message)
    exit 1
}
