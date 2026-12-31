# Shared by the tray icon and the window: both only send short requests to the background guard.

function Send-Request([string]$Line) {
    $pipe = New-Object System.IO.Pipes.NamedPipeClientStream '.', 'BatteryGuard', 'InOut', 'Asynchronous'
    try {
        $pipe.Connect(400)
        $bytes = [Text.Encoding]::ASCII.GetBytes("$Line`n")
        $pipe.Write($bytes, 0, $bytes.Length)
        $buffer = New-Object byte[] 128
        $read = $pipe.ReadAsync($buffer, 0, 128)
        if ($read.Wait(3000)) { ConvertFrom-Status ([Text.Encoding]::ASCII.GetString($buffer, 0, $read.Result).Trim()) }
    } catch { $null } finally { $pipe.Dispose() }
}

function Get-Dark([string]$Name) { (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue).$Name -eq 0 }

