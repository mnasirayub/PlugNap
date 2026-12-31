# Icon near the clock. Stays small: the window is a separate process that only exists while it is open.
param([switch]$Show)
$ErrorActionPreference = 'Stop'
$first = $false
$mutex = New-Object Threading.Mutex $true, 'Local\BatteryGuard.Tray', ([ref]$first)
$showEvent = New-Object Threading.EventWaitHandle $false, 'AutoReset', 'Local\BatteryGuard.Show'
$quitEvent = New-Object Threading.EventWaitHandle $false, 'AutoReset', 'Local\BatteryGuard.Quit'
if (-not $first) { if ($Show) { $null = $showEvent.Set() }; exit }
$null = $quitEvent.Reset()

. "$PSScriptRoot\Core.ps1"
. "$PSScriptRoot\Icons.ps1"
. "$PSScriptRoot\Client.ps1"
. "$PSScriptRoot\Notify.ps1"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Turns icon path data (absolute M, L, H, V, C and Z commands) into a GDI+ shape.
function ConvertTo-Shape([string]$Data) {
    $shape = New-Object Drawing.Drawing2D.GraphicsPath
    $parts = [regex]::Matches($Data, '[A-Z]|-?\d*\.?\d+'); $i = 0; $command = ''
    [single]$x = 0; [single]$y = 0; [single]$startX = 0; [single]$startY = 0
    while ($i -lt $parts.Count) {
        if ($parts[$i].Value -match '[A-Z]') { $command = $parts[$i++].Value }
        if ($command -eq 'Z') { $shape.CloseFigure(); $x = $startX; $y = $startY; continue }
        $count = @{ M = 2; L = 2; H = 1; V = 1; C = 6 }[$command]
        $n = [single[]]@(for ($k = 0; $k -lt $count; $k++) { [single]::Parse($parts[$i++].Value, [Globalization.CultureInfo]::InvariantCulture) })
        switch ($command) {
            'M' { $shape.StartFigure(); $x = $startX = $n[0]; $y = $startY = $n[1]; $command = 'L' }
            'L' { $shape.AddLine($x, $y, $n[0], $n[1]); $x = $n[0]; $y = $n[1] }
            'H' { $shape.AddLine($x, $y, $n[0], $y); $x = $n[0] }
            'V' { $shape.AddLine($x, $y, $x, $n[0]); $y = $n[0] }
            'C' { $shape.AddBezier($x, $y, $n[0], $n[1], $n[2], $n[3], $n[4], $n[5]); $x = $n[4]; $y = $n[5] }
        }
    }
    , $shape
}

function New-TrayIcon([string]$Name, [string]$Color) {
    $bmp = New-Object Drawing.Bitmap 32, 32
    $canvas = [Drawing.Graphics]::FromImage($bmp)
    $canvas.SmoothingMode = 'AntiAlias'; $canvas.PixelOffsetMode = 'HighQuality'; $canvas.ScaleTransform(32 / 24, 32 / 24)
    $brush = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml($Color))
    $shape = ConvertTo-Shape $icons[$Name]
    $canvas.FillPath($brush, $shape)
    $png = New-Object IO.MemoryStream; $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png)
    foreach ($d in $canvas, $brush, $shape, $bmp) { $d.Dispose() }
    # Wrap the PNG as an .ico so no native icon handle has to be freed by hand.
    $ico = New-Object IO.MemoryStream; $out = New-Object IO.BinaryWriter $ico
    foreach ($v in 0, 1, 1) { $out.Write([uint16]$v) }
    foreach ($v in 32, 32, 0, 0) { $out.Write([byte]$v) }
    foreach ($v in 1, 32) { $out.Write([uint16]$v) }
    $out.Write([uint32]$png.Length); $out.Write([uint32]22); $out.Write($png.ToArray())
    $ico.Position = 0
    New-Object Drawing.Icon $ico
}

$script:lastState = ''; $script:iconKey = ''; $script:window = $null
$tray = New-Object System.Windows.Forms.NotifyIcon

