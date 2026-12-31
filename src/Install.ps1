# Installs or updates PlugNap. Needs administrator permission once.
$ErrorActionPreference = 'Stop'
$target = "$env:ProgramFiles\PlugNap"
$psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
. "$PSScriptRoot\Setup.ps1"

try {
Stop-App 'PlugNap'
Stop-App 'BatteryGuard'
$null = New-Item -ItemType Directory $target -Force
foreach ($f in $appFiles) { Copy-Item "$PSScriptRoot\$f" $target -Force }

$key = 'HKLM:\SOFTWARE\PlugNap'
if (-not (Test-Path $key)) {
    # Keep the levels chosen in a version before 1.1.
    if (Test-Path 'HKLM:\SOFTWARE\BatteryGuard') { Copy-Item 'HKLM:\SOFTWARE\BatteryGuard' $key } else { $null = New-Item $key -Force }
}
$report = "$target\report.xml"
try {
    $null = powercfg.exe /batteryreport /xml /output $report
    $design = ([xml](Get-Content $report -Raw)).BatteryReport.Batteries.Battery | Select-Object -First 1
    Set-ItemProperty $key DesignMwh ([int]$design.DesignCapacity) -Type DWord
} catch { Write-Warning 'Design capacity unavailable; health will not be shown.' }
finally { Remove-Item $report -ErrorAction SilentlyContinue }

$common = @{ AllowStartIfOnBatteries = $true; DontStopIfGoingOnBatteries = $true; MultipleInstances = 'IgnoreNew'; ExecutionTimeLimit = [TimeSpan]::Zero }
$run = '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "{0}\{1}"'

# The repeating trigger restarts the guard within a minute if it ever stops.
$again = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 1)
$null = Register-ScheduledTask 'PlugNap' -Force -Description 'Stops charging at the level you choose, so the battery lasts longer.' `
    -Action (New-ScheduledTaskAction -Execute $psExe -Argument ($run -f $target, 'Guard.ps1')) `
    -Trigger (New-ScheduledTaskTrigger -AtStartup), $again `
    -Principal (New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest) `
    -Settings (New-ScheduledTaskSettingsSet @common)

$conhost = "$env:SystemRoot\System32\conhost.exe"
$trayArgs = '--headless "{0}" -NoProfile -STA -ExecutionPolicy RemoteSigned -File "{1}\Tray.ps1"' -f $psExe, $target
$null = Register-ScheduledTask 'PlugNap Tray' -Force -Description 'Shows the PlugNap icon near the clock.' `
    -Action (New-ScheduledTaskAction -Execute $conhost -Argument $trayArgs) `
    -Trigger (New-ScheduledTaskTrigger -AtLogOn) `
    -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545') `
    -Settings (New-ScheduledTaskSettingsSet @common)

$link = (New-Object -ComObject WScript.Shell).CreateShortcut("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\PlugNap.lnk")
$link.TargetPath = $conhost; $link.Arguments = "$trayArgs -Show"; $link.IconLocation = "$target\app.ico"
$link.Save()

$entry = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PlugNap'
$null = New-Item $entry -Force
Set-ItemProperty $entry DisplayName 'PlugNap'
Set-ItemProperty $entry DisplayVersion '1.3.0'
Set-ItemProperty $entry Comments 'Stops charging at the level you choose, so the battery lasts longer.'
Set-ItemProperty $entry DisplayIcon "$target\app.ico"
Set-ItemProperty $entry UninstallString ('"{0}" -NoProfile -ExecutionPolicy RemoteSigned -File "{1}\Uninstall.ps1"' -f $psExe, $target)
Set-ItemProperty $entry NoModify 1 -Type DWord
Set-ItemProperty $entry NoRepair 1 -Type DWord

Start-ScheduledTask 'PlugNap'
Start-ScheduledTask 'PlugNap Tray'
Remove-App 'BatteryGuard' 'Battery Guard'
Write-Host 'PlugNap is installed. Its icon is near the clock.'
} catch {
    # Never leave an older version switched off: it may be holding the battery right now.
    Resume-App $(if (Get-ScheduledTask 'PlugNap' -ErrorAction SilentlyContinue) { 'PlugNap' } else { 'BatteryGuard' })
    Write-Warning "Installation failed: $($_.Exception.Message)"
    $null = Read-Host 'Press Enter to close'
    exit 1
}
