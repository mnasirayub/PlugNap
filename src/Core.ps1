# Decision logic only: no hardware, no UI. Everything here is covered by tests\Tests.ps1.

$script:DefaultLimit = 95

function Test-Limit([int]$Value) { $Value -ge 50 -and $Value -le 100 }

# Charging starts again at this level. It stays at least 5 points under the limit so charging does not flicker.
function Test-Start([int]$Value, [int]$Limit) { $Value -ge 20 -and $Value -le $Limit - 5 }

function New-Battery {
    [pscustomobject]@{ Present = $false; OnAc = $false; Charging = $false; Percent = -1; RateMw = 0; RemainingMwh = 0; FullMwh = 0; Cycles = 0 }
}

function Get-HealthPercent([int]$FullMwh, [int]$DesignMwh) {
    if ($FullMwh -le 0 -or $DesignMwh -le 0) { return -1 }
    [Math]::Min(100, [int][Math]::Round($FullMwh * 100.0 / $DesignMwh))
}

# Decides when charging must stop and keeps the firmware in that state.
# Anything unknown falls back to normal charging. The firmware is never written unless it first answered a read.
class Guard {
    [string]$State = 'Starting'      # Starting, Normal, Holding, Draining, Off, Unsupported, Fault
    [int]$Limit
    [int]$Start
    [bool]$Enabled
    [bool]$UseBattery                # run from the battery between the limit and the start level
    [bool]$Draining
    [bool]$FullOnce                  # not saved: a restart returns to the limit
    [bool]$TickSoon                  # a change is waiting because requests came too fast
    [bool]$Touched                   # the firmware holds a limit of ours even without the guard
    [string]$Control = 'switch'      # what the laptop offers: switch, range, or its fixed levels such as 60,80,100
    $Battery = (New-Battery)
    hidden $Hw; hidden $Store; hidden [scriptblock]$NowMs
    hidden [bool]$Started; hidden [bool]$Holding; hidden [bool]$Inhibited; hidden [bool]$WasOnAc
    hidden [int]$Failures; hidden [long]$LastWrite; hidden [long]$StalledSince = -1; hidden [long]$LastChange = -1
    hidden [long]$LastContact = -1; hidden [long]$RestUntil = -1; hidden [long]$DrainStarted = -1; hidden [long]$DrainEnded = -1; hidden [int]$DrainFailures

    Guard($hw, $store, [scriptblock]$nowMs) {
        $this.Hw = $hw; $this.Store = $store; $this.NowMs = $nowMs
        $s = $store.Load()
        $this.Limit = $(if (Test-Limit $s.Limit) { $s.Limit } else { $script:DefaultLimit })
        $this.Start = $(if (Test-Start $s.Start $this.Limit) { $s.Start } else { $this.Limit - 5 })
        $this.Enabled = $s.Enabled; $this.UseBattery = $s.UseBattery
    }

