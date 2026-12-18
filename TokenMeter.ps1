# TokenMeter - floating replica of Claude's "Context" popup.
# Author: huzlex
# Drag anywhere to move. Drag any edge or corner to resize: the layout adapts,
# hiding the less important sections as it gets smaller. Double-click to toggle
# compact / full. Right-click: exit. Size and position are remembered.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
Add-Type -Namespace Native -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern int GetWindowLong(System.IntPtr h, int i);
[DllImport("user32.dll")] public static extern int SetWindowLong(System.IntPtr h, int i, int v);
'@

# ---- Settings -------------------------------------------------------------
$ProjectsDir = Join-Path $env:USERPROFILE '.claude\projects'
$StateFile   = Join-Path $PSScriptRoot 'TokenMeter.state.json'
$Limit       = 400000      # context window
$Buffer      = 33000       # autocompact buffer
# Fixed per-session overhead. The session log only records the total, so these
# come from the app's own Context popup; Messages = live total minus these.
$Fixed = @(
    @{ Name = 'MCP tools';               Tokens = 26500; Color = '#E8632B' }
    @{ Name = 'System tools';            Tokens = 21500; Color = '#12A37F' }
    @{ Name = 'System prompt';           Tokens = 11800; Color = '#D9940F' }
    @{ Name = 'Skills';                  Tokens = 10000; Color = '#9B9A95' }
    @{ Name = 'MCP server instructions'; Tokens = 3800;  Color = '#9B9A95' }
)
$Deferred = @(
    @{ Name = 'MCP tools (deferred)';    Tokens = 114000 }
    @{ Name = 'System tools (deferred)'; Tokens = 17200 }
)
$Counts = @(
    @{ Name = 'MCP tools'; Count = 42 }
    @{ Name = 'Skills'; Count = 125 }
    @{ Name = 'MCP tools (deferred)'; Count = 194 }
)
# Optional overrides: TokenMeter.config.json next to this script.
$ConfigFile = Join-Path $PSScriptRoot 'TokenMeter.config.json'
if (Test-Path $ConfigFile) {
    try {
        $cfg = Get-Content $ConfigFile -Raw | ConvertFrom-Json
        if ($cfg.Limit)    { $Limit = [double]$cfg.Limit }
        if ($cfg.Buffer)   { $Buffer = [double]$cfg.Buffer }
        if ($cfg.Fixed)    { $Fixed = @($cfg.Fixed | ForEach-Object { @{ Name = $_.Name; Tokens = [double]$_.Tokens; Color = $_.Color } }) }
        if ($null -ne $cfg.Deferred) { $Deferred = @($cfg.Deferred | ForEach-Object { @{ Name = $_.Name; Tokens = [double]$_.Tokens } }) }
        if ($null -ne $cfg.Counts)   { $Counts = @($cfg.Counts | ForEach-Object { @{ Name = $_.Name; Count = $_.Count } }) }
    } catch {}
}
$script:compactPct = 0          # 0 = Auto (limit minus buffer)
$script:trackFile = $null       # $null = most recently active chat
$script:includeAgents = $false  # also follow sub-agent transcripts
$MessagesColor = '#2F80ED'
# ---------------------------------------------------------------------------

function Format-K([double]$n, [switch]$Precise) {
    $k = $n / 1000
    if ($Precise -or $k -lt 100) { return ('{0:0.#}K' -f $k) }
    return ('{0:0}K' -f $k)
}
function Brush($hex) { (New-Object Windows.Media.BrushConverter).ConvertFromString($hex) }

