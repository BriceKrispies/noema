# Re-pins the render harness (WG-6271): writes the current SHA-256 of the sandbox launcher and of the supervisor
# into plugins/nyn/pins/render.json. Run it after reviewing a change to either file; render.poses refuses until then.
# The nynBuiltExe list is kept as it is.  Usage (from the repository root):
#   pwsh -File plugins/nyn/scripts/pin-render.ps1 [-Launcher .lake\build\bin\noema-sandbox-demo.exe]
param([string]$Launcher = '.lake\build\bin\noema-sandbox-demo.exe')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$pinsPath = Join-Path $root 'plugins\nyn\pins\render.json'
$supervisor = Join-Path $root 'plugins\nyn\scripts\render-serve.ps1'
$launcherPath = if ([System.IO.Path]::IsPathRooted($Launcher)) { $Launcher } else { Join-Path $root $Launcher }
$pins = Get-Content $pinsPath -Raw | ConvertFrom-Json
$pins.launcher.sha256 = (Get-FileHash -Algorithm SHA256 $launcherPath).Hash.ToLower()
$pins.supervisor.sha256 = (Get-FileHash -Algorithm SHA256 $supervisor).Hash.ToLower()
$pins | ConvertTo-Json -Depth 5 | Set-Content -Path $pinsPath -Encoding utf8
Write-Output "pinned launcher $($pins.launcher.sha256)"
Write-Output "pinned supervisor $($pins.supervisor.sha256)"
