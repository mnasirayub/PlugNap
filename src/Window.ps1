# The window. Starts when the tray icon is clicked and exits when closed, so it uses no memory in between.
param([string]$RenderTo)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Core.ps1"
. "$PSScriptRoot\Hardware.ps1"
. "$PSScriptRoot\Icons.ps1"
. "$PSScriptRoot\Client.ps1"
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# Follows Windows Settings > Accessibility > Visual effects > Animation effects.
$motion = [Windows.SystemParameters]::ClientAreaAnimation
$toggleTime = $(if ($motion) { '0:0:0.16' } else { '0:0:0' })

$light = @{ Bg = '#F6F8FA'; Ink = '#14212B'; Soft = '#566673'; Line = '#CDD6DD'; Cell = '#E4EAEE'; Charge = '#1E8E6A'; Stop = '#B4540A'; Button = '#FFFFFF'; Knob = '#FFFFFF' }
$dark = @{ Bg = '#1B242C'; Ink = '#EDF2F5'; Soft = '#A3B2BE'; Line = '#3B4A56'; Cell = '#2A3640'; Charge = '#3DBB8F'; Stop = '#F29A4A'; Button = '#26323C'; Knob = '#10241C' }

function New-Window($c) {
    $icon = { param($Name, $Color, $Size = 18, $Id = 'Icon' + [Guid]::NewGuid().ToString('N'))
        "<Path x:Name='$Id' Data='$($icons[$Name])' Fill='$Color' Width='$Size' Height='$Size' Stretch='Uniform' VerticalAlignment='Center'/>" }
    $preset = { param($Value, $Name, $Caption) @"
      <Button x:Name="P$Value" Margin="4,0" Padding="4,10,4,9" AutomationProperties.Name="Stop at $Value percent, $Caption">
        <StackPanel>$(& $icon $Name $c.Soft 20 "I$Value")
          <TextBlock Text="$Value%" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,5,0,0"/>
          <TextBlock Text="$Caption" FontSize="12" Foreground="$($c.Soft)" HorizontalAlignment="Center"/></StackPanel>
      </Button>
"@ }
    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PlugNap" Width="372" SizeToContent="Height" WindowStyle="None" ResizeMode="NoResize" ShowInTaskbar="False" Topmost="True"
        AllowsTransparency="True" Background="Transparent" Foreground="$($c.Ink)"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="$($c.Ink)"/><Setter Property="Background" Value="$($c.Button)"/><Setter Property="BorderBrush" Value="$($c.Line)"/>
      <Setter Property="Padding" Value="14,9"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid>
          <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8"/>
          <Border x:Name="ring" BorderBrush="$($c.Stop)" BorderThickness="2" CornerRadius="8" Visibility="Hidden"/>
          <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/></Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Cell)"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="$($c.Ink)"/></Trigger>
          <Trigger Property="Tag" Value="on"><Setter TargetName="ring" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Foreground" Value="$($c.Ink)"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <ContentPresenter VerticalAlignment="Center" Margin="0,0,10,0"/>
          <Grid Width="46" Height="26">
            <Border x:Name="off" CornerRadius="13" Background="$($c.Cell)" BorderBrush="$($c.Soft)" BorderThickness="1.5"/>
            <Border x:Name="on" CornerRadius="13" Background="$($c.Charge)" Opacity="0"/>
            <Ellipse x:Name="knob" Width="16" Height="16" HorizontalAlignment="Left" Margin="5,0,0,0" Fill="$($c.Soft)"><Ellipse.RenderTransform><TranslateTransform x:Name="slide"/></Ellipse.RenderTransform></Ellipse>
            <Border x:Name="focus" CornerRadius="15" Margin="-3" BorderBrush="$($c.Ink)" BorderThickness="1.5" Visibility="Hidden"/>
          </Grid></StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True">
            <Trigger.EnterActions><BeginStoryboard><Storyboard>
              <DoubleAnimation Storyboard.TargetName="slide" Storyboard.TargetProperty="X" To="20" Duration="$toggleTime"/><DoubleAnimation Storyboard.TargetName="on" Storyboard.TargetProperty="Opacity" To="1" Duration="$toggleTime"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
            <Trigger.ExitActions><BeginStoryboard><Storyboard>
              <DoubleAnimation Storyboard.TargetName="slide" Storyboard.TargetProperty="X" To="0" Duration="$toggleTime"/><DoubleAnimation Storyboard.TargetName="on" Storyboard.TargetProperty="Opacity" To="0" Duration="$toggleTime"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
            <Setter TargetName="knob" Property="Fill" Value="$($c.Knob)"/>
          </Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="focus" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Blank" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter></Style>
  </Window.Resources>
  <Border Background="$($c.Bg)" BorderBrush="$($c.Line)" BorderThickness="1" CornerRadius="12">
  <StackPanel Margin="22,18,22,22">
    <DockPanel>
      <CheckBox x:Name="Enabled" Style="{StaticResource Switch}" DockPanel.Dock="Right" VerticalAlignment="Top" Margin="0,8,0,0" Content="Limit"/>
      <TextBlock x:Name="Percent" FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="46" FontWeight="SemiBold" Margin="-2,-8,0,0"/>
    </DockPanel>
    <DockPanel Margin="0,2,0,14">
      <Border DockPanel.Dock="Left" Padding="0,0,8,0" VerticalAlignment="Top">$(& $icon 'bolt' $c.Charge 18 'StatusIcon')</Border>
      <TextBlock x:Name="Status" TextWrapping="Wrap"/>
    </DockPanel>

    <!-- The battery itself is the control: drag either marker along it. -->
    <Grid Height="68">
      <DockPanel Margin="0,6">
        <Border DockPanel.Dock="Right" Width="6" Height="22" Background="$($c.Line)" CornerRadius="0,3,3,0"/>
        <Border BorderBrush="$($c.Line)" BorderThickness="2" CornerRadius="10" Background="$($c.Cell)" Padding="4">
          <Grid x:Name="Cell" ClipToBounds="True">
            <Border x:Name="Fill" Width="0" HorizontalAlignment="Left" Background="$($c.Charge)" CornerRadius="5" ClipToBounds="True">
              <Border x:Name="Sweep" Width="90" HorizontalAlignment="Left" Visibility="Collapsed">
                <Border.RenderTransform><TranslateTransform X="-90"/></Border.RenderTransform>
                <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#00FFFFFF" Offset="0"/><GradientStop Color="#55FFFFFF" Offset="0.7"/><GradientStop Color="#00FFFFFF" Offset="1"/></LinearGradientBrush></Border.Background></Border></Border>
            <Border x:Name="Blocked" HorizontalAlignment="Right">
              <Border.Background><DrawingBrush TileMode="Tile" Viewport="0,0,8,8" ViewportUnits="Absolute" Viewbox="0,0,8,8" ViewboxUnits="Absolute">
                <DrawingBrush.Drawing><GeometryDrawing Geometry="M-2,10 L10,-2 M-2,2 L2,-2 M6,10 L10,6"><GeometryDrawing.Pen><Pen Brush="$($c.Soft)" Thickness="1"/></GeometryDrawing.Pen></GeometryDrawing></DrawingBrush.Drawing>
              </DrawingBrush></Border.Background></Border>
          </Grid>
        </Border>
      </DockPanel>
      <Slider x:Name="Limit" Minimum="0" Maximum="100" SmallChange="1" LargeChange="5" IsMoveToPointEnabled="True" Margin="-2,0,4,0" AutomationProperties.Name="Stop charging at" ToolTip="Drag to choose where charging stops">
        <Slider.Template><ControlTemplate TargetType="Slider">
          <Track x:Name="PART_Track">
            <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" IsHitTestVisible="True"/></Track.DecreaseRepeatButton>
            <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" IsHitTestVisible="True"/></Track.IncreaseRepeatButton>
            <Track.Thumb><Thumb Width="16" Cursor="SizeWE"><Thumb.Template><ControlTemplate TargetType="Thumb">
              <Grid Background="Transparent"><Border x:Name="bar" Width="6" CornerRadius="3" Background="$($c.Stop)" BorderBrush="$($c.Bg)" BorderThickness="1"/></Grid>
              <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bar" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track></ControlTemplate></Slider.Template>
      </Slider>
      <Slider x:Name="Start" Minimum="0" Maximum="100" SmallChange="1" LargeChange="5" Margin="-2,0,4,0" AutomationProperties.Name="Start charging at" ToolTip="Drag to choose where charging starts again">
        <Slider.Template><ControlTemplate TargetType="Slider">
          <Track x:Name="PART_Track">
            <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" IsHitTestVisible="False"/></Track.DecreaseRepeatButton>
            <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" IsHitTestVisible="False"/></Track.IncreaseRepeatButton>
            <Track.Thumb><Thumb Width="16" Cursor="SizeWE"><Thumb.Template><ControlTemplate TargetType="Thumb">
              <Grid Background="Transparent"><Border x:Name="bar" Width="6" CornerRadius="3" Background="$($c.Ink)" BorderBrush="$($c.Bg)" BorderThickness="1"/></Grid>
              <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bar" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track></ControlTemplate></Slider.Template>
      </Slider>
    </Grid>

    <DockPanel Margin="0,10,0,10">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><Border Width="5" Height="16" CornerRadius="2.5" Background="$($c.Stop)" Margin="0,1,8,0"/><TextBlock Text="Stop at "/><TextBlock x:Name="LimitText" FontWeight="SemiBold"/></StackPanel>
      <StackPanel x:Name="StartRow" Orientation="Horizontal"><Border Width="5" Height="16" CornerRadius="2.5" Background="$($c.Ink)" Margin="0,1,8,0"/><TextBlock Text="Start at "/><TextBlock x:Name="StartText" FontWeight="SemiBold"/></StackPanel>
    </DockPanel>
    <UniformGrid x:Name="Presets" Columns="3" Margin="-4,0,-4,16">
$(& $preset 80 'leaf' 'Longest life')$(& $preset 95 'shield' 'Everyday')$(& $preset 100 'battery-full' 'Full')
    </UniformGrid>
    <StackPanel x:Name="BatteryRow">
    <DockPanel>
      <CheckBox x:Name="UseBattery" Style="{StaticResource Switch}" DockPanel.Dock="Right" AutomationProperties.Name="Use the battery down to the start level"/>
      <TextBlock Text="Use the battery down to the start level" VerticalAlignment="Center" TextWrapping="Wrap"/>
    </DockPanel>
    <TextBlock Text="Adds charge cycles. Off is gentler on the battery." Foreground="$($c.Soft)" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,18"/>
    </StackPanel>

    <DockPanel><TextBlock x:Name="Health" DockPanel.Dock="Right"/><Border DockPanel.Dock="Left" Padding="0,0,10,0">$(& $icon 'heart' $c.Soft)</Border><TextBlock Text="Battery health" Foreground="$($c.Soft)"/></DockPanel>
    <DockPanel Margin="0,10,0,18"><TextBlock x:Name="Cycles" DockPanel.Dock="Right"/><Border DockPanel.Dock="Left" Padding="0,0,10,0">$(& $icon 'cycles' $c.Soft)</Border><TextBlock Text="Charge cycles" Foreground="$($c.Soft)"/></DockPanel>
    <Button x:Name="FullOnce"><StackPanel Orientation="Horizontal">$(& $icon 'battery-charge' $c.Charge 20)<TextBlock x:Name="FullOnceText" Margin="9,0,0,0"/></StackPanel></Button>
  </StackPanel></Border>
</Window>
"@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
    $script:ui = @{ Window = $w; Theme = $c; FillTo = -1 }
    foreach ($n in 'Enabled', 'Percent', 'StatusIcon', 'Status', 'Cell', 'Fill', 'Sweep', 'Blocked', 'Limit', 'LimitText', 'Start', 'StartText', 'P80', 'P95', 'P100', 'I80', 'I95', 'I100', 'Presets', 'StartRow', 'BatteryRow', 'UseBattery', 'Health', 'Cycles', 'FullOnce', 'FullOnceText') { $ui[$n] = $w.FindName($n) }
    $script:gliding = $false; $script:glideTo = @{}; $script:placed = $false
    $w
}