function Get-Sessions {
    Get-ChildItem $ProjectsDir -Recurse -Filter *.jsonl -ErrorAction SilentlyContinue |
        Where-Object { $script:includeAgents -or ($_.Name -notlike 'agent-*' -and $_.FullName -notmatch '\\subagents\\') } |
        Sort-Object LastWriteTime -Descending
}
function Get-ContextTokens {
    $file = $null
    if ($script:trackFile -and (Test-Path $script:trackFile)) { $file = Get-Item $script:trackFile }
    if (-not $file) { $file = Get-Sessions | Select-Object -First 1 }
    if (-not $file) { return $null }
    $fs = $null
    try {
        $fs = [IO.File]::Open($file.FullName, 'Open', 'Read', 'ReadWrite')
        $len = [Math]::Min($fs.Length, 6000000)
        [void]$fs.Seek(-$len, 'End')
        $buf = New-Object byte[] $len
        [void]$fs.Read($buf, 0, $len)
    } catch { return $null } finally { if ($fs) { $fs.Dispose() } }
    $lines = [Text.Encoding]::UTF8.GetString($buf) -split "`n"
    for ($i = $lines.Length - 1; $i -ge 0; $i--) {
        $l = $lines[$i]
        if ($l.IndexOf('"usage"') -lt 0 -or $l.IndexOf('"assistant"') -lt 0) { continue }
        try { $o = $l | ConvertFrom-Json } catch { continue }
        if ($o.type -ne 'assistant' -or ($o.isSidechain -and -not $script:includeAgents) -or -not $o.message.usage) { continue }
        $u = $o.message.usage
        return ([double]$u.input_tokens + [double]$u.cache_read_input_tokens + [double]$u.cache_creation_input_tokens)
    }
    return $null
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="CanResize"
        Width="360" Height="560" MinWidth="170" MinHeight="44"
        FontFamily="Segoe UI" FontSize="13"
        TextOptions.TextFormattingMode="Display" UseLayoutRounding="True">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="0" ResizeBorderThickness="8" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Border x:Name="Panel" BorderThickness="1"
          CornerRadius="12" Padding="14,11,14,9" ClipToBounds="True">
    <StackPanel x:Name="Content" VerticalAlignment="Top">
      <Grid x:Name="Title" Margin="0,0,0,12">
        <TextBlock x:Name="TitleText" Text="Context" FontWeight="SemiBold"/>
        <Border x:Name="ThemeBtn" Background="#01000000" Cursor="Hand" HorizontalAlignment="Right" VerticalAlignment="Center"
                Width="22" Height="20" Margin="0,-3,-4,-3" ToolTip="Switch light / dark">
          <TextBlock x:Name="ThemeIcon" FontFamily="Segoe UI Symbol" FontSize="14" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </Grid>
      <Grid Margin="0,0,0,7">
        <TextBlock x:Name="UsedText" FontSize="14"/>
        <TextBlock x:Name="TotalText" HorizontalAlignment="Right" VerticalAlignment="Center"/>
      </Grid>
      <Grid Height="16" Margin="0,-6,0,-2">
        <Border x:Name="Track" Height="4" CornerRadius="2" VerticalAlignment="Center"/>
        <Grid x:Name="Bar"/>
      </Grid>
      <TextBlock x:Name="SelText" Margin="0,3,0,0" FontWeight="SemiBold" Visibility="Collapsed" TextTrimming="CharacterEllipsis"/>
      <Grid x:Name="SecAuto" Margin="0,9,0,0">
        <TextBlock x:Name="AutoLabel" Text="Auto-compact at" TextTrimming="CharacterEllipsis"/>
        <StackPanel x:Name="AutoBox" Orientation="Horizontal" HorizontalAlignment="Right">
          <TextBlock x:Name="AutoText" Margin="8,0,0,0"/>
          <Path x:Name="AutoChev" Data="M0,0 L4.5,4.5 L9,0" StrokeThickness="1.4" Margin="12,6,6,0"/>
        </StackPanel>
      </Grid>
      <TextBlock x:Name="SecDesc" TextWrapping="Wrap" Margin="0,8,0,0"
                 Text="Lower uses less of your limit. Claude summarizes older messages sooner."/>
      <StackPanel x:Name="SecCats" Margin="0,10,0,0"/>
      <StackPanel x:Name="SecSpace" Margin="0,16,0,0"/>
      <StackPanel x:Name="SecDeferred" Margin="0,6,0,0"/>
      <StackPanel x:Name="SecCounts" Margin="0,6,0,0"/>
    </StackPanel>
  </Border>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'TitleText','ThemeBtn','ThemeIcon','Track','AutoLabel','AutoBox','AutoChev','SelText','Panel','Content','Title','UsedText','TotalText','Bar','SecAuto','AutoText','SecDesc','SecCats','SecSpace','SecDeferred','SecCounts') { $ui[$n] = $win.FindName($n) }

$script:narrow = $false   # hide the token column when the panel is narrow

