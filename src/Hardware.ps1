# HP firmware and battery access. Only three payloads exist here: normal charging, pause charging and run from battery.

class HpLaptop {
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