function New-Motion([double]$To, [int]$Ms) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation $To, (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($Ms)))
    $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
    $a
}

function Show-Blocked([double]$Limit) {
    $width = $ui.Cell.ActualWidth
    if ($width -gt 0) { $ui.Blocked.Width = $width * (100 - $Limit) / 100 }
}

function Show-Levels([int]$Limit, [int]$Start) {
    $ui.LimitText.Text = "$Limit%"; $ui.StartText.Text = "$Start%"
    foreach ($p in 80, 95, 100) {
        $on = $p -eq $Limit
        $ui["P$p"].Tag = $(if ($on) { 'on' } else { '' })
        $ui["I$p"].Fill = $(if ($on) { $ui.Theme.Stop } else { $ui.Theme.Soft })
    }
}

# Slides both markers to their places. The first placement, and reduced-motion settings, jump straight there.
function Move-Markers([int]$Limit, [int]$Start) {
    if ($script:gliding -or ($ui.Limit.Value -eq $Limit -and $ui.Start.Value -eq $Start)) { Show-Blocked $ui.Limit.Value; return }
    if (-not $motion -or -not $script:placed) { $script:placed = $true; $ui.Limit.Value = $Limit; $ui.Start.Value = $Start; Show-Blocked $Limit; return }
    $script:gliding = $true; $script:glideTo = @{ Limit = $Limit; Start = $Start }
    $value = [Windows.Controls.Primitives.RangeBase]::ValueProperty
    $a = New-Motion $Limit 260
    $a.Add_Completed({
        if ($null -ne $ui) {
            foreach ($n in 'Limit', 'Start') {
                $ui[$n].Value = $script:glideTo[$n]
                $ui[$n].BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $null)
            }
        }
        $script:gliding = $false
    })
    $ui.Limit.BeginAnimation($value, $a)
    $ui.Start.BeginAnimation($value, (New-Motion $Start 260))
}

