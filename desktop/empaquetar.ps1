# Compila PokePeer Desktop para Windows y deja el paquete en desktop/dist.
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

cargo build --release -p pokepeer-desktop
if ($LASTEXITCODE -ne 0) { throw 'La compilacion ha fallado' }

$version = (Select-String -Path Cargo.toml -Pattern '^version = "([^"]+)"').Matches[0].Groups[1].Value
$name = "pokepeer-desktop-v$version-windows-x64"
$stage = Join-Path 'dist' $name
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item target/release/pokepeer.exe, LEEME.txt -Destination $stage -Force
$zip = Join-Path 'dist' "$name.zip"
Compress-Archive -Path "$stage/*" -DestinationPath $zip -Force
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
# Con fin de linea LF, para que `sha256sum -c` lo lea en cualquier sistema.
"$hash  $name.zip`n" | Set-Content -NoNewline -Encoding ascii (Join-Path 'dist' "$name.sha256")
"Listo: $zip"
"SHA-256: $hash"