    [void] Tick() {
        $this.TickSoon = $false
        $wasInhibited = $this.Inhibited
        $b = $null
        try { $b = $this.Hw.ReadBattery() } catch { }
        if ($null -eq $b) { $b = New-Battery }
        $this.Battery = $b

        $mode = $this.Hw.ReadMode()
        if ($mode -eq 'Unknown') {
            if ($this.Draining) { $null = $this.Apply($false); $this.Draining = $false }
            $this.State = 'Unsupported'; return
        }
        $this.Inhibited = $mode -eq 'Inhibited'
        if (-not $this.Started) {
            $this.Started = $true; $this.Holding = $this.Inhibited
            # An earlier guard may have died while the laptop ran from its battery. Never leave that behind.
            if ($mode -eq 'Discharging') { $null = $this.Apply($false); $this.DrainEnded = [long](& $this.NowMs) }
        }

        # While draining the laptop reports "no charger" because of the drain itself.
        # Windows passes on that change, and the one back, up to half a minute late.
        $settling = $this.DrainEnded -ge 0 -and [long](& $this.NowMs) - $this.DrainEnded -lt 30000
        $onAc = $b.OnAc -or $this.Draining -or $settling

        if ($this.FullOnce -and $this.WasOnAc -and -not $onAc) { $this.FullOnce = $false }
        $this.WasOnAc = $onAc

        $this.Holding = $this.ShouldHold($b)
        if ($this.Holding) { $this.FullOnce = $false }

        $drain = $this.Holding -and $this.UseBattery -and $this.MayDrain()
        if ($this.Draining -and -not $drain) {
            $null = $this.Apply($this.Holding)
            $this.Draining = $false; $this.DrainEnded = [long](& $this.NowMs)
        }
        elseif ($this.Draining) {
            $left = $mode -ne 'Discharging'
            $late = [long](& $this.NowMs) - $this.DrainStarted -lt 30000
            if ($left -or ($b.OnAc -and -not $late)) { $this.DrainFailures++; $this.StartDrain() }
            elseif (-not $b.OnAc) { $this.DrainFailures = 0 }
        }
        elseif ($drain -and $b.OnAc -and $this.Inhibited -and $wasInhibited) { $this.StartDrain() }
        elseif ($this.Holding -and $onAc) { $this.EnforceHold($b, $wasInhibited) }
        else {
            # Also on battery: a laptop that is switched off next must still be able to charge.
            $this.Failures = 0
            if ($this.Inhibited) { $null = $this.Apply($false) }
        }

        $this.State = $(if (-not $this.Enabled) { 'Off' } elseif ($this.Draining) { 'Draining' } elseif ($this.Failures -ge 3) { 'Fault' } elseif ($this.Inhibited) { 'Holding' } else { 'Normal' })
    }

    # Hands charging back to the laptop.
    [void] Release() {
        if ($this.Draining) { $this.Draining = $false; $this.Inhibited = $true }
        for ($i = 0; $i -lt 3 -and $this.Inhibited; $i++) { $null = $this.Apply($false) }
        $this.Holding = $false
    }

    # The icon calls in every few seconds. Silence means sleep, sign-out or a closed icon: then the battery is not used.
    [void] Contact() { $this.LastContact = [long](& $this.NowMs) }
    [void] Rest() { $this.RestUntil = [long](& $this.NowMs) + 60000; if ($this.Draining) { $this.Tick() } }
    hidden [bool] MayDrain() {
        $now = [long](& $this.NowMs)
        return $this.DrainFailures -lt 3 -and $this.LastContact -ge 0 -and $now - $this.LastContact -lt 25000 -and $now -ge $this.RestUntil
    }
    hidden [void] StartDrain() {
        $this.DrainStarted = [long](& $this.NowMs)
        $null = $this.Hw.Drain()
        $this.Draining = $this.Hw.ReadMode() -eq 'Discharging'
        if ($this.Draining) { $this.Inhibited = $false } else { $this.DrainFailures++; $null = $this.Apply($true) }
    }

    [bool] SetLimit([int]$value) {
        if (-not (Test-Limit $value)) { return $false }
        $this.FullOnce = $false
        if ($this.Limit -ne $value) {
            $this.Start = [Math]::Max(20, $value - ($this.Limit - $this.Start))   # both levels move together
            $this.Limit = $value
            $this.Changed($true)
        }
        return $true
    }
    [bool] SetStart([int]$value) {
        if (-not (Test-Start $value $this.Limit)) { return $false }
        if ($this.Start -ne $value) { $this.Start = $value; $this.Changed($false) }
        return $true
    }
    [void] SetEnabled([bool]$value) { if ($this.Enabled -ne $value) { $this.Enabled = $value; $this.Changed($true) } }
    [void] SetUseBattery([bool]$value) { if ($this.UseBattery -ne $value) { $this.UseBattery = $value; $this.DrainFailures = 0; $this.Changed($false) } }
    [void] SetFullOnce([bool]$value) { if ($this.FullOnce -ne $value) { $this.FullOnce = $value; $this.Changed($true) } }