function Show-Fill($Battery) {
    $to = [Math]::Max(0, $ui.Cell.ActualWidth * [Math]::Max(0, $Battery.Percent) / 100)
    if ($to -ne $ui.FillTo) {
        $ui.FillTo = $to
        if ($motion) { $ui.Fill.BeginAnimation([Windows.FrameworkElement]::WidthProperty, (New-Motion $to 500)) } else { $ui.Fill.Width = $to }
    }
    # A band of light runs through the battery only while it is really charging.
    $sweep = $motion -and $Battery.Charging
    if ($sweep -ne ($ui.Sweep.Visibility -eq 'Visible')) {
        $x = [Windows.Media.TranslateTransform]::XProperty
        if ($sweep) {
            $a = New-Object Windows.Media.Animation.DoubleAnimation -90, 330, (New-Object Windows.Duration ([TimeSpan]::FromSeconds(2.4)))
            $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 30)
            $ui.Sweep.Visibility = 'Visible'; $ui.Sweep.RenderTransform.BeginAnimation($x, $a)
        } else { $ui.Sweep.Visibility = 'Collapsed'; $ui.Sweep.RenderTransform.BeginAnimation($x, $null) }
    }
}

function Update-Window($Battery, $Status, [int]$DesignMwh, [int]$CycleCount) {
    $script:updating = $true
    try {
        $ui.Percent.Text = $(if ($Battery.Percent -ge 0) { "$($Battery.Percent)%" } else { '--' })
        $ui.Status.Text = Get-StatusText $Battery $Status
        $look = Get-StatusLook $Battery $Status
        $ui.StatusIcon.Data = [Windows.Media.Geometry]::Parse($icons[$look.Icon])
        $ui.StatusIcon.Fill = $(if ($look.Warn) { $ui.Theme.Stop } else { $ui.Theme.Charge })
        Show-Fill $Battery
        $ready = $null -ne $Status
        foreach ($n in 'Enabled', 'UseBattery', 'Limit', 'Start', 'P80', 'P95', 'P100', 'FullOnce') { $ui[$n].IsEnabled = $ready }
        foreach ($n in 'Limit', 'Start', 'Blocked') { $ui[$n].Visibility = $(if ($ready) { 'Visible' } else { 'Hidden' }) }
        if ($ready) {
            # Show only what this laptop can do.
            $script:levels = @(if ($Status.Control -match '\d') { $Status.Control.Split(',') | ForEach-Object { [int]$_ } })
            $script:lowest = $(if ($Status.Control -eq 'range') { 50 } else { 20 })
            $ui.BatteryRow.Visibility = $(if ($Status.Control -eq 'switch') { 'Visible' } else { 'Collapsed' })
            $ui.StartRow.Visibility = $(if ($levels) { 'Collapsed' } else { 'Visible' })
            if ($levels) { $ui.Start.Visibility = 'Hidden' }
            $ui.P95.Visibility = $(if ($levels -and 95 -notin $levels) { 'Collapsed' } else { 'Visible' })
            $ui.Presets.Columns = $(if ($ui.P95.Visibility -eq 'Visible') { 3 } else { 2 })
            $ui.Enabled.IsChecked = $Status.Enabled; $ui.UseBattery.IsChecked = $Status.UseBattery
            if (-not $script:pending) { $script:gap = $Status.Limit - $Status.Start; Move-Markers $Status.Limit $Status.Start; Show-Levels $Status.Limit $Status.Start }
        }
        $ui.FullOnceText.Text = $(if ($ready -and $Status.FullOnce) { 'Cancel charging to 100%' } else { 'Charge to 100% once' })
        $ui.FullOnce.Visibility = $(if ($ready -and ($Status.Limit -eq 100 -or -not $Status.Enabled)) { 'Collapsed' } else { 'Visible' })
        if (-not $script:detailed) { $ui.Health.Text = $ui.Cycles.Text = '...'; return }
        $health = Get-HealthPercent $Battery.FullMwh $DesignMwh
        $ui.Health.Text = $(if ($health -ge 0) { '{0}% ({1:0.0} of {2:0.0} Wh)' -f $health, ($Battery.FullMwh / 1000), ($DesignMwh / 1000) } else { 'Not available' })
        $ui.Cycles.Text = $(if ($CycleCount -gt 0) { "$CycleCount" } else { 'Not available' })
    } finally { $script:updating = $false }
}