$Themes = @{
    dark  = @{ Bg = '#2B2B29'; Border = '#454542'; Text = '#F2F1EC'; Sub = '#A9A8A2'; Name = '#C9C8C2'; Track = '#4A4A47'; Buf = '#5E5E5B'; Free = '#414140'; Hi = '#3F3F3C' }
    light = @{ Bg = '#FFFFFF'; Border = '#D9D8D2'; Text = '#1F1E1D'; Sub = '#73726C'; Name = '#3D3D3A'; Track = '#E4E3DE'; Buf = '#B4B3AD'; Free = '#DDDCD6'; Hi = '#EEEDE8' }
}
$script:theme = 'dark'
if (Test-Path $StateFile) { try { $st = Get-Content $StateFile -Raw | ConvertFrom-Json; if ($st.Theme -eq 'light') { $script:theme = 'light' }; if ($st.Limit) { $Limit = [double]$st.Limit }; if ($st.CompactPct) { $script:compactPct = [int]$st.CompactPct }; if ($st.IncludeAgents) { $script:includeAgents = $true } } catch {} }
$Th = $Themes[$script:theme]
function Apply-Theme {
    $script:Th = $Themes[$script:theme]
    $ui.Panel.Background = Brush $Th.Bg; $ui.Panel.BorderBrush = Brush $Th.Border; $ui.AutoBox.Background = Brush $Th.Bg
    foreach ($n in 'TitleText','UsedText','AutoLabel','AutoText','ThemeIcon') { $ui[$n].Foreground = Brush $Th.Text }
    foreach ($n in 'TotalText','SecDesc') { $ui[$n].Foreground = Brush $Th.Sub }
    $ui.AutoChev.Stroke = Brush $Th.Sub; $ui.Track.Background = Brush $Th.Track
    # Sun while dark (click for light), moon while light (click for dark).
    $ui.ThemeIcon.Text = [string][char]$(if ($script:theme -eq 'dark') { 0x2600 } else { 0x263E })
}
function Switch-Theme { $script:theme = if ($script:theme -eq 'dark') { 'light' } else { 'dark' }; Apply-Theme; Update-View -Cached; Save-State }

function New-Row($color, $name, $tokens, $pct, [switch]$Chevron, [switch]$Dotted) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,4,0,4'
    foreach ($w in '24', '*', 'Auto', 'Auto') {
        $c = New-Object Windows.Controls.ColumnDefinition
        $c.Width = if ($w -eq '*') { New-Object Windows.GridLength(1, 'Star') } elseif ($w -eq 'Auto') { [Windows.GridLength]::Auto } else { New-Object Windows.GridLength([double]$w) }
        $g.ColumnDefinitions.Add($c)
    }
    if ($Chevron) {
        $p = New-Object Windows.Shapes.Path
        $p.Data = [Windows.Media.Geometry]::Parse('M0,0 L4,4 L0,8'); $p.Stroke = Brush $Th.Sub; $p.StrokeThickness = 1.4
        $p.Margin = '3,5,0,0'; $p.HorizontalAlignment = 'Left'
        [void]$g.Children.Add($p)
    } elseif ($color) {
        $b = New-Object Windows.Controls.Border
        $b.Width = 10; $b.Height = 10; $b.CornerRadius = 2; $b.Background = Brush $color
        $b.HorizontalAlignment = 'Left'; $b.VerticalAlignment = 'Center'
        [void]$g.Children.Add($b)
    }
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $name; $t.Foreground = Brush $Th.Name; $t.TextTrimming = 'CharacterEllipsis'
    if ($Dotted) { $d = New-Object Windows.TextDecoration; $d.Location = 'Underline'; $pen = New-Object Windows.Media.Pen((Brush '#8A8984'), 1); $pen.DashStyle = [Windows.Media.DashStyles]::Dot; $d.Pen = $pen; $t.TextDecorations.Add($d) }
    [Windows.Controls.Grid]::SetColumn($t, 1); [void]$g.Children.Add($t)
    if (-not $script:narrow) {
        $k = New-Object Windows.Controls.TextBlock
        $k.Text = $tokens; $k.Foreground = Brush $Th.Sub; $k.HorizontalAlignment = 'Right'; $k.Margin = '8,0,0,0'
        [Windows.Controls.Grid]::SetColumn($k, 2); [void]$g.Children.Add($k)
    }
    $v = New-Object Windows.Controls.TextBlock
    $v.HorizontalAlignment = 'Right'; $v.MinWidth = 50; $v.TextAlignment = 'Right'; $v.Margin = '6,0,0,0'
    if ($null -eq $pct) { $v.Text = [string][char]0x2014; $v.Foreground = Brush $Th.Sub }
    elseif ($pct -is [string]) { $v.Text = $pct; $v.Foreground = Brush $Th.Sub }
    else { $v.Text = ('{0:0.0}%' -f $pct); $v.Foreground = Brush $Th.Text; $v.FontWeight = 'SemiBold' }
    [Windows.Controls.Grid]::SetColumn($v, 3); [void]$g.Children.Add($v)
    return $g
}