    # A new limit applies at once instead of waiting for the start level.
    hidden [void] Changed([bool]$recheck) {
        $this.Store.Save($this.Limit, $this.Start, $this.Enabled, $this.UseBattery)
        if ($recheck) { $this.Started = $true; $this.Holding = $false }
        $now = [long](& $this.NowMs)
        if ($this.LastChange -ge 0 -and $now - $this.LastChange -lt 2000) { $this.TickSoon = $true; return }
        $this.LastChange = $now
        $this.Tick()
    }

    hidden [bool] ShouldHold($b) {
        $stalled = $this.IsStalled($b)
        if (-not $this.Enabled -or -not $b.Present -or $b.Percent -lt 0) { return $false }
        $target = $(if ($this.FullOnce) { 100 } else { $this.Limit })
        if ($b.Percent -ge $target) { return $true }
        if ($target -eq 100 -and $b.Percent -ge 98 -and $stalled) { return $true }
        return $this.Holding -and $b.Percent -gt $this.Start
    }

    # Some batteries finish at 98-99 % and simply stop drawing current.
    hidden [bool] IsStalled($b) {
        if (-not $b.OnAc -or $b.Charging -or $this.Inhibited) { $this.StalledSince = -1; return $false }
        $now = [long](& $this.NowMs)
        if ($this.StalledSince -lt 0) { $this.StalledSince = $now }
        return ($now - $this.StalledSince) -ge 60000
    }

    hidden [void] EnforceHold($b, [bool]$wasInhibited) {
        $ok = $true
        if (-not $this.Inhibited) {
            $ok = $this.Apply($true)
            if ($wasInhibited -and $b.Charging) { $ok = $false }   # something else switched charging back on
        }
        elseif ($b.Charging -and ([long](& $this.NowMs) - $this.LastWrite) -ge 10000) { $null = $this.Apply($true); $ok = $false }
        $this.Failures = $(if ($ok) { 0 } else { $this.Failures + 1 })
    }

    hidden [bool] Apply([bool]$inhibit) {
        $this.LastWrite = [long](& $this.NowMs)
        $accepted = $this.Hw.Write($inhibit)
        $mode = $this.Hw.ReadMode()
        if ($mode -ne 'Unknown') { $this.Inhibited = $mode -eq 'Inhibited' }
        return $accepted -and $mode -ne 'Unknown' -and $this.Inhibited -eq $inhibit
    }
}

# For laptops whose firmware keeps the limit by itself, also while asleep or off. The guard sets it and checks it.
class LimitGuard : Guard {
    hidden [int]$Applied = -1; hidden [int]$AppliedStart = -1; hidden [int]$WriteFailures; hidden [int]$Overruns; hidden [long]$LastTick = -1; hidden [string]$Wish

    LimitGuard($hw, $store, [scriptblock]$nowMs) : base($hw, $store, $nowMs) {
        $this.UseBattery = $false
        $this.Control = $(if ($hw.Levels) { $hw.Levels -join ',' } else { 'range' })
        $this.Limit = $this.Allowed($this.Limit)
        $this.FixStart()
    }

    hidden [int] Allowed([int]$value) {
        if (-not $this.Hw.Levels) { return [Math]::Max(55, $value) }
        $below = @($this.Hw.Levels | Where-Object { $_ -le $value } | Sort-Object)
        if ($below) { return $below[-1] }
        return @($this.Hw.Levels | Sort-Object)[0]
    }
    hidden [void] FixStart() { $this.Start = [Math]::Min($this.Limit - 5, [Math]::Max(50, $this.Start)) }

    [bool] SetLimit([int]$value) {
        if (-not (Test-Limit $value)) { return $false }
        return ([Guard]$this).SetLimit($this.Allowed($value))
    }
    [void] SetUseBattery([bool]$value) { }
    [void] Release() { }   # the limit belongs to the firmware now; the uninstaller removes it

