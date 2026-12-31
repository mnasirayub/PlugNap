param([string]$Core = "$PSScriptRoot\..\src\Core.ps1")
$ErrorActionPreference = 'Stop'
. $Core
. "$(Split-Path $Core)\Hardware.ps1"
. "$PSScriptRoot\ThinkPad.ps1"

class FakeLaptop {
    [string]$Kind = 'switch'; $B; [string]$Mode = 'Normal'; [bool]$Supported = $true; [bool]$IgnoresInhibit; [bool]$RejectsWrites; [bool]$BatteryFails; [bool]$Plugged = $true; [bool]$RejectsDrain; [int]$Drains
    $Writes = [System.Collections.ArrayList]@()
    FakeLaptop() { $this.B = [pscustomobject]@{ Present = $true; OnAc = $true; Charging = $true; Percent = 80; FullMwh = 60000 } }
    [string] ReadMode() { if ($this.Supported) { return $this.Mode } return 'Unknown' }
    [bool] Write([bool]$inhibit) {
        $null = $this.Writes.Add($inhibit)
        if ($this.RejectsWrites) { return $false }
        if ($this.Mode -eq 'Discharging') { $this.B.OnAc = $this.Plugged }
        $this.Mode = $(if ($inhibit) { 'Inhibited' } else { 'Normal' })
        $this.B.Charging = $this.B.OnAc -and (-not $inhibit -or $this.IgnoresInhibit)
        return $true
    }
    [bool] Drain() {
        $this.Drains++
        if ($this.RejectsDrain) { return $true }   # this firmware says yes even when it refuses
        $this.Mode = 'Discharging'; $this.B.OnAc = $false; $this.B.Charging = $false; return $true
    }
    [object] ReadBattery() { if ($this.BatteryFails) { throw 'no battery' } return $this.B.PSObject.Copy() }   # a snapshot, like the real one
}
# A laptop whose firmware keeps the limit by itself.
class FakeLimitLaptop {
    [string]$Kind = 'limit'; [int[]]$Levels = @(60, 80, 100); $B; [int]$Set = 100; [int]$SetStart = 0; [bool]$Readable = $true; [bool]$Refuses; [bool]$Works = $true; [int]$Applies
    FakeLimitLaptop() { $this.B = [pscustomobject]@{ Present = $true; OnAc = $true; Charging = $true; Percent = 70; FullMwh = 60000 } }
    [bool] Ready() { return $this.Works }
    [int] ReadLimit() { if ($this.Readable) { return $this.Set } return -1 }
    [bool] Apply([int]$l, [int]$s) { $this.Applies++; if ($this.Refuses) { return $false } $this.Set = $l; $this.SetStart = $s; return $true }
    [object] ReadBattery() { return $this.B.PSObject.Copy() }
}
class MemoryStore {
    [int]$Limit = 95; $Start; [bool]$Enabled = $true; [bool]$UseBattery
    [object] Load() { return [pscustomobject]@{ Limit = $this.Limit; Start = $this.Start; Enabled = $this.Enabled; UseBattery = $this.UseBattery } }
    [void] Save([int]$l, [int]$s, [bool]$e, [bool]$u) { $this.UseBattery = $u; $this.Limit = $l; $this.Start = $s; $this.Enabled = $e }
}
function Start-Guard { $script:g = New-Guard $hw $store { $script:now } }
function Use-Limit([int[]]$Levels = @(60, 80, 100)) { $script:hw = [FakeLimitLaptop]::new(); $hw.Levels = $Levels; Start-Guard }
function TickAt([int[]]$Percent) { foreach ($p in $Percent) { $hw.B.Percent = $p; $script:now += 15000; $g.Tick() } }
# Limit 80, start 60, battery use on, someone signed in.
function Use-Battery { $null = $g.SetLimit(80); $null = $g.SetStart(60); $g.SetUseBattery($true); $g.Contact() }
function Go([int[]]$Percent) { foreach ($p in $Percent) { $g.Contact(); TickAt $p } }
function Eq($Want, $Got) { if ("$Want" -cne "$Got") { throw "expected '$Want', got '$Got'" } }