# Hide sections, least important first, until what is left fits the window.
function Fit-Layout {
    $w = $ui.Panel.ActualWidth - 30; $h = $ui.Panel.ActualHeight - 22
    if ($w -le 0 -or $h -le 0) { return }
    $ui.TotalText.Visibility = if ($w -lt 185) { 'Collapsed' } else { 'Visible' }
    $total = Show-All
    # Least important first; category rows go one at a time from the bottom.
    $order = @($ui.SecDesc, $ui.SecCounts, $ui.SecDeferred, $ui.SecAuto, $ui.SecSpace)
    $rows = @($ui.SecCats.Children); [array]::Reverse($rows)
    $order += $rows
    $order += $ui.Title
    $left = $rows.Count
    foreach ($s in $order) {
        if ($total -le $h) { break }
        $total -= (Get-H $s); $s.Visibility = 'Collapsed'
        if ($rows -contains $s) { $left--; if ($left -eq 0) { $total -= 10; $ui.SecCats.Visibility = 'Collapsed' } }
    }
}
function Get-H($e) { if ($e.Visibility -ne 'Visible') { 0 } else { $e.ActualHeight + $e.Margin.Top + $e.Margin.Bottom } }
# Makes every section visible, lays out, and returns the full content height.
function Show-All {
    foreach ($s in @($ui.SecDesc, $ui.SecCounts, $ui.SecDeferred, $ui.SecAuto, $ui.SecSpace, $ui.SecCats, $ui.Title)) { $s.Visibility = 'Visible' }
    foreach ($r in $ui.SecCats.Children) { $r.Visibility = 'Visible' }
    $ui.Content.UpdateLayout()
    $sum = 0; foreach ($c in $ui.Content.Children) { $sum += (Get-H $c) }
    return $sum
}
function Get-FullHeight { return [Math]::Ceiling((Show-All) + 24) }