if ($RenderTo) {
    $script:detailed = $true
    $b = New-Battery; $b.Present = $true; $b.OnAc = $true; $b.FullMwh = 60445
    $shots = @(
        @{ Name = 'light'; Theme = $light; Percent = 83; Charging = $true; Reply = 'OK limit=95 start=90 enabled=1 usebattery=0 fullonce=0 state=Normal percent=50 ac=1 charging=1 control=switch' }
        @{ Name = 'dark'; Theme = $dark; Percent = 80; Charging = $false; Reply = 'OK limit=80 start=60 enabled=1 usebattery=0 fullonce=0 state=Holding percent=50 ac=1 charging=1 control=switch' }
        @{ Name = 'battery'; Theme = $dark; Percent = 74; Charging = $false; Reply = 'OK limit=80 start=60 enabled=1 usebattery=1 fullonce=0 state=Draining percent=50 ac=1 charging=1 control=switch' }
        @{ Name = 'fault'; Theme = $light; Percent = 97; Charging = $true; Reply = 'OK limit=95 start=90 enabled=1 usebattery=0 fullonce=0 state=Fault percent=50 ac=1 charging=1 control=switch' }
        @{ Name = 'levels'; Theme = $light; Percent = 80; Charging = $false; Reply = 'OK limit=80 start=75 enabled=1 usebattery=0 fullonce=0 state=Holding percent=50 ac=1 charging=1 control=60,80,100' }
        @{ Name = 'stopped'; Theme = $dark; Percent = 41; Charging = $true; Reply = '' })
    foreach ($s in $shots) {
        $w = New-Window $s.Theme
        $w.Left = -5000; $w.Top = 0; $w.ShowActivated = $false; $w.Show()
        $b.Percent = $s.Percent; $b.Charging = $s.Charging
        Update-Window $b (ConvertFrom-Status $s.Reply) 70070 123
        $w.UpdateLayout()
        $frame = New-Object Windows.Threading.DispatcherFrame   # let the opening motion finish
        $wait = New-Object Windows.Threading.DispatcherTimer; $wait.Interval = [TimeSpan]::FromMilliseconds(900)
        $wait.Add_Tick({ $frame.Continue = $false }); $wait.Start(); [Windows.Threading.Dispatcher]::PushFrame($frame); $wait.Stop()
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]($w.ActualWidth * 1.5)), ([int]($w.ActualHeight * 1.5)), 144, 144, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($w)
        $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $file = [IO.File]::Create("$RenderTo\$($s.Name).png"); $png.Save($file); $file.Dispose(); $w.Close()
    }
    exit
}

