# Shared by Install.ps1 and Uninstall.ps1.
$appFiles = 'Core.ps1', 'Hardware.ps1', 'Icons.ps1', 'Client.ps1', 'Notify.ps1', 'Guard.ps1', 'Tray.ps1', 'Window.ps1', 'Setup.ps1', 'Uninstall.ps1',
    'app.ico', 'app.png', 'stopped.png', 'warning.png'
$identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $self = (Get-PSCallStack)[1].ScriptName
    try { Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy RemoteSigned -File `"$self`"" }
    catch { Write-Warning 'Administrator permission is needed. Nothing was changed.'; Start-Sleep -Seconds 6 }
    exit
}

# $Id is 'PlugNap', or 'BatteryGuard' for versions before 1.1, which used that name.
function Stop-App([string]$Id) {
    $quit = $null
    try {
        if ([Threading.EventWaitHandle]::TryOpenExisting("Local\$Id.Quit", [ref]$quit)) { $null = $quit.Set(); $quit.Dispose(); Start-Sleep -Seconds 2 }
    } catch { }   # another user's icon; it closes when they sign out
    foreach ($name in "$Id Tray", $Id) {
        if (Get-ScheduledTask $name -ErrorAction SilentlyContinue) {
            $null = Disable-ScheduledTask $name
            Stop-ScheduledTask $name
        }
    }
}

function Resume-App([string]$Id) {
    foreach ($name in $Id, "$Id Tray") {
        if (Get-ScheduledTask $name -ErrorAction SilentlyContinue) { $null = Enable-ScheduledTask $name; Start-ScheduledTask $name }
    }
}

# Removes only what the installer created. Call Stop-App first.
function Remove-App([string]$Id, [string]$DisplayName) {
    foreach ($name in "$Id Tray", $Id) { Unregister-ScheduledTask $name -Confirm:$false -ErrorAction SilentlyContinue }
    Remove-Item "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\$DisplayName.lnk" -ErrorAction SilentlyContinue
    foreach ($key in "HKCU:\Software\Classes\AppUserModelId\$Id", "HKLM:\SOFTWARE\$Id", "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Id") {
        Remove-Item $key -Recurse -ErrorAction SilentlyContinue
    }
    $folder = "$env:ProgramFiles\$Id"
    foreach ($f in $appFiles + 'guard.log', 'guard.log.old') { Remove-Item "$folder\$f" -Force -ErrorAction SilentlyContinue }
    if ((Test-Path $folder) -and -not (Get-ChildItem $folder -Force)) { Set-Location $env:SystemRoot; Remove-Item $folder }
}