# Click a colour in the bar to highlight that category; click it again to clear.
$SegClick = {
    $n = $args[0].Tag
    $script:selected = if ($script:selected -eq $n) { $null } else { $n }
    $args[1].Handled = $true
    Update-View -Cached
}
function Update-View([switch]$Cached) {
    if (-not $Cached -or $null -eq $script:ctx) { $script:ctx = Get-ContextTokens }
    $ctx = $script:ctx
    if ($null -eq $ctx) { $ui.UsedText.Text = 'No session'; return }
    $fixedSum = ($Fixed | ForEach-Object { $_.Tokens } | Measure-Object -Sum).Sum
    $messages = [Math]::Max(0, $ctx - $fixedSum)
    $buf = if ($script:compactPct -gt 0) { $Limit * (100 - $script:compactPct) / 100 } else { $Buffer }
    $free = [Math]::Max(0, $Limit - $ctx - $buf)

    $ui.UsedText.Text  = ('{0:0}% used' -f (100 * $ctx / $Limit))
    $ui.TotalText.Text = ('{0} / {1}' -f (Format-K $ctx -Precise), (Format-K $Limit))
    $ui.AutoText.Text  = if ($script:compactPct -gt 0) { '{0}% ({1})' -f $script:compactPct, (Format-K ($Limit - $buf)) } else { 'Auto ({0})' -f (Format-K $Limit) }

    $segments = @(@{ Name = 'Messages'; Tokens = $messages; Color = $MessagesColor }) + $Fixed

    $ui.Bar.Children.Clear(); $ui.Bar.ColumnDefinitions.Clear()
    $col = 0
    foreach ($s in $segments) {
        $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = New-Object Windows.GridLength([Math]::Max(1, $s.Tokens), 'Star'); $ui.Bar.ColumnDefinitions.Add($c)
        $isSel = ($script:selected -eq $s.Name)
        $b = New-Object Windows.Controls.Border; $b.Background = Brush $s.Color; $b.Margin = '0,0,1,0'
        $b.Height = if ($isSel) { 8 } else { 4 }; $b.VerticalAlignment = 'Center'
        if ($script:selected -and -not $isSel) { $b.Opacity = 0.3 }
        if ($col -eq 0 -or $isSel) { $b.CornerRadius = if ($isSel) { '2' } else { '2,0,0,2' } }
        # Full-height transparent hit area so the thin bar is easy to click.
        $hit = New-Object Windows.Controls.Border; $hit.Background = Brush '#01000000'; $hit.Cursor = 'Hand'
        $hit.Tag = $s.Name; $hit.ToolTip = ('{0}: {1} ({2:0.0}%)' -f $s.Name, (Format-K $s.Tokens), (100 * $s.Tokens / $Limit))
        $hit.Child = $b; $hit.add_MouseLeftButtonDown($SegClick)
        [Windows.Controls.Grid]::SetColumn($hit, $col); [void]$ui.Bar.Children.Add($hit); $col++
    }
    $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = New-Object Windows.GridLength([Math]::Max(1, $Limit - $ctx), 'Star'); $ui.Bar.ColumnDefinitions.Add($c)

    $sel = $segments | Where-Object { $_.Name -eq $script:selected } | Select-Object -First 1
    if ($sel) {
        $ui.SelText.Text = ('{0}  {1}  {2:0.0}%' -f $sel.Name, (Format-K $sel.Tokens), (100 * $sel.Tokens / $Limit))
        $ui.SelText.Foreground = Brush $sel.Color; $ui.SelText.Visibility = 'Visible'
    } else { $ui.SelText.Visibility = 'Collapsed' }

    $ui.SecCats.Children.Clear()
    foreach ($s in $segments) {
        $row = New-Row $s.Color $s.Name (Format-K $s.Tokens) (100 * $s.Tokens / $Limit) -Dotted:($s.Name -eq 'Skills')
        if ($script:selected -eq $s.Name) { $row.Background = Brush $Th.Hi } elseif ($script:selected) { $row.Opacity = 0.45 }
        [void]$ui.SecCats.Children.Add($row)
    }
    $ui.SecSpace.Children.Clear()
    [void]$ui.SecSpace.Children.Add((New-Row $Th.Buf 'Autocompact buffer' (Format-K $buf) (100 * $buf / $Limit)))
    [void]$ui.SecSpace.Children.Add((New-Row $Th.Free 'Free space' (Format-K $free) (100 * $free / $Limit)))
    $ui.SecDeferred.Children.Clear()
    foreach ($d in $Deferred) { [void]$ui.SecDeferred.Children.Add((New-Row $Th.Buf $d.Name (Format-K $d.Tokens) $null)) }
    $ui.SecCounts.Children.Clear()
    foreach ($c in $Counts) { [void]$ui.SecCounts.Children.Add((New-Row $null $c.Name '' ([string]$c.Count) -Chevron)) }
    Fit-Layout
}

function Save-State {
    $s = '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}' -f [int]$win.Left, [int]$win.Top, [int]$win.Width, [int]$win.Height, $script:theme, $Limit, $script:compactPct, $script:includeAgents
    if ($s -ne $script:lastState) {
        $script:lastState = $s
        try { @{ Left = $win.Left; Top = $win.Top; Width = $win.Width; Height = $win.Height; Theme = $script:theme; Limit = $Limit; CompactPct = $script:compactPct; IncludeAgents = $script:includeAgents } | ConvertTo-Json | Set-Content $StateFile -Encoding utf8 } catch {}
    }
}

