# Windows notifications under the app's own name and icon.
$noticeApp = 'BatteryGuard'

function Register-Notice {
    $key = "HKCU:\Software\Classes\AppUserModelId\$noticeApp"
    if (-not (Test-Path $key)) { $null = New-Item $key -Force }
    Set-ItemProperty $key DisplayName 'Battery Guard'
    Set-ItemProperty $key IconUri "$PSScriptRoot\app.png"
}

function New-NoticeXml([string]$Title, [string]$Text, [string]$Image) {
    $safe = { param($s) [Security.SecurityElement]::Escape($s) }
    '<toast><visual><binding template="ToastGeneric"><text>{0}</text><text>{1}</text><image placement="appLogoOverride" src="{2}"/></binding></visual></toast>' -f
        (& $safe $Title), (& $safe $Text), (& $safe ([Uri]"$PSScriptRoot\$Image").AbsoluteUri)
}

function Show-Notice([string]$Title, [string]$Text, [string]$Image) {
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml((New-NoticeXml $Title $Text $Image))
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    $toast.Tag = 'status'   # a newer notice replaces the older one
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($noticeApp).Show($toast)
}
