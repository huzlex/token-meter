# Removes TokenMeter for the current user.
$dest = Join-Path $env:LOCALAPPDATA 'Programs\TokenMeter'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like "*$dest\TokenMeter.ps1*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
foreach ($f in 'Programs', 'Startup') {
    $lnk = Join-Path ([Environment]::GetFolderPath($f)) 'TokenMeter.lnk'
    if (Test-Path $lnk) { Remove-Item $lnk }
}
if (Test-Path $dest) {
    # Running from inside the install folder: step out so it can be deleted.
    Set-Location $env:TEMP
    Remove-Item $dest -Recurse -Force
}
Write-Host 'TokenMeter removed.'
