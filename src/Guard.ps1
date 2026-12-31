# Runs as SYSTEM in the background. Checks the battery every 15 seconds and answers the tray app.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Core.ps1"
. "$PSScriptRoot\Hardware.ps1"

$key = 'HKLM:\SOFTWARE\PlugNap'
$logFile = "$PSScriptRoot\guard.log"

class RegistryStore {
    [string]$Key
    RegistryStore([string]$key) { $this.Key = $key }
    [object] Load() {
        $r = Get-ItemProperty $this.Key -ErrorAction SilentlyContinue
        return [pscustomobject]@{
            Limit = $(if ($null -ne $r.Limit) { [int]$r.Limit } else { 95 })
            Start = [int]$r.Start
            Enabled = $null -eq $r.Enabled -or $r.Enabled -ne 0
            UseBattery = $r.UseBattery -eq 1 }
    }
    [void] Save([int]$limit, [int]$start, [bool]$enabled, [bool]$useBattery) {
        if (-not (Test-Path $this.Key)) { $null = New-Item $this.Key -Force }
        Set-ItemProperty $this.Key Limit $limit -Type DWord
        Set-ItemProperty $this.Key Start $start -Type DWord
        Set-ItemProperty $this.Key Enabled ([int]$enabled) -Type DWord
        Set-ItemProperty $this.Key UseBattery ([int]$useBattery) -Type DWord
    }
}

function Write-Log([string]$Text) {
    try {
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 200KB) { Move-Item $logFile "$logFile.old" -Force }
        Add-Content $logFile ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Text)
    } catch { }
}

function New-Pipe {
    $security = New-Object System.IO.Pipes.PipeSecurity
    foreach ($rule in @(('S-1-5-18', 'FullControl', 'Allow'), ('S-1-5-4', 'ReadWrite', 'Allow'), ('S-1-5-2', 'FullControl', 'Deny'))) {
        $sid = New-Object System.Security.Principal.SecurityIdentifier $rule[0]
        $security.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule $sid, $rule[1], $rule[2]))
    }
    New-Object System.IO.Pipes.NamedPipeServerStream 'PlugNap', 'InOut', 1, 'Byte', 'Asynchronous', 256, 256, $security
}

# One short request per connection. A silent or oversized client is dropped after a second.
function Read-Request($Pipe) {
    $buffer = New-Object byte[] 64
    $text = ''
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($text.Length -le 32 -and -not $text.Contains("`n")) {
        $read = $Pipe.ReadAsync($buffer, 0, $buffer.Length)
        if (-not $read.Wait([Math]::Max(1, 1000 - [int]$clock.ElapsedMilliseconds)) -or $read.Result -eq 0) { return '' }
        $text += [Text.Encoding]::ASCII.GetString($buffer, 0, $read.Result)
    }
    $text.Split("`n")[0]
}

$clock = [Diagnostics.Stopwatch]::StartNew()
$guard = New-Guard (Get-Laptop) ([RegistryStore]::new($key)) { $clock.ElapsedMilliseconds }
$marked = $false
$lastState = ''
$nextTick = 0
$ticks = 0
$pipe = $null
Write-Log "started, limit $($guard.Limit)%"

try { while ($true) {
    try {
        if ($clock.ElapsedMilliseconds -ge $nextTick) {
            $nextTick = $clock.ElapsedMilliseconds + 15000
            $guard.Tick()
            if ($guard.Draining) { $nextTick = $clock.ElapsedMilliseconds + 5000 }
            if ($ticks++ % 20 -eq 1) { [GC]::Collect() }   # keeps memory small; about every 5 minutes
        }
        if ($guard.State -ne $lastState) { $lastState = $guard.State
            Write-Log "state $lastState, limit $($guard.Limit)%"
        }
        if (-not $marked -and ($guard.Touched -or $guard.State -in 'Holding', 'Draining')) { Set-ItemProperty $key EverHeld 1 -Type DWord; $marked = $true }   # tells the uninstaller to be strict
        if ($guard.TickSoon) { $nextTick = [Math]::Min($nextTick, $clock.ElapsedMilliseconds + 2000) }

        if ($null -eq $pipe) { $pipe = New-Pipe; $connect = $pipe.BeginWaitForConnection($null, $null) }
        $wait = [int][Math]::Max(0, $nextTick - $clock.ElapsedMilliseconds)
        if ($connect.AsyncWaitHandle.WaitOne($wait)) {
            try {
                $pipe.EndWaitForConnection($connect)
                $line = Read-Request $pipe
                if ($line -ceq 'STATUS') { $guard.Contact() }
                $reply = [Text.Encoding]::ASCII.GetBytes((Invoke-Request $line $guard) + "`n")
                if ($pipe.WriteAsync($reply, 0, $reply.Length).Wait(500)) { $null = $pipe.ReadAsync((New-Object byte[] 1), 0, 1).Wait(500) }
            } finally { $pipe.Dispose(); $pipe = $null }
        }
    } catch {
        Write-Log "error: $($_.Exception.Message)"
        if ($pipe) { $pipe.Dispose(); $pipe = $null }
        Start-Sleep -Milliseconds 500
    }
} } finally { $guard.Release() }
