# Genera el ZIP del kit de jugadores y su SHA256 para una release.
# Uso: powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_release.ps1 -Version 0.5.0-beta.10
param(
    [Parameter(Mandatory = $true)]
    [string]$Version
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$outDir = Join-Path (Split-Path -Parent $root) 'analysis\release'
$zipName = "pokepeer-kit-v$Version.zip"
$zipPath = Join-Path $outDir $zipName

$requeridos = @(
    'instalar.bat', 'desinstalar.bat', 'README.md',
    'P2P\p2p_preload.rb', 'P2P\p2p_loader.rb', 'P2P\core.rb',
    'P2P\core_anil.rb', 'P2P\protocol.rb', 'P2P\transport.rb',
    'P2P\crypto.rb', 'P2P\link.rb', 'P2P\session.rb', 'P2P\runtime.rb',
    'P2P\game.rb', 'P2P\anil.rb', 'P2P\pokemon_codec.rb',
    'P2P\trade.rb', 'P2P\trade_ui.rb', 'P2P\battle.rb', 'P2P\battle_anil.rb',
    'P2P\battle_engine.rb', 'P2P\battle_hud.rb', 'P2P\random_team.rb',
    'P2P\random_anil.rb', 'P2P\menu.rb', 'P2P\ui.rb', 'P2P\npc.rb'
)
foreach ($rel in $requeridos) {
    if (-not (Test-Path -LiteralPath (Join-Path $dist $rel))) {
        throw "Falta $rel en dist/; no se genera el ZIP"
    }
}

# La version del modulo debe coincidir con la de la release (test_protocol.rb).
$protocol = Get-Content -LiteralPath (Join-Path $dist 'P2P\protocol.rb') -Raw
if ($protocol -notmatch [regex]::Escape("MOD_VERSION = `"$Version`"")) {
    throw "dist/P2P/protocol.rb no declara MOD_VERSION = $Version"
}

if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }

# ZipArchive con entradas en '/': Compress-Archive puede escribir '\' y algunos
# descompresores de Linux/macOS lo tratan como parte del nombre.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stream = [IO.File]::Open($zipPath, [IO.FileMode]::CreateNew)
try {
    $archive = New-Object System.IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $base = (Resolve-Path -LiteralPath $dist).Path
        Get-ChildItem -LiteralPath $dist -Recurse -File -Force | ForEach-Object {
            $rel = $_.FullName.Substring($base.Length + 1).Replace('\', '/')
            $entry = $archive.CreateEntry($rel, [IO.Compression.CompressionLevel]::Optimal)
            $entrada = $entry.Open()
            try {
                $origen = [IO.File]::OpenRead($_.FullName)
                try { $origen.CopyTo($entrada) } finally { $origen.Dispose() }
            } finally { $entrada.Dispose() }
        }
    } finally { $archive.Dispose() }
} finally { $stream.Dispose() }

$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText((Join-Path $outDir "$zipName.sha256"), "$hash  $zipName`n")
Write-Output "ZIP: $zipPath"
Write-Output "SHA256: $hash"