$tests = [ordered]@{
    'charges below the limit' = { TickAt 94; Eq Normal $hw.Mode; Eq 0 $hw.Writes.Count }
    'stops at 95 by default' = { TickAt 95; Eq Inhibited $hw.Mode; Eq Holding $g.State }
    'does not restart just under the limit' = { TickAt 95, 94, 91; Eq Inhibited $hw.Mode }
    'restarts five points below' = { TickAt 95, 90; Eq Normal $hw.Mode }
    'writes only on change' = { TickAt 95, 95, 94; Eq 1 $hw.Writes.Count }
    'user limit is used and saved' = { $null = $g.SetLimit(80); TickAt 80; Eq Inhibited $hw.Mode; Eq 80 $store.Limit }
    'raising the limit restarts charging at once' = { TickAt 95; $null = $g.SetLimit(98); Eq Normal $hw.Mode }
    'limit outside 50-100 is refused' = { Eq $false $g.SetLimit(49); Eq $false $g.SetLimit(101); Eq 95 $store.Limit }
    'corrupt saved limit becomes 95' = { $store.Limit = 3; Start-Guard; Eq 95 $g.Limit }
    'limit 100 stops when full' = { $null = $g.SetLimit(100); TickAt 99; Eq Normal $hw.Mode; TickAt 100; Eq Inhibited $hw.Mode }
    'stuck at 99 counts as full' = { $null = $g.SetLimit(100); TickAt 99; $hw.B.Charging = $false; TickAt 99, 99, 99, 99, 99, 99; Eq Inhibited $hw.Mode }
    'full once passes the limit, then returns' = {
        TickAt 95; $g.SetFullOnce($true); TickAt 96; Eq Normal $hw.Mode
        TickAt 100; Eq Inhibited $hw.Mode; Eq $false $g.FullOnce; TickAt 96; Eq Inhibited $hw.Mode }
    'full once ends when unplugged' = { $g.SetFullOnce($true); TickAt 85; $hw.B.OnAc = $false; TickAt 85; Eq $false $g.FullOnce }
    'full once chosen on battery waits for the charger' = { $hw.B.OnAc = $false; TickAt 85; $g.SetFullOnce($true); TickAt 85; Eq $true $g.FullOnce }
    'turning off restores charging' = { TickAt 95; $g.SetEnabled($false); TickAt 95; Eq Normal $hw.Mode; Eq Off $g.State }
    'release restores charging' = { TickAt 95; $g.Release(); Eq Normal $hw.Mode }
    'release writes nothing if never inhibited' = { TickAt 80; $g.Release(); Eq 0 $hw.Writes.Count }
    'unsupported firmware is never written' = { $hw.Supported = $false; TickAt 99; $g.Release(); Eq 0 $hw.Writes.Count; Eq Unsupported $g.State }
    'unreadable battery means normal charging' = { TickAt 95; $hw.BatteryFails = $true; TickAt 95; Eq Normal $hw.Mode }
    'unknown percent means normal charging' = { TickAt 95, -1; Eq Normal $hw.Mode }
    'reapplies when another tool resets it' = { TickAt 95, 93; $hw.Mode = 'Normal'; $hw.B.Charging = $true; TickAt 93; Eq Inhibited $hw.Mode }
    'restart keeps the hold at 93' = { TickAt 95, 93; Start-Guard; TickAt 93; Eq Inhibited $hw.Mode }
    'fault when charging continues anyway' = { $hw.IgnoresInhibit = $true; TickAt 95; Eq Holding $g.State; TickAt 95, 95, 95; Eq Fault $g.State }
    'fault when writes are rejected' = { $hw.RejectsWrites = $true; TickAt 95, 95, 95; Eq Fault $g.State }
    'fault clears when it works again' = { $hw.RejectsWrites = $true; TickAt 95, 95, 95; $hw.RejectsWrites = $false; TickAt 95, 95; Eq Holding $g.State }
    'on battery nothing is inhibited' = { $hw.B.OnAc = $false; $hw.B.Charging = $false; TickAt 97; Eq 0 $hw.Writes.Count }
    'hold is released when low on battery' = { TickAt 95; $hw.B.OnAc = $false; TickAt 70; Eq Normal $hw.Mode }
    'request: status' = { TickAt 95; Eq 'OK limit=95 start=90 enabled=1 usebattery=0 fullonce=0 state=Holding percent=95 ac=1 charging=1 control=switch' (Invoke-Request 'STATUS' $g) }
    'request: limit applies at once' = { TickAt 85; $null = Invoke-Request 'LIMIT 80' $g; Eq Inhibited $hw.Mode }
    'request: switches' = { $null = Invoke-Request 'ENABLED 0' $g; $null = Invoke-Request 'FULLONCE 1' $g; Eq $false $store.Enabled; Eq $true $g.FullOnce }
    'request: garbage is refused' = {
        foreach ($s in $null, '', 'LIMIT', 'LIMIT 0', 'LIMIT -80', 'LIMIT 80 90', 'LIMIT 99999999999', 'ENABLED 2', 'limit 80', "LIMIT 80`n", 'SHIP 1', ('A' * 5000)) { Eq ERR (Invoke-Request $s $g) }
        Eq 95 $store.Limit }
    'status reply round-trips' = { $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g); Eq 95 $s.Limit; Eq $true $s.Enabled; Eq $true ($null -eq (ConvertFrom-Status 'ERR')) }
    'health is full over design' = { Eq 86 (Get-HealthPercent 60445 70070); Eq -1 (Get-HealthPercent 60445 0); Eq 100 (Get-HealthPercent 72000 70070) }
    'text: charging, holding, fault, not running' = {
        $s = ConvertFrom-Status 'OK limit=80 start=75 enabled=1 usebattery=0 fullonce=0 state=Normal percent=70 ac=1 charging=1 control=switch'
        Eq 'Charging. Stops at 80%.' (Get-StatusText $hw.B $s)
        $s.State = 'Holding'; Eq 'Not charging. Starts again at 75%.' (Get-StatusText $hw.B $s)
        $s.State = 'Fault'; Eq 'Charging did not stop. Unplug the charger.' (Get-StatusText $hw.B $s)
        Eq $true ((Get-StatusText $hw.B $null) -like 'The limit is not running*') }
}
$tests['fault when something keeps switching charging back on'] = {
    TickAt 95
    foreach ($p in 96, 97, 98) { $hw.Mode = 'Normal'; $hw.B.Charging = $true; TickAt $p }
    Eq Fault $g.State; Eq Inhibited $hw.Mode }
