# Firmware and battery access for each supported brand.

# HP: the app itself pauses and resumes charging. Only three payloads exist: normal, pause and run from battery.

class HpLaptop {
    [string]$Kind = 'switch'
    hidden $Port
    hidden [string]$Board

    hidden [object] Call([uint32]$command, [byte[]]$data, [string]$method) {
        if (-not $this.Board) { $this.Board = [string](Get-CimInstance Win32_BaseBoard -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1).Product }
        if (-not (Test-Board $this.Board)) { throw 'This laptop model has not been tested' }
        if ($null -eq $this.Port) {
            $this.Port = Get-CimInstance -Namespace root/wmi -ClassName hpqBIntM -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1
            if ($null -eq $this.Port) { throw 'HP firmware interface not found' }
        }
        $in = New-CimInstance -Namespace root/wmi -ClassName hpqBDataIn -ClientOnly -Property @{
            Sign = [byte[]](0x53, 0x45, 0x43, 0x55); Command = $command; CommandType = [uint32]0x2B; Size = [uint32]4; hpqBData = $data }
        $result = Invoke-CimMethod -InputObject $this.Port -MethodName $method -Arguments @{ InData = [CimInstance]$in } -OperationTimeoutSec 10 -ErrorAction Stop
        return $result.OutData
    }

    [string] ReadMode() {
        try {
            $out = $this.Call(1, [byte[]](0, 0, 0, 0), 'hpqBIOSInt4')
            if ($out.rwReturnCode -ne 0) { return 'Unknown' }
            $mode = [int]$out.Data[0]
            if ($mode -le 1) { return 'Normal' }
            if ($mode -eq 2) { return 'Discharging' }   # unplugged, or told to run from the battery
            if ($mode -le 5) { return 'Inhibited' }
        } catch { $this.Port = $null }
        return 'Unknown'
    }

    [bool] Write([bool]$inhibit) { return $this.Send($(if ($inhibit) { 5 } else { 0 })) }
    [bool] Drain() {
        if (-not $this.Send(2)) { return $false }
        # The switch takes a moment to show up.
        for ($i = 0; $i -lt 10 -and $this.ReadMode() -ne 'Discharging'; $i++) { Start-Sleep -Milliseconds 300 }
        return $true
    }

    hidden [bool] Send([byte]$value) {
        try {
            $payload = [byte[]](0, $value, 0, 0)
            return $this.Call(2, $payload, 'hpqBIOSInt0').rwReturnCode -eq 0
        } catch { $this.Port = $null; return $false }
    }

    [object] ReadBattery() { return Read-Battery }
}

# The brands below keep the limit in their firmware: Ready, ReadLimit (-1 when it cannot be read) and Apply(limit, start).
class LimitLaptop {
    [string]$Kind = 'limit'
    [int[]]$Levels = @()             # empty: any level, with a start level
    [bool] Ready() { return $false }
    [int] ReadLimit() { return -1 }
    [bool] Apply([int]$limit, [int]$start) { return $false }
    [object] ReadBattery() { return Read-Battery }
    hidden [object] First([string]$namespace, [string]$class) {
        $found = Get-CimInstance -Namespace $namespace -ClassName $class -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1
        if ($null -eq $found) { throw "$class not found" }
        return $found
    }
}

# ASUS: the charge limit device of the ASUS firmware interface, as used by Linux (asus-wmi) and G-Helper.
# Many models accept only these three levels, and none can report the current one.
class AsusLaptop : LimitLaptop {
    hidden [uint32]$Device = 0x00120057
    hidden [bool]$Found
    AsusLaptop() { $this.Levels = 60, 80, 100 }
    [bool] Ready() {
        if ($this.Found) { return $true }
        try {
            $r = Invoke-CimMethod -InputObject $this.First('root/wmi', 'AsusAtkWmi_WMNB') -MethodName DSTS -Arguments @{ Device_ID = $this.Device } -OperationTimeoutSec 10 -ErrorAction Stop
            # Bit 16 says that this laptop has the device.
            foreach ($p in $r.PSObject.Properties) { if ($p.Name -notin 'ReturnValue', 'PSComputerName' -and $p.Value -is [uint32] -and ($p.Value -band 0x10000)) { $this.Found = $true } }
        } catch { }
        return $this.Found
    }
    [bool] Apply([int]$limit, [int]$start) {
        if ($limit -notin $this.Levels) { return $false }
        try {
            $r = Invoke-CimMethod -InputObject $this.First('root/wmi', 'AsusAtkWmi_WMNB') -MethodName DEVS -Arguments @{ Device_ID = $this.Device; Control_status = [uint32]$limit } -OperationTimeoutSec 10 -ErrorAction Stop
            return $r.result -eq 1
        } catch { return $false }
    }
}

# Acer: the battery health mode, a fixed 80%. Mask 1 only: mask 2 would start a calibration cycle.
class AcerLaptop : LimitLaptop {
    AcerLaptop() { $this.Levels = 80, 100 }
    hidden [object] Status() {
        return Invoke-CimMethod -InputObject $this.First('root/wmi', 'BatteryControl') -MethodName GetBatteryHealthControlStatus -Arguments @{
            uBatteryNo = [byte]1; uFunctionQuery = [byte]1; uReserved = [byte[]](0, 0) } -OperationTimeoutSec 10 -ErrorAction Stop
    }
    [bool] Ready() { try { return [bool]($this.Status().uFunctionList -band 1) } catch { return $false } }
    [int] ReadLimit() { try { return $(if ($this.Status().uFunctionStatus[0] -gt 0) { 80 } else { 100 }) } catch { return -1 } }
    [bool] Apply([int]$limit, [int]$start) {
        if ($limit -notin $this.Levels) { return $false }
        try {
            $null = Invoke-CimMethod -InputObject $this.First('root/wmi', 'BatteryControl') -MethodName SetBatteryHealthControl -Arguments @{
                uBatteryNo = [byte]1; uFunctionMask = [byte]1; uFunctionStatus = [byte]($limit -lt 100); uReservedIn = [byte[]](0, 0, 0, 0, 0) } -OperationTimeoutSec 10 -ErrorAction Stop
        } catch { return $false }
        return $this.ReadLimit() -eq $limit
    }
}

