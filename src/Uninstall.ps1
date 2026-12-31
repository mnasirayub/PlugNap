# Removes PlugNap and gives charging back to the laptop.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Setup.ps1"
. "$PSScriptRoot\Core.ps1"
. "$PSScriptRoot\Hardware.ps1"

Stop-App 'PlugNap'
Start-Sleep -Seconds 1
$everHeld = (Get-ItemProperty 'HKLM:\SOFTWARE\PlugNap' -ErrorAction SilentlyContinue).EverHeld -eq 1
$laptop = Get-Laptop
if (-not $(if ($laptop.Kind -eq 'limit') { Restore-Limit $laptop $everHeld } else { Restore-Charging $laptop $everHeld })) {
    Resume-App 'PlugNap'
    Write-Warning 'Charging could not be restored, so nothing was removed. Plug in the charger and try again.'
    Start-Sleep -Seconds 8
    exit 1
}

Remove-App 'PlugNap' 'PlugNap'
Write-Host 'PlugNap is removed. Charging is back to normal.'
Start-Sleep -Seconds 3
