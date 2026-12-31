# Rebuilds app.png, app.ico, stopped.png and warning.png from the Solar icons. Only needed when the artwork changes.
$ErrorActionPreference = 'Stop'
$src = "$PSScriptRoot\..\src"
. "$src\Icons.ps1"
Add-Type -AssemblyName PresentationCore, WindowsBase

function New-Png([string]$Icon, [string]$Back, [int]$Size, [bool]$Round) {
    $visual = New-Object Windows.Media.DrawingVisual
    $draw = $visual.RenderOpen()
    $brush = { param($c) (New-Object Windows.Media.BrushConverter).ConvertFromString($c) }
    $radius = $(if ($Round) { $Size / 2 } else { $Size * 0.22 })
    $draw.DrawRoundedRectangle((& $brush $Back), $null, (New-Object Windows.Rect 0, 0, $Size, $Size), $radius, $radius)
    if ($Icon -eq 'logo') {
        # A battery fast asleep: closed eyes on the body, and a z where there is room for one.
        $draw.PushTransform((New-Object Windows.Media.ScaleTransform ($Size / 128), ($Size / 128)))
        $white = & $brush '#FFFFFF'
        $draw.DrawRoundedRectangle($white, $null, (New-Object Windows.Rect 18, 46, 80, 54), 15, 15)
        $draw.DrawRoundedRectangle($white, $null, (New-Object Windows.Rect 101, 62, 9, 22), 4, 4)
        $pen = { param($c, $w) $p = New-Object Windows.Media.Pen (& $brush $c), $w; $p.StartLineCap = $p.EndLineCap = $p.LineJoin = 'Round'; $p }
        $draw.DrawGeometry($null, (& $pen $Back 7), [Windows.Media.Geometry]::Parse('M32,70 Q41,81 50,70 M66,70 Q75,81 84,70'))
        if ($Size -ge 32) { $draw.DrawGeometry($null, (& $pen '#FFFFFF' 6), [Windows.Media.Geometry]::Parse('M84,16 L102,16 L84,36 L102,36')) }
        $draw.Pop()
    } else {
    $inner = $Size * 0.62
    $draw.PushTransform((New-Object Windows.Media.TranslateTransform (($Size - $inner) / 2), (($Size - $inner) / 2)))
    $draw.PushTransform((New-Object Windows.Media.ScaleTransform ($inner / 24), ($inner / 24)))
    $draw.DrawGeometry((& $brush '#FFFFFF'), $null, [Windows.Media.Geometry]::Parse($icons[$Icon]))
    }
    $draw.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($visual)
    $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $out = New-Object IO.MemoryStream; $encoder.Save($out)
    , $out.ToArray()
}
$src = (Resolve-Path $src).Path
[IO.File]::WriteAllBytes("$src\app.png", (New-Png 'logo' '#1E8E6A' 128 $false))
[IO.File]::WriteAllBytes("$src\stopped.png", (New-Png 'battery-full' '#1E8E6A' 128 $true))
[IO.File]::WriteAllBytes("$src\warning.png", (New-Png 'warning' '#B4540A' 128 $true))

$sizes = 16, 24, 32, 48, 256
$images = foreach ($s in $sizes) { , (New-Png 'logo' '#1E8E6A' $s $false) }
$file = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $file
foreach ($v in 0, 1, $sizes.Count) { $w.Write([uint16]$v) }
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $side = [byte]($sizes[$i] % 256)
    foreach ($v in $side, $side, 0, 0) { $w.Write([byte]$v) }
    foreach ($v in 1, 32) { $w.Write([uint16]$v) }
    $w.Write([uint32]$images[$i].Length); $w.Write([uint32]$offset); $offset += $images[$i].Length
}
foreach ($i in $images) { $w.Write([byte[]]$i) }
[IO.File]::WriteAllBytes("$src\app.ico", $file.ToArray())