$tests['one reset is repaired without a fault'] = { TickAt 95; $hw.Mode = 'Normal'; $hw.B.Charging = $true; TickAt 95, 95; Eq Holding $g.State }
$tests['unplugging hands charging back at once'] = { TickAt 95; $hw.B.OnAc = $false; TickAt 95; Eq Normal $hw.Mode }
$tests['plugging in again inside the gap holds again'] = { TickAt 95; $hw.B.OnAc = $false; TickAt 94; $hw.B.OnAc = $true; TickAt 94; Eq Inhibited $hw.Mode; Eq Holding $g.State }
$tests['choosing a limit cancels full once'] = { $g.SetFullOnce($true); $null = $g.SetLimit(95); Eq $false $g.FullOnce }
$tests['rapid requests do not flood the firmware'] = {
    TickAt 85
    foreach ($i in 1..50) { $null = $g.SetLimit(50); $null = $g.SetLimit(100) }
    Eq $true ($hw.Writes.Count -le 1); Eq $true $g.TickSoon; TickAt 85; Eq Normal $hw.Mode; Eq $false $g.TickSoon }
$tests['uninstall: restores, and refuses when unsure'] = {
    $hw.Mode = 'Inhibited'; Eq $true (Restore-Charging $hw $true 0); Eq Normal $hw.Mode
    $hw.Mode = 'Inhibited'; $hw.RejectsWrites = $true; Eq $false (Restore-Charging $hw $true 0)
    $hw.Supported = $false; Eq $false (Restore-Charging $hw $true 0); Eq $true (Restore-Charging $hw $false 0) }
$tests['icon follows the battery'] = {
    $s = ConvertFrom-Status 'OK limit=95 start=90 enabled=1 usebattery=0 fullonce=0 state=Normal percent=80 ac=1 charging=1 control=switch'; $b = $hw.B
    Eq bolt (Get-StatusLook $b $s).Icon; $b.Charging = $false; Eq battery-full (Get-StatusLook $b $s).Icon
    $b.OnAc = $false; Eq battery-full (Get-StatusLook $b $s).Icon; $b.Percent = 10; Eq battery-low (Get-StatusLook $b $s).Icon
    $s.State = 'Fault'; Eq warning (Get-StatusLook $b $s).Icon; Eq $true (Get-StatusLook $b $null).Warn }
