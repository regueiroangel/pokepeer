# PokePeer - capturas de las ventanas del juego para la prueba dentro del
# juego (tools\ingame_trade_test.rb). Solo pruebas; no forma parte del kit.
# Coloca cada Game.exe en su sitio (lado a lado) y guarda una captura de cada
# ventana cada -Every segundos, -Count veces, en -Out.
# Uso: powershell -File tools\ingame_shots.ps1 -Out D:\...\capturas -Count 40 -Every 3
param(
  [string]$Out = ".\capturas",
  [int]$Count = 30,
  [double]$Every = 3
)

$sig = @"
using System;
using System.Runtime.InteropServices;
public class W {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
if (-not ("W" -as [type])) { Add-Type $sig }
Add-Type -AssemblyName System.Drawing

New-Item -ItemType Directory -Force $Out | Out-Null

function Get-GameWindows {
  $procs = @(Get-Process -Name Game -ErrorAction SilentlyContinue | Sort-Object Id)
  $result = @()
  foreach ($proc in $procs) {
    $script:hit = $null
    $cb = [W+EnumProc]{
      param($h, $l)
      $p = 0
      [void][W]::GetWindowThreadProcessId($h, [ref]$p)
      if ($p -eq $proc.Id -and [W]::IsWindowVisible($h)) {
        $r = New-Object W+RECT
        [void][W]::GetWindowRect($h, [ref]$r)
        if (($r.Right - $r.Left) -gt 300) { $script:hit = $h }
      }
      return $true
    }
    [void][W]::EnumWindows($cb, [IntPtr]::Zero)
    if ($script:hit) { $result += [pscustomobject]@{ Pid = $proc.Id; Hwnd = $script:hit; Path = $proc.Path } }
  }
  return $result
}

$wins = Get-GameWindows
$x = 0
foreach ($w in $wins) {
  $r = New-Object W+RECT
  [void][W]::GetWindowRect($w.Hwnd, [ref]$r)
  [void][W]::SetWindowPos($w.Hwnd, [IntPtr]::Zero, $x, 0, $r.Right - $r.Left, $r.Bottom - $r.Top, 0x0040)
  $x += ($r.Right - $r.Left) + 10
  Write-Output "ventana $($w.Pid) $($w.Path)"
}

for ($i = 0; $i -lt $Count; $i++) {
  $n = 0
  foreach ($w in (Get-GameWindows)) {
    $r = New-Object W+RECT
    [void][W]::GetWindowRect($w.Hwnd, [ref]$r)
    $width = $r.Right - $r.Left
    $height = $r.Bottom - $r.Top
    $bmp = New-Object System.Drawing.Bitmap $width, $height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, $bmp.Size)
    $name = "{0:D3}_{1}.png" -f $i, $(if ($w.Path -match "tradetest_(\w)") { $Matches[1] } else { $n })
    $bmp.Save((Join-Path $Out $name), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bmp.Dispose()
    $n++
  }
  Start-Sleep -Milliseconds ([int]($Every * 1000))
}
Write-Output "capturas en $Out"
