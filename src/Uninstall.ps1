# Removes Battery Guard and gives charging back to the laptop.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Setup.ps1"
. "$PSScriptRoot\Core.ps1"
. "$PSScriptRoot\Hardware.ps1"

Stop-BatteryGuard
Start-Sleep -Seconds 1
$everHeld = (Get-ItemProperty 'HKLM:\SOFTWARE\BatteryGuard' -ErrorAction SilentlyContinue).EverHeld -eq 1
if (-not (Restore-Charging ([HpLaptop]::new()) $everHeld)) {
    foreach ($name in 'BatteryGuard', 'BatteryGuard Tray') { $null = Enable-ScheduledTask $name }
    Write-Warning 'Charging could not be restored, so nothing was removed. Plug in the charger and try again.'
    Start-Sleep -Seconds 8
    exit 1
}

foreach ($name in 'BatteryGuard Tray', 'BatteryGuard') { Unregister-ScheduledTask $name -Confirm:$false -ErrorAction SilentlyContinue }
Remove-Item "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Battery Guard.lnk" -ErrorAction SilentlyContinue
Remove-Item 'HKCU:\Software\Classes\AppUserModelId\BatteryGuard', 'HKLM:\SOFTWARE\BatteryGuard', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\BatteryGuard' -Recurse -ErrorAction SilentlyContinue
$folder = "$env:ProgramFiles\BatteryGuard"
foreach ($f in $appFiles + 'guard.log', 'guard.log.old') { Remove-Item "$folder\$f" -Force -ErrorAction SilentlyContinue }
if ((Test-Path $folder) -and -not (Get-ChildItem $folder -Force)) { Set-Location $env:SystemRoot; Remove-Item $folder }
Write-Host 'Battery Guard is removed. Charging is back to normal.'
Start-Sleep -Seconds 3