    [void] Tick() {
        $this.TickSoon = $false
        $b = $null
        try { $b = $this.Hw.ReadBattery() } catch { }
        if ($null -eq $b) { $b = New-Battery }
        $this.Battery = $b
        if (-not $this.Hw.Ready()) { $this.State = 'Unsupported'; return }
        $this.FixStart()

        if ($this.FullOnce -and (($this.WasOnAc -and -not $b.OnAc) -or $b.Percent -ge 100 -or ($b.Percent -ge 98 -and $this.IsStalled($b)))) { $this.FullOnce = $false }
        $this.WasOnAc = $b.OnAc
        $target = $(if ($this.Enabled -and -not $this.FullOnce) { $this.Limit } else { 100 })

        $now = [long](& $this.NowMs)
        $slept = $this.LastTick -ge 0 -and $now - $this.LastTick -gt 60000
        $this.LastTick = $now
        $newWish = "$target/$($this.Start)"
        if ($newWish -ne $this.Wish) { $this.Wish = $newWish; $this.WriteFailures = 0; $this.Overruns = 0 }

        $current = $this.Hw.ReadLimit()   # -1: this laptop cannot tell
        $right = $(if ($current -ge 0) { $current -eq $target } else { $this.Applied -eq $target -and -not $slept })
        if ($right -and $this.Control -eq 'range' -and $target -lt 100) { $right = $this.AppliedStart -eq $this.Start }
        if ($right) { $this.WriteFailures = 0 }
        elseif ($this.WriteFailures -lt 3) {
            $this.Touched = $true
            if ($this.Hw.Apply($target, $this.Start)) { $this.Applied = $target; $this.AppliedStart = $this.Start } else { $this.Applied = -1; $this.WriteFailures++ }
        }

        $over = $b.OnAc -and $b.Charging -and $target -lt 100 -and $b.Percent -gt $target + 2
        $this.Overruns = $(if ($over) { $this.Overruns + 1 } else { 0 })
        $reached = $b.OnAc -and -not $b.Charging -and $target -lt 100 -and $b.Percent -ge $target - 5
        $this.State = $(if (-not $this.Enabled) { 'Off' } elseif ($this.WriteFailures -ge 3) { 'Unsupported' } elseif ($this.Overruns -ge 4) { 'Fault' } elseif ($reached) { 'Holding' } else { 'Normal' })
    }
}

function New-Guard($Hw, $Store, [scriptblock]$NowMs) {
    if ($Hw.Kind -eq 'limit') { [LimitGuard]::new($Hw, $Store, $NowMs) } else { [Guard]::new($Hw, $Store, $NowMs) }
}

# Used by the uninstaller, like Restore-Charging below, for laptops that keep the limit themselves.
function Restore-Limit($Hw, [bool]$Touched, [int]$PauseMs = 500) {
    if (-not $Touched) { return $true }
    for ($i = 0; $i -lt 3; $i++) {
        if ($Hw.Ready() -and $Hw.Apply(100, 95)) { return $true }
        Start-Sleep -Milliseconds $PauseMs
    }
    $false
}

# Used by the uninstaller. True only when it is safe to remove the guard.
function Restore-Charging($Hw, [bool]$EverHeld, [int]$PauseMs = 500) {
    for ($i = 0; $i -lt 10; $i++) {
        $mode = $Hw.ReadMode()
        if ($mode -eq 'Normal') { return $true }
        if ($mode -in 'Inhibited', 'Discharging') { $null = $Hw.Write($false) }
        Start-Sleep -Milliseconds $PauseMs
    }
    $mode = $Hw.ReadMode()
    # An unplugged laptop reads as discharging too; normal charging has been requested by now.
    $mode -in 'Normal', 'Discharging' -or ($mode -eq 'Unknown' -and -not $EverHeld)
}