$tests['status carries the battery for the tray icon'] = {
    TickAt 72; $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g)
    Eq 72 $s.Battery.Percent; Eq $true $s.Battery.OnAc; Eq $true $s.Battery.Charging; Eq $true $s.Battery.Present
    $hw.BatteryFails = $true; TickAt 72; $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g); Eq -1 $s.Battery.Percent; Eq $false $s.Battery.Present }
$tests['unsupported laptop still reports its battery'] = { $hw.Supported = $false; TickAt 72; Eq 72 (ConvertFrom-Status (Invoke-Request 'STATUS' $g)).Battery.Percent }
$tests['holding never shows a charging icon, even if the reading is old'] = { TickAt 95; $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g); Eq battery-full (Get-StatusLook $s.Battery $s).Icon }
$tests['a stopped guard is named before a missing battery'] = { Eq $true ((Get-StatusText (New-Battery) $null) -like 'The limit is not running*') }
$tests['notification names its picture and escapes text'] = {
    . "$PSScriptRoot\..\src\Notify.ps1"
    $x = [xml](New-NoticeXml 'A & B' '<95%' 'warning.png')
    Eq 'A & B' $x.toast.visual.binding.text[0]; Eq '<95%' $x.toast.visual.binding.text[1]
    $file = ([Uri]$x.toast.visual.binding.image.src).LocalPath; Eq $true (Test-Path $file) }