# An alert must never be lost, so a plain balloon stands in if Windows refuses the notification.
function Send-Notice([string]$Title, [string]$Text, [string]$Image) {
    try { Show-Notice $Title $Text $Image }
    catch { $tray.ShowBalloonTip(10000, $Title, $Text, $(if ($Image -eq 'warning.png') { 'Warning' } else { 'None' })) }
}

function Update-Tray {
    $status = Send-Request 'STATUS'
    $battery = $(if ($status) { $status.Battery } else { New-Battery })
    $text = Get-StatusText $battery $status
    $tip = $(if ($battery.Present) { "$($battery.Percent)%  $text" } else { $text })
    $tray.Text = $tip.Substring(0, [Math]::Min(63, $tip.Length))
    $state = $(if ($status) { $status.State } else { 'None' })
    $look = Get-StatusLook $battery $status
    $color = $(if ($look.Warn) { '#F29A4A' } elseif (Get-Dark 'SystemUsesLightTheme') { '#FFFFFF' } else { '#14212B' })
    if ("$($look.Icon)$color" -ne $script:iconKey) {
        $old = $tray.Icon; $tray.Icon = New-TrayIcon $look.Icon $color; if ($old) { $old.Dispose() }
        $script:iconKey = "$($look.Icon)$color"; $tray.Visible = $true
    }
    $unplug = $state -eq 'Fault' -or ($state -eq 'Unsupported' -and $battery.OnAc -and $battery.Percent -ge $status.Limit)
    $alert = $(if ($unplug) { 'unplug' } else { $state })
    if ($alert -ne $script:lastState) {
        if ($unplug) { Send-Notice 'Unplug the charger' $text 'warning.png' }
        elseif ($alert -eq 'Holding' -and $script:lastState -eq 'Normal') { Send-Notice "Charging stopped at $($battery.Percent)%" "Charging starts again at $($status.Start)%." 'stopped.png' }
        $script:lastState = $alert
    }
}

function Open-Window {
    # Clicking the icon also takes focus from an open window, which closes it. Do not open it again at once.
    if ($script:window -and (-not $script:window.HasExited -or ((Get-Date) - $script:window.ExitTime).TotalMilliseconds -lt 500)) { return }
    if ($script:window) { $script:window.Dispose() }
    $start = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe", "-NoProfile -STA -ExecutionPolicy RemoteSigned -File `"$PSScriptRoot\Window.ps1`""
    $start.UseShellExecute = $false   # shares this process's hidden console, so nothing flashes
    $script:window = [Diagnostics.Process]::Start($start)
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$null = $menu.Items.Add('Open', $null, { Open-Window })
$null = $menu.Items.Add('Hide icon until next sign-in', $null, { [Windows.Forms.Application]::ExitThread() })
$tray.ContextMenuStrip = $menu
$tray.Add_MouseClick({ if ($_.Button -eq 'Left') { Open-Window } })

$script:beat = 0
$poll = New-Object System.Windows.Forms.Timer
$poll.Interval = 1000
$poll.Add_Tick({
    try {
        if ($quitEvent.WaitOne(0)) { [Windows.Forms.Application]::ExitThread(); return }
        if ($showEvent.WaitOne(0)) { Open-Window }
        $script:beat++
        $open = $script:window -and -not $script:window.HasExited
        if ($script:beat % $(if ($open) { 3 } else { 5 }) -eq 0) { Update-Tray }
        if ($script:beat % 300 -eq 20) { [GC]::Collect() }
    } catch { }
})
try { Register-Notice } catch { }
# Stop using the battery before the laptop sleeps or shuts down.
[Microsoft.Win32.SystemEvents]::add_SessionEnding({ $null = Send-Request 'REST' })
[Microsoft.Win32.SystemEvents]::add_PowerModeChanged({ if ($_.Mode -eq 'Suspend') { $null = Send-Request 'REST' } })
Update-Tray
$poll.Start()
if ($Show) { Open-Window }
try { [Windows.Forms.Application]::Run() }
finally {
    if ($script:window -and -not $script:window.HasExited) { $script:window.Kill() }
    $tray.Visible = $false; $tray.Dispose(); $mutex.Dispose()
}