# The complete list of things an ordinary user may ask the SYSTEM process to do.
function Invoke-Request([string]$Line, $Guard) {
    if ($Line -ceq 'REST') { $Guard.Rest() }
    elseif ($Line -cne 'STATUS') {
        if ($Line -cnotmatch '\A(LIMIT|START|ENABLED|USEBATTERY|FULLONCE) ([0-9]{1,3})\z') { return 'ERR' }
        $name = $Matches[1]; $value = [int]$Matches[2]
        if ($name -eq 'LIMIT') { if (-not $Guard.SetLimit($value)) { return 'ERR' } }
        elseif ($name -eq 'START') { if (-not $Guard.SetStart($value)) { return 'ERR' } }
        elseif ($value -gt 1) { return 'ERR' }
        elseif ($name -eq 'USEBATTERY') { $Guard.SetUseBattery($value -eq 1) }
        elseif ($name -eq 'ENABLED') { $Guard.SetEnabled($value -eq 1) }
        else { $Guard.SetFullOnce($value -eq 1) }
    }
    $b = $Guard.Battery
    'OK limit={0} start={1} enabled={2} usebattery={3} fullonce={4} state={5} percent={6} ac={7} charging={8} control={9}' -f $Guard.Limit, $Guard.Start, [int]$Guard.Enabled, [int]$Guard.UseBattery, [int]$Guard.FullOnce, $Guard.State, $b.Percent, [int]$b.OnAc, [int]$b.Charging, $Guard.Control
}

function ConvertFrom-Status([string]$Reply) {
    if ($Reply -cnotmatch '\AOK limit=(\d+) start=(\d+) enabled=([01]) usebattery=([01]) fullonce=([01]) state=(\w+) percent=(-?\d+) ac=([01]) charging=([01]) control=([a-z]+|[0-9,]+)\z') { return $null }
    $b = New-Battery
    $b.Percent = [int]$Matches[7]; $b.Present = $b.Percent -ge 0; $b.OnAc = $Matches[8] -eq '1'; $b.Charging = $Matches[9] -eq '1'
    [pscustomobject]@{ Limit = [int]$Matches[1]; Start = [int]$Matches[2]; Enabled = $Matches[3] -eq '1'; UseBattery = $Matches[4] -eq '1'; FullOnce = $Matches[5] -eq '1'; State = $Matches[6]; Control = $Matches[10]; Battery = $b }
}

# Icon name in Icons.ps1, and whether it is a warning.
function Get-StatusLook($Battery, $Status) {
    $warn = $null -eq $Status -or $Status.State -in 'Fault', 'Unsupported' -or -not $Battery.Present
    $icon = $(if ($warn) { 'warning' }
        elseif ($Battery.OnAc -and $Battery.Charging -and $Status.State -ne 'Holding') { 'bolt' }
        elseif ($Battery.Percent -lt 25) { 'battery-low' } elseif ($Battery.Percent -lt 70) { 'battery-half' } else { 'battery-full' })
    [pscustomobject]@{ Icon = $icon; Warn = $warn }
}

function Get-StatusText($Battery, $Status) {
    if ($null -eq $Status) { return 'The limit is not running. Restart the laptop or reinstall PlugNap.' }
    if (-not $Battery.Present) { return 'No battery found.' }
    if ($Status.State -eq 'Unsupported') { return 'This laptop does not let apps stop charging. Unplug the charger at {0}%.' -f $Status.Limit }
    if ($Status.State -eq 'Draining') { return 'Running on the battery. Charging starts at {0}%.' -f $Status.Start }
    if (-not $Battery.OnAc) { return 'On battery.' }
    if ($Status.State -eq 'Fault') { return 'Charging did not stop. Unplug the charger.' }
    if ($Status.State -eq 'Holding' -and $Status.Control -match '\d') { return 'Not charging. The limit is reached.' }
    if ($Status.State -eq 'Holding') { return 'Not charging. Starts again at {0}%.' -f $Status.Start }
    if (-not $Status.Enabled) { return 'Plugged in. The limit is off.' }
    $target = $(if ($Status.FullOnce) { 100 } else { $Status.Limit })
    if ($Battery.Charging) { return 'Charging. Stops at {0}%.' -f $target }
    'Plugged in.'
}

# HP mainboards that may be controlled. 8E5C (Victus 15) was tested with this app. The others use the same command in
# the Linux kernel's hp-wmi driver: 8C15 Spectre x360 14, 8C17 Spectre x360 16, 8E3B OmniBook 7 14.
# Any other HP gets no firmware command, not even a read.
$testedBoards = @('8E5C', '8C15', '8C17', '8E3B')
function Test-Board([string]$Board) { $testedBoards -contains $Board.Trim() }