$tests['every installed file exists'] = {
    $line = (Get-Content "$PSScriptRoot\..\src\Setup.ps1" -Raw) -match '(?s)\$appFiles = (.+?)\r?\n\$'; $names = [regex]::Matches($Matches[1], "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }
    Eq 14 $names.Count; foreach ($n in $names) { if (-not (Test-Path "$PSScriptRoot\..\src\$n")) { throw "missing $n" } } }
$tests['charging waits for the chosen start level'] = { Eq $true $g.SetStart(60); TickAt 95, 90, 75, 61; Eq Inhibited $hw.Mode; TickAt 60; Eq Normal $hw.Mode; TickAt 80, 94; Eq Normal $hw.Mode; TickAt 95; Eq Inhibited $hw.Mode }
$tests['start level is saved and survives a restart'] = { $null = $g.SetStart(60); Eq 60 $store.Start; Start-Guard; Eq 60 $g.Start }
$tests['start level must stay 20 to limit minus 5'] = { Eq $false $g.SetStart(19); Eq $false $g.SetStart(91); Eq $true $g.SetStart(20); Eq $true $g.SetStart(90) }
$tests['corrupt saved start level becomes limit minus 5'] = { foreach ($v in 0, 94, 200, -5) { $store.Start = $v; Start-Guard; Eq 90 $g.Start } }
$tests['changing the limit keeps the distance'] = { $null = $g.SetStart(75); $null = $g.SetLimit(80); Eq 60 $g.Start; Eq 60 $store.Start; $null = $g.SetLimit(100); Eq 80 $g.Start }
$tests['start level never falls below 20'] = { $null = $g.SetStart(40); $null = $g.SetLimit(50); Eq 20 $g.Start }
$tests['changing the start level does not restart charging by itself'] = { TickAt 95; $null = $g.SetStart(60); Eq Inhibited $hw.Mode; Eq 1 $hw.Writes.Count }
$tests['raising the start level above the charge starts charging'] = { $null = $g.SetStart(60); TickAt 95, 80; $script:now += 5000; $null = $g.SetStart(85); Eq Normal $hw.Mode }
$tests['request: start level'] = { Eq 'OK limit=95 start=70' (Invoke-Request 'START 70' $g).Substring(0, 20); Eq ERR (Invoke-Request 'START 93' $g); Eq 70 (ConvertFrom-Status (Invoke-Request 'STATUS' $g)).Start }
$tests['battery use: off by default'] = { TickAt 95, 95, 95; Eq 0 $hw.Drains }
$tests['battery use: runs down to the start level, then charges to the limit'] = {
    Use-Battery; Go 79, 80, 80; Eq Discharging $hw.Mode; Eq Draining $g.State; Go 75, 61; Eq Discharging $hw.Mode
    Go 60; Eq Normal $hw.Mode; Eq $true $hw.B.OnAc; Go 61, 79; Eq Normal $hw.Mode; Go 80, 80; Eq Discharging $hw.Mode }
$tests['battery use: never starts without the charger'] = { Use-Battery; $hw.B.OnAc = $false; $hw.Plugged = $false; Go 90, 90, 90; Eq 0 $hw.Drains }
$tests['battery use: stops when nobody is there (sleep, sign-out, icon closed)'] = {
    Use-Battery; Go 80, 80; Eq Discharging $hw.Mode; TickAt 78, 78, 78; Eq Inhibited $hw.Mode; TickAt 78, 78; Eq Inhibited $hw.Mode; Go 78; Eq Discharging $hw.Mode }
$tests['battery use: stops at once before sleep or shutdown'] = { Use-Battery; Go 80, 80; $null = Invoke-Request 'REST' $g; Eq Inhibited $hw.Mode; Go 79; Eq Inhibited $hw.Mode; Go 79, 79, 79, 79; Eq Discharging $hw.Mode }
$tests['battery use: a restarted guard always ends it'] = { Use-Battery; Go 80, 80, 70; Start-Guard; TickAt 70; Eq Normal $hw.Mode }
$tests['battery use: release ends it'] = { Use-Battery; Go 80, 80; $g.Release(); Eq Normal $hw.Mode }
$tests['battery use: unreadable battery ends it'] = { Use-Battery; Go 80, 80; $hw.BatteryFails = $true; Go 80; Eq Normal $hw.Mode }
$tests['battery use: unreadable firmware ends it'] = { Use-Battery; Go 80, 80; $hw.Supported = $false; Go 80; Eq $false $hw.Writes[-1]; Eq Normal $hw.Mode }
$tests['battery use: turning the option or the limit off ends it'] = {
    Use-Battery; Go 80, 80; $g.SetUseBattery($false); Eq Inhibited $hw.Mode; Eq 1 $hw.Drains
    $script:now += 5000; $g.SetUseBattery($true); Go 80, 80; Eq Discharging $hw.Mode; $g.SetEnabled($false); Eq Normal $hw.Mode }
$tests['battery use: full once wins'] = { Use-Battery; Go 80, 80; $script:now += 5000; $g.SetFullOnce($true); Eq Normal $hw.Mode; Go 85; Eq $true $g.FullOnce; Eq Normal $hw.Mode }
$tests['battery use: charger really unplugged meanwhile'] = { Use-Battery; Go 80, 80; $hw.Plugged = $false; Go 70, 60, 60; Eq Normal $hw.Mode; Eq $false $hw.B.OnAc; Go 59; Eq Normal $g.State }
$tests['battery use: the pause after it survives the slow charger signal'] = { Use-Battery; Go 80, 80; $null = Invoke-Request 'REST' $g; $hw.B.OnAc = $false; $script:now += 5000; $g.Tick(); Eq Inhibited $hw.Mode }
$tests['battery use: gives up and holds if the firmware refuses'] = { Use-Battery; $hw.RejectsDrain = $true; Go 80, 80, 80, 80, 80, 80, 80; Eq 3 $hw.Drains; Eq Inhibited $hw.Mode; Eq Holding $g.State }
$tests['battery use: uninstall ends it'] = { $null = $hw.Drain(); Eq $true (Restore-Charging $hw $true 0); Eq Normal $hw.Mode }
$tests['battery use: text and icon'] = {
    Use-Battery; Go 80, 80; $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g); Eq $true $s.UseBattery
    Eq 'Running on the battery. Charging starts at 60%.' (Get-StatusText $s.Battery $s); Eq battery-full (Get-StatusLook $s.Battery $s).Icon }
$tests['battery use: request saves the choice'] = { $null = Invoke-Request 'USEBATTERY 1' $g; Eq $true $store.UseBattery; Start-Guard; Eq $true $g.UseBattery; Eq ERR (Invoke-Request 'USEBATTERY 2' $g); Eq ERR (Invoke-Request 'REST 1' $g) }
$tests['battery use: gives up if the firmware keeps leaving the mode'] = {
    Use-Battery; Go 80, 80
    foreach ($i in 1..6) { if ($hw.Mode -eq 'Discharging') { $hw.Mode = 'Normal'; $hw.B.OnAc = $true; $hw.B.Charging = $true }; Go 80 }
    Go 80; Eq $true ($hw.Drains -le 4); Eq Inhibited $hw.Mode }
