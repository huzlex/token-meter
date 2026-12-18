# Installs TokenMeter for the current user (no admin needed).
#   .\install.ps1                      install + Start Menu shortcut, then launch
#   .\install.ps1 -StartWithWindows    also start it at sign-in
param([switch]$StartWithWindows, [switch]$NoLaunch)
$ErrorActionPreference = 'Stop'

$dest = Join-Path $env:LOCALAPPDATA 'Programs\TokenMeter'
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'TokenMeter.ps1'), (Join-Path $PSScriptRoot 'TokenMeter.cmd'), (Join-Path $PSScriptRoot 'uninstall.ps1') $dest -Force
# Keep an existing config so local edits survive an upgrade.
if (-not (Test-Path (Join-Path $dest 'TokenMeter.config.json'))) { Copy-Item (Join-Path $PSScriptRoot 'TokenMeter.config.json') $dest }

function New-Shortcut($path) {
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
    $s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $s.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dest\TokenMeter.ps1`""
    $s.WorkingDirectory = $dest
    $s.WindowStyle = 7
    $s.Description = 'TokenMeter - floating context usage meter'
    $s.Save()
}
New-Shortcut (Join-Path ([Environment]::GetFolderPath('Programs')) 'TokenMeter.lnk')
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'TokenMeter.lnk'
if ($StartWithWindows) { New-Shortcut $startup } elseif (Test-Path $startup) { Remove-Item $startup }

Write-Host "TokenMeter installed to $dest"
if (-not $NoLaunch) { Start-Process (Join-Path $dest 'TokenMeter.cmd') -WindowStyle Hidden }