$designMwh = [int](Get-ItemProperty 'HKLM:\SOFTWARE\PlugNap' -ErrorAction SilentlyContinue).DesignMwh
$cycleCount = 0; $script:detailed = $RenderTo -ne ''
$script:pending = ''; $script:gap = 5; $script:updating = $false; $script:closing = $false; $script:ui = $null

function Update-All($Status = (Send-Request 'STATUS')) {
    if ($null -eq $ui) { return }
    $battery = $(if (-not $script:detailed -and $Status) { $Status.Battery } else { try { Read-Battery } catch { New-Battery } })
    Update-Window $battery $Status $designMwh $cycleCount
}

function Send-Change([string]$Line) { $script:pending = ''; $debounce.Stop(); Update-All (Send-Request $Line) }

$debounce = New-Object Windows.Threading.DispatcherTimer
$debounce.Interval = [TimeSpan]::FromMilliseconds(500)
$debounce.Add_Tick({ if (-not [Windows.Input.Mouse]::Captured) { Send-Change $script:pending } })

function Show-Window {
    $w = New-Window $(if (Get-Dark 'AppsUseLightTheme') { $dark } else { $light })
    $switched = { if (-not $script:updating) { Update-All (Send-Request "ENABLED $([int][bool]$ui.Enabled.IsChecked)") } }
    $ui.Enabled.Add_Checked($switched); $ui.Enabled.Add_Unchecked($switched)
    $chosen = { if (-not $script:updating) { Update-All (Send-Request "USEBATTERY $([int][bool]$ui.UseBattery.IsChecked)") } }
    $ui.UseBattery.Add_Checked($chosen); $ui.UseBattery.Add_Unchecked($chosen)
    $ui.FullOnce.Add_Click({ $s = Send-Request 'STATUS'; if ($s) { Update-All (Send-Request "FULLONCE $([int](-not $s.FullOnce))") } })
    $ui.P80.Add_Click({ Send-Change 'LIMIT 80' }); $ui.P95.Add_Click({ Send-Change 'LIMIT 95' }); $ui.P100.Add_Click({ Send-Change 'LIMIT 100' })
    $ui.Limit.Add_ValueChanged({
        Show-Blocked $ui.Limit.Value
        if ($script:updating -or $script:gliding) { return }
        $v = [int][Math]::Max(50, [Math]::Round($ui.Limit.Value))
        if ($levels) { $v = @($levels | Sort-Object { [Math]::Abs($_ - $v) })[0] } elseif ($lowest -eq 50) { $v = [Math]::Max(55, $v) }
        if ($ui.Limit.Value -ne $v) { $ui.Limit.Value = $v; return }
        # The start marker follows, keeping its distance.
        $start = [Math]::Max($lowest, $v - $script:gap)
        $script:updating = $true; try { $ui.Start.Value = $start } finally { $script:updating = $false }
        $script:pending = "LIMIT $v"; Show-Levels $v $start; $debounce.Stop(); $debounce.Start()
    })
    $ui.Start.Add_ValueChanged({
        if ($script:updating -or $script:gliding) { return }
        $limit = [int]$ui.Limit.Value
        $v = [int][Math]::Min($limit - 5, [Math]::Max($lowest, [Math]::Round($ui.Start.Value)))
        if ($ui.Start.Value -ne $v) { $ui.Start.Value = $v; return }
        # A limit still waiting to be saved goes first, or the guard would judge this against the old one.
        if ($script:pending -like 'LIMIT*') { $null = Send-Request $script:pending }
        $script:gap = $limit - $v
        $script:pending = "START $v"; Show-Levels $limit $v; $debounce.Stop(); $debounce.Start()
    })
    $w.Add_KeyDown({ if ($_.Key -eq 'Escape') { $ui.Window.Close() } })
    $w.Add_Deactivated({ if ($null -ne $ui -and -not $script:closing) { $ui.Window.Close() } })
    $w.Add_Closing({ $script:closing = $true })
    $w.Add_Closed({
        if ($script:pending) { $null = Send-Request $script:pending }
        $script:ui = $null
        [Windows.Threading.Dispatcher]::ExitAllFrames()
    })
    $w.Left = -5000; $w.Show()
    Update-All
    $w.UpdateLayout()
    $place = { $area = [Windows.SystemParameters]::WorkArea; $ui.Window.Left = $area.Right - $ui.Window.ActualWidth - 12; $ui.Window.Top = $area.Bottom - $ui.Window.ActualHeight - 12 }
    & $place
    $w.Add_SizeChanged($place)
    $null = $w.Activate()
    # Health and cycles are slower to read, so they follow once the window is on screen.
    $null = $w.Dispatcher.BeginInvoke([Action]{ $script:cycleCount = Read-CycleCount; $script:detailed = $true; Update-All }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}

$poll = New-Object Windows.Threading.DispatcherTimer
$poll.Interval = [TimeSpan]::FromSeconds(3)
$poll.Add_Tick({ try { Update-All } catch { } })
$poll.Start()
Show-Window
if ($null -ne $ui) { [Windows.Threading.Dispatcher]::Run() }