$tests['battery use: a late "no charger" report is not a failure'] = {
    Use-Battery; Go 80, 80; $hw.B.OnAc = $true; $script:now += 5000; $g.Contact(); $g.Tick(); $script:now += 5000; $g.Tick()
    Eq 1 $hw.Drains; Eq Draining $g.State; $hw.B.OnAc = $false; Go 79; Eq Discharging $hw.Mode }
$tests['battery use: charger still reported after 30 seconds is a failure'] = { Use-Battery; Go 80, 80; $hw.B.OnAc = $true; Go 80, 80, 80; Eq 2 $hw.Drains }
$tests['battery use: a late "charger is back" report does not end the pause'] = { Use-Battery; Go 80, 80; $null = Invoke-Request 'REST' $g; $hw.B.OnAc = $false; $script:now += 20000; $g.Tick(); Eq Inhibited $hw.Mode }
$tests['firmware commands only on tested boards'] = {
    foreach ($b in '8E5C', ' 8e5c ', '8C15', '8C17', '8E3B') { Eq $true (Test-Board $b) }
    foreach ($b in '8E5D', '8E5C1', '', $null) { Eq $false (Test-Board $b) } }
$tests['firmware limit: set once, then left alone'] = { Use-Limit; TickAt 70, 75, 80; Eq 80 $hw.Set; Eq 1 $hw.Applies; $null = $g.SetLimit(60); TickAt 70, 70; Eq 60 $hw.Set; Eq 60 $store.Limit; Eq 2 $hw.Applies }
$tests['firmware limit: takes the nearest level below the wish'] = { Use-Limit; TickAt 70; Eq 80 $g.Limit; $null = $g.SetLimit(79); Eq 60 $g.Limit; $null = $g.SetLimit(55); Eq 60 $g.Limit; Eq $false $g.SetLimit(49); Use-Limit 80, 100; $null = $g.SetLimit(60); Eq 80 $g.Limit }
$tests['firmware limit: free levels with a start level'] = {
    Use-Limit @(); $null = $g.SetLimit(85); $script:now += 5000; $null = $g.SetStart(70); Eq 85 $hw.Set; Eq 70 $hw.SetStart
    $script:now += 5000; $null = $g.SetLimit(50); Eq 55 $hw.Set; Eq 50 $hw.SetStart; Eq 50 $g.Start }
$tests['firmware limit: shows that it is reached'] = {
    Use-Limit; $null = $g.SetLimit(80); $hw.B.Charging = $false; TickAt 80; Eq Holding $g.State
    $s = ConvertFrom-Status (Invoke-Request 'STATUS' $g); Eq '60,80,100' $s.Control; Eq 'Not charging. The limit is reached.' (Get-StatusText $s.Battery $s) }
$tests['firmware limit: put back when another tool changes it'] = { Use-Limit; $null = $g.SetLimit(80); $hw.Set = 100; TickAt 70; Eq 80 $hw.Set }
$tests['firmware limit: unreadable limit is set again after sleep only'] = {
    Use-Limit; $hw.Readable = $false; TickAt 70; $n = $hw.Applies; TickAt 70, 71; Eq $n $hw.Applies; $script:now += 600000; TickAt 71; Eq ($n + 1) $hw.Applies; TickAt 71; Eq ($n + 1) $hw.Applies }