# Dell business models: the BIOS charge settings. A BIOS password makes them read-only; the app never asks for it.
class DellLaptop : LimitLaptop {
    hidden [string]$Space = 'root/dcim/sysman/biosattributes'
    hidden [object] Setting([string]$class, [string]$name) {
        return Get-CimInstance -Namespace $this.Space -ClassName $class -Filter "AttributeName='$name'" -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1
    }
    [bool] Ready() {
        try {
            $modes = $this.Setting('EnumerationAttribute', 'PrimaryBattChargeCfg').PossibleValue
            return $modes -contains 'Custom' -and $modes -contains 'Adaptive' -and $null -ne $this.Setting('IntegerAttribute', 'CustomChargeStart') -and $null -ne $this.Setting('IntegerAttribute', 'CustomChargeStop')
        } catch { return $false }
    }
    [int] ReadLimit() {
        try {
            if ($this.Setting('EnumerationAttribute', 'PrimaryBattChargeCfg').CurrentValue -ne 'Custom') { return 100 }
            return [int]$this.Setting('IntegerAttribute', 'CustomChargeStop').CurrentValue
        } catch { return -1 }
    }
    # Writes only what differs, to spare the BIOS memory.
    hidden [void] Change([string]$class, [string]$name, [string]$value) {
        if ("$($this.Setting($class, $name).CurrentValue)" -eq $value) { return }
        $r = Invoke-CimMethod -InputObject $this.First($this.Space, 'BIOSAttributeInterface') -MethodName SetAttribute -Arguments @{
            SecType = [uint32]0; SecHndCount = [uint32]0; SecHandle = [byte[]](0); AttributeName = $name; AttributeValue = $value } -OperationTimeoutSec 20 -ErrorAction Stop
        if ($r.Status -ne 0) { throw "$name was refused ($($r.Status))" }
    }
    [bool] Apply([int]$limit, [int]$start) {
        try {
            if ($limit -ge 100) { $this.Change('EnumerationAttribute', 'PrimaryBattChargeCfg', 'Adaptive'); return $this.ReadLimit() -eq 100 }
            if ($limit -lt 55 -or $start -lt 50 -or $start -gt $limit - 5) { return $false }
            # The start level must stay under the stop level at every step.
            $order = 'CustomChargeStart', 'CustomChargeStop'
            if ($limit -gt [int]$this.Setting('IntegerAttribute', 'CustomChargeStop').CurrentValue) { $order = 'CustomChargeStop', 'CustomChargeStart' }
            foreach ($name in $order) { $this.Change('IntegerAttribute', $name, $(if ($name -eq 'CustomChargeStop') { "$limit" } else { "$start" })) }
            $this.Change('EnumerationAttribute', 'PrimaryBattChargeCfg', 'Custom')
        } catch { return $false }
        return $this.ReadLimit() -eq $limit
    }
}

function Get-Laptop {
    $maker = ''
    # Right after Windows starts this can fail for a moment.
    for ($i = 0; $i -lt 5 -and -not $maker; $i++) {
        try { $maker = [string](Get-CimInstance Win32_ComputerSystem -OperationTimeoutSec 10 -ErrorAction Stop).Manufacturer } catch { Start-Sleep -Seconds 2 }
    }
    if ($maker -match '^ASUS') { return [AsusLaptop]::new() }
    if ($maker -match '^Acer') { return [AcerLaptop]::new() }
    if ($maker -match '^Dell') { return [DellLaptop]::new() }
    [HpLaptop]::new()   # checks its mainboard before every first command, so other brands stay untouched
}

function Read-Battery {
    $b = New-Battery
    # Asking Win32_Battery makes Windows refresh the readings below; without it they can be minutes old.
    $null = Get-CimInstance Win32_Battery -OperationTimeoutSec 10 -ErrorAction SilentlyContinue
    $status = Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1
    $full = Get-CimInstance -Namespace root/wmi -ClassName BatteryFullChargedCapacity -OperationTimeoutSec 10 -ErrorAction Stop | Select-Object -First 1
    if ($null -eq $status -or $null -eq $full -or $full.FullChargedCapacity -le 0) { return $b }
    # Windows reports 0xFFFFFFFF for "unknown".
    if ($full.FullChargedCapacity -gt 1000000 -or $status.RemainingCapacity -gt 1000000) { return $b }
    $b.Present = $true
    $b.OnAc = $status.PowerOnline; $b.Charging = $status.Charging
    $b.RateMw = $(if ($status.Charging) { $status.ChargeRate } else { $status.DischargeRate })
    $b.RemainingMwh = $status.RemainingCapacity; $b.FullMwh = $full.FullChargedCapacity
    $b.Percent = [Math]::Min(100, [int][Math]::Floor($b.RemainingMwh * 100.0 / $b.FullMwh))
    $b
}

function Read-CycleCount {
    try { [int](Get-CimInstance -Namespace root/wmi -ClassName BatteryCycleCount -ErrorAction Stop | Select-Object -First 1).CycleCount } catch { 0 }
}
