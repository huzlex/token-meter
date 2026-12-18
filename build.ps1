# Builds dist\TokenMeter-<version>.zip, the downloadable package.
param([string]$Version = '1.0.0')
$ErrorActionPreference = 'Stop'
$dist = Join-Path $PSScriptRoot 'dist'
$stage = Join-Path $dist 'TokenMeter'
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
foreach ($f in 'TokenMeter.ps1', 'TokenMeter.cmd', 'TokenMeter.config.json', 'install.ps1', 'uninstall.ps1', 'README.md') {
    Copy-Item (Join-Path $PSScriptRoot $f) $stage
}
$zip = Join-Path $dist "TokenMeter-$Version.zip"
Compress-Archive -Path $stage -DestinationPath $zip
Remove-Item $stage -Recurse -Force
Write-Host "Built $zip"