$tests['firmware limit: a refusing laptop is asked three times only'] = { Use-Limit; $hw.Refuses = $true; TickAt 70, 70, 70, 70, 70, 70; Eq 3 $hw.Applies; Eq Unsupported $g.State }
$tests['firmware limit: warns when charging goes on above it'] = { Use-Limit; $null = $g.SetLimit(80); TickAt 82, 82, 82, 82, 82; Eq Normal $g.State; TickAt 83, 84, 85, 86; Eq Fault $g.State }
$tests['firmware limit: off means full charge'] = { Use-Limit; $null = $g.SetLimit(80); $script:now += 5000; $g.SetEnabled($false); Eq 100 $hw.Set; Eq Off $g.State }
$tests['firmware limit: full once, then back'] = { Use-Limit; $null = $g.SetLimit(80); $script:now += 5000; $g.SetFullOnce($true); Eq 100 $hw.Set; TickAt 90; Eq 100 $hw.Set; TickAt 100; Eq 80 $hw.Set; Eq $false $g.FullOnce }
$tests['firmware limit: full once ends when unplugged'] = { Use-Limit; $null = $g.SetLimit(80); $script:now += 5000; $g.SetFullOnce($true); TickAt 90; $hw.B.OnAc = $false; TickAt 89; Eq 80 $hw.Set }
$tests['firmware limit: stays when the guard stops'] = { Use-Limit; TickAt 70; $g.Release(); Eq 80 $hw.Set }
$tests['firmware limit: battery use is not offered'] = { Use-Limit; $g.SetUseBattery($true); Eq $false $g.UseBattery }
$tests['firmware limit: untouched while the interface is missing'] = { Use-Limit; $hw.Works = $false; TickAt 99; Eq 0 $hw.Applies; Eq Unsupported $g.State; Eq $false $g.Touched }
$tests['firmware limit: uninstall removes it'] = {
    Use-Limit; $hw.Set = 80; Eq $true (Restore-Limit $hw $true 0); Eq 100 $hw.Set
    $hw.Set = 80; $hw.Refuses = $true; Eq $false (Restore-Limit $hw $true 0); $hw.Works = $false; Eq $true (Restore-Limit $hw $false 0) }
$tests['pausing laptops report the switch'] = { Eq switch (ConvertFrom-Status (Invoke-Request 'STATUS' $g)).Control }
$tests['ThinkPad: sets both levels'] = {
    $t = [FakeThinkPad]::new(); Eq $true $t.Ready(); Eq 100 $t.ReadLimit(); Eq $true $t.Apply(80, 75); Eq 80 $t.ReadLimit(); Eq 'mode:101 stop:150 start:14B' ($t.Log -join ' ') }
$tests['ThinkPad: start stays below stop at every step'] = { $t = [FakeThinkPad]::new(); foreach ($l in (95, 90), (60, 50), (99, 94), (55, 50)) { Eq $true $t.Apply($l[0], $l[1]) }; Eq $false $t.Broken; Eq 55 $t.High }
$tests['ThinkPad: 100 goes back to automatic charging'] = { $t = [FakeThinkPad]::new(); $null = $t.Apply(80, 75); $t.Log.Clear(); Eq $true $t.Apply(100, 95); Eq 100 $t.ReadLimit(); Eq 'stop:100 start:100 mode:0' ($t.Log -join ' ') }
$tests['ThinkPad: nothing is written without driver or support'] = {
    $t = [FakeThinkPad]::new(); $t.Missing = $true; Eq $false $t.Ready(); Eq $false $t.Apply(80, 75)
    $t = [FakeThinkPad]::new(); $t.NoSupportBit = $true; Eq $false $t.Ready(); Eq $false $t.Apply(80, 75); Eq 0 $t.Log.Count }
$tests['ThinkPad: an ignored level is a failure'] = { $t = [FakeThinkPad]::new(); $t.Ignores = $true; Eq $false $t.Apply(80, 75) }
$tests['ThinkPad: impossible levels are never sent'] = { $t = [FakeThinkPad]::new(); foreach ($l in (80, 78), (40, 30), (101, 50), (80, -1)) { Eq $false $t.Apply($l[0], $l[1]) }; Eq 0 $t.Log.Count }
$tests['laptop maker decides the interface'] = {
    foreach ($m in ('LENOVO', 'ThinkPad T14 Gen 3', 'ThinkPadLaptop'), ('LENOVO', 'IdeaPad 5', 'HpLaptop'), ('ASUSTeK COMPUTER INC.', '', 'AsusLaptop'), ('Acer', '', 'AcerLaptop'), ('Dell Inc.', '', 'DellLaptop'), ('HP', 'ThinkPad', 'HpLaptop'), ('', '', 'HpLaptop')) { Eq $m[2] (Select-Laptop $m[0] $m[1]).GetType().Name } }
$tests['ThinkPad: the driver helper compiles'] = { Initialize-ThinkPadDriver; Eq $true ($null -ne ('PlugNap.ThinkPadDriver' -as [type])) }
$fail = 0
foreach ($t in $tests.GetEnumerator()) {
    try { $script:hw = [FakeLaptop]::new(); $script:store = [MemoryStore]::new(); $script:now = 1000000; Start-Guard; . $t.Value }
    catch { $fail++; "FAIL $($t.Key): $($_.Exception.Message)" }
}
"$($tests.Count - $fail) passed, $fail failed"
exit $fail
