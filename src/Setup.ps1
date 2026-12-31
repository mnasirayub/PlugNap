# Shared by Install.ps1 and Uninstall.ps1.
$appFiles = 'Core.ps1', 'Hardware.ps1', 'Icons.ps1', 'Client.ps1', 'Notify.ps1', 'Guard.ps1', 'Tray.ps1', 'Window.ps1', 'Setup.ps1', 'Uninstall.ps1',
    'app.ico', 'app.png', 'stopped.png', 'warning.png'
$identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $self = (Get-PSCallStack)[1].ScriptName
    try { $child = Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -ExecutionPolicy RemoteSigned -File `"$self`""
    } catch { Write-Warning 'Administrator permission is needed. Nothing was changed.'; Start-Sleep -Seconds 6 }
    exit
}

function Stop-BatteryGuard {
    $quit = $null
    try {
        if ([Threading.EventWaitHandle]::TryOpenExisting('Local\BatteryGuard.Quit', [ref]$quit)) { $null = $quit.Set(); $quit.Dispose(); Start-Sleep -Seconds 2 }
    } catch { }   # another user's icon; it closes when they sign out
    foreach ($name in 'BatteryGuard Tray', 'BatteryGuard') {
        if (Get-ScheduledTask $name -ErrorAction SilentlyContinue) {
            $null = Disable-ScheduledTask $name
            Stop-ScheduledTask $name
        }
    }
}
