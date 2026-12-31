# Installs or updates Battery Guard. Needs administrator permission once.
$ErrorActionPreference = 'Stop'
$target = "$env:ProgramFiles\BatteryGuard"
$psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
. "$PSScriptRoot\Setup.ps1"

try {
Stop-BatteryGuard
$null = New-Item -ItemType Directory $target -Force
foreach ($f in $appFiles) { Copy-Item "$PSScriptRoot\$f" $target -Force }

$key = 'HKLM:\SOFTWARE\BatteryGuard'
if (-not (Test-Path $key)) { $null = New-Item $key -Force }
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
$null = Register-ScheduledTask 'BatteryGuard' -Force -Description 'Stops battery charging at the chosen limit.' `
    -Action (New-ScheduledTaskAction -Execute $psExe -Argument ($run -f $target, 'Guard.ps1')) `
    -Trigger (New-ScheduledTaskTrigger -AtStartup), $again `
    -Principal (New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest) `
    -Settings (New-ScheduledTaskSettingsSet @common)

$conhost = "$env:SystemRoot\System32\conhost.exe"
$trayArgs = '--headless "{0}" -NoProfile -STA -ExecutionPolicy RemoteSigned -File "{1}\Tray.ps1"' -f $psExe, $target
$null = Register-ScheduledTask 'BatteryGuard Tray' -Force -Description 'Battery Guard icon near the clock.' `
    -Action (New-ScheduledTaskAction -Execute $conhost -Argument $trayArgs) `
    -Trigger (New-ScheduledTaskTrigger -AtLogOn) `
    -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545') `
    -Settings (New-ScheduledTaskSettingsSet @common)

$link = (New-Object -ComObject WScript.Shell).CreateShortcut("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Battery Guard.lnk")
$link.TargetPath = $conhost; $link.Arguments = "$trayArgs -Show"; $link.IconLocation = "$target\app.ico"
$link.Save()

$entry = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\BatteryGuard'
$null = New-Item $entry -Force
Set-ItemProperty $entry DisplayName 'Battery Guard'
Set-ItemProperty $entry DisplayVersion '1.0.0'
Set-ItemProperty $entry DisplayIcon "$target\app.ico"
Set-ItemProperty $entry UninstallString ('"{0}" -NoProfile -ExecutionPolicy RemoteSigned -File "{1}\Uninstall.ps1"' -f $psExe, $target)
Set-ItemProperty $entry NoModify 1 -Type DWord
Set-ItemProperty $entry NoRepair 1 -Type DWord

Start-ScheduledTask 'BatteryGuard'
Start-ScheduledTask 'BatteryGuard Tray'
Write-Host 'Battery Guard is installed. Its icon is near the clock.'
} catch {
    # Never leave an older version switched off: it may be holding the battery right now.
    foreach ($name in 'BatteryGuard', 'BatteryGuard Tray') {
        if (Get-ScheduledTask $name -ErrorAction SilentlyContinue) { $null = Enable-ScheduledTask $name; Start-ScheduledTask $name }
    }
    Write-Warning "Installation failed: $($_.Exception.Message)"
    $null = Read-Host 'Press Enter to close'
    exit 1
}