# Move: drag anywhere. Double-click: toggle compact / full.
$CompactHeight = 52
$ui.Panel.add_MouseLeftButtonDown({
    if ($args[1].ClickCount -ge 2) {
        if ($win.Height -gt $CompactHeight + 4) { $script:restoreHeight = $win.Height; $win.Height = $CompactHeight }
        else { $win.Height = if ($script:restoreHeight) { $script:restoreHeight } else { Get-FullHeight } }
        return
    }
    try { $win.DragMove() } catch {}
})
# Settings menu behind the "Auto-compact at" dropdown.
$MenuClick = {
    $kind, $val = ([string]$args[0].Tag) -split ':', 2
    switch ($kind) {
        'pct'    { $script:compactPct = [int]$val }
        'limit'  { $script:Limit = [double]$val }
        'file'   { $script:trackFile = if ($val) { $val } else { $null } }
        'agents' { $script:includeAgents = -not $script:includeAgents; $script:trackFile = $null }
    }
    Update-View; Save-State
}
function Add-MenuItem($menu, $header, $tag, $checked) {
    $i = New-Object Windows.Controls.MenuItem; $i.Header = $header; $i.Tag = $tag; $i.IsChecked = [bool]$checked
    $i.add_Click($MenuClick); [void]$menu.Items.Add($i)
}
function Add-MenuHeader($menu, $text) {
    if ($menu.Items.Count) { [void]$menu.Items.Add((New-Object Windows.Controls.Separator)) }
    $i = New-Object Windows.Controls.MenuItem; $i.Header = $text; $i.IsEnabled = $false; $i.FontWeight = 'SemiBold'; [void]$menu.Items.Add($i)
}
function Show-SettingsMenu {
    $m = New-Object Windows.Controls.ContextMenu
    Add-MenuHeader $m 'Auto-compact at'
    Add-MenuItem $m 'Auto' 'pct:0' ($script:compactPct -eq 0)
    foreach ($p in 90, 80, 70, 60, 50) { Add-MenuItem $m "$p% of the limit" "pct:$p" ($script:compactPct -eq $p) }
    Add-MenuHeader $m 'Context window'
    foreach ($l in @(@(200000, '200K'), @(400000, '400K'), @(1000000, '1M'))) { Add-MenuItem $m $l[1] "limit:$($l[0])" ($Limit -eq $l[0]) }
    Add-MenuHeader $m 'Chat to follow'
    Add-MenuItem $m 'Most recent (auto)' 'file:' (-not $script:trackFile)
    foreach ($f in (Get-Sessions | Select-Object -First 6)) {
        $dir = $f.Directory.Name; if ($dir.Length -gt 22) { $dir = [string][char]0x2026 + $dir.Substring($dir.Length - 22) }
        Add-MenuItem $m ('{0:ddd HH:mm}  {1}  {2}' -f $f.LastWriteTime, $dir, $f.BaseName.Substring(0, [Math]::Min(8, $f.BaseName.Length))) "file:$($f.FullName)" ($script:trackFile -eq $f.FullName)
    }
    Add-MenuItem $m 'Include sub-agents' 'agents:' $script:includeAgents
    $m.PlacementTarget = $ui.AutoBox; $m.Placement = 'Bottom'; $m.IsOpen = $true
}
$ui.AutoBox.Cursor = 'Hand'
$ui.AutoBox.add_MouseLeftButtonDown({ $args[1].Handled = $true; Show-SettingsMenu })
$ui.ThemeBtn.add_MouseLeftButtonDown({ $args[1].Handled = $true; Switch-Theme })
$win.add_SizeChanged({
    $n = ($win.ActualWidth -lt 250)
    if ($n -ne $script:narrow) { $script:narrow = $n; Update-View } else { Fit-Layout }
})

$menu = New-Object Windows.Controls.ContextMenu
$full = New-Object Windows.Controls.MenuItem; $full.Header = 'Fit to content'; $full.add_Click({ $win.Height = Get-FullHeight })
$exit = New-Object Windows.Controls.MenuItem; $exit.Header = 'Exit TokenMeter'; $exit.add_Click({ $win.Close() })
[void]$menu.Items.Add($full); [void]$menu.Items.Add($exit); $ui.Panel.ContextMenu = $menu

$win.add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $win).Handle
    # WS_EX_TOOLWINDOW: stay out of Alt+Tab
    [void][Native.Win]::SetWindowLong($h, -20, ([Native.Win]::GetWindowLong($h, -20) -bor 0x80))
})

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.add_Tick({ Update-View; Save-State })
$win.add_Loaded({
    Apply-Theme
    Update-View
    $saved = $null
    if (Test-Path $StateFile) { try { $saved = Get-Content $StateFile -Raw | ConvertFrom-Json } catch {} }
    $vs = New-Object Windows.Rect([Windows.SystemParameters]::VirtualScreenLeft, [Windows.SystemParameters]::VirtualScreenTop, [Windows.SystemParameters]::VirtualScreenWidth, [Windows.SystemParameters]::VirtualScreenHeight)
    if ($saved -and $vs.Contains((New-Object Windows.Point(($saved.Left + 40), ($saved.Top + 20))))) {
        $win.Width = [Math]::Max($win.MinWidth, $saved.Width); $win.Height = [Math]::Max($win.MinHeight, $saved.Height)
        $win.Left = $saved.Left; $win.Top = $saved.Top
    } else {
        $win.Height = Get-FullHeight
        $wa = [Windows.SystemParameters]::WorkArea
        $win.Left = $wa.Right - $win.Width - 12; $win.Top = $wa.Bottom - $win.Height - 10
    }
    Fit-Layout
    $timer.Start()
})
$win.add_Closing({ Save-State })
[void]$win.ShowDialog()



