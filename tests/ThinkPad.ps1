# A made-up ThinkPad driver. Loaded by Tests.ps1 after Hardware.ps1.
class FakeThinkPad : ThinkPadLaptop {
    [int]$Low = 0; [int]$High = 0; [bool]$Custom; [bool]$Missing; [bool]$NoSupportBit; [bool]$Ignores; [bool]$Broken
    $Log = [System.Collections.ArrayList]@()
    [uint32] Send([uint32]$code, [uint32]$payload) {
        if ($this.Missing) { throw 'no driver' }
        $value = [int]($payload -band 0xFF)
        $flag = $(if ($this.NoSupportBit) { 0 } else { 0x100 })
        $name = @{ 0x22262C = 'start?'; 0x222634 = 'stop?'; 0x22261C = 'mode'; 0x222630 = 'start'; 0x222638 = 'stop' }[[int]$code]
        if ($name -eq 'start?') { return $flag -bor $this.Low }
        if ($name -eq 'stop?') { return $flag -bor $this.High }
        $null = $this.Log.Add(('{0}:{1:X}' -f $name, $payload))
        if ($name -eq 'mode') { $this.Custom = $payload -eq 0x101; return 0 }
        if (($payload -shr 8) -ne 1 -or $value -gt 99) { throw 'refused' }
        if ($this.Ignores) { return 0 }
        if ($name -eq 'start') { $this.Low = $value } else { $this.High = $value }
        # The real firmware needs start below stop at every step; 0 means "no level".
        if ($this.High -gt 0 -and $this.Low -ge $this.High) { $this.Broken = $true }
        return 0
    }
}
