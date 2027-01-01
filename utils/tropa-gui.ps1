<#
    Tropa visual interface (utils\tropa-gui.ps1)

    WinForms dashboard for Tropa. Windows PowerShell 5.1, no external modules.
    All visible text lives in utils\tropa-gui.strings.json (UTF-8), so this
    script stays ASCII-only.

    Run through tropa-gui.bat (it elevates and starts the GUI). Non-interactive
    helpers live in utils\tropa-gui-actions.bat; service.bat keeps its original
    classic terminal menu.
#>

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    Add-Type -Namespace TropaNative -Name Dwm -MemberDefinition @'
[DllImport("dwmapi.dll")]
public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
'@
} catch { }

$script:Root        = Split-Path -Parent $PSScriptRoot
$script:StringsPath = Join-Path $PSScriptRoot 'tropa-gui.strings.json'
$script:L           = (Get-Content -LiteralPath $script:StringsPath -Raw -Encoding UTF8) | ConvertFrom-Json
$script:Version     = '0.0.0'
try {
    $v = (Get-Content -LiteralPath (Join-Path $script:Root 'VERSION') -Raw -ErrorAction Stop).Trim()
    if ($v) { $script:Version = $v }
} catch { }

$script:Paths = @{
    ServiceBat   = Join-Path $script:Root 'service.bat'
    ActionsBat   = Join-Path $PSScriptRoot 'tropa-gui-actions.bat'
    Readme       = Join-Path $script:Root 'README.md'
    AiScript     = Join-Path $PSScriptRoot 'ai-region-bypass.ps1'
    AutoScript   = Join-Path $PSScriptRoot 'tropa-autoupdate.ps1'
    TestScript   = Join-Path $PSScriptRoot 'test zapret.ps1'
    GameFilter   = Join-Path $PSScriptRoot 'game_filter.enabled'
    CheckUpdates = Join-Path $PSScriptRoot 'check_updates.enabled'
    AiState      = Join-Path $PSScriptRoot 'ai-region.state'
    Targets      = Join-Path $PSScriptRoot 'targets.txt'
    TestResults  = Join-Path $PSScriptRoot 'test results'
    BinDir       = Join-Path $script:Root 'bin'
    ListsDir     = Join-Path $script:Root 'lists'
    HostsFile    = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    DataDir      = Join-Path $env:ProgramData 'Tropa'
    UpdateLog    = Join-Path $env:ProgramData 'Tropa\autoupdate.log'
    UpdateState  = Join-Path $env:ProgramData 'Tropa\autoupdate.json'
    BackupDir    = Join-Path $env:ProgramData 'Tropa\backups'
}

$script:CanonicalStrategy = 'general (FAKE TLS AUTO ALT PLUS v5).bat'
$script:AiKeys = @('nrpt-pereval','nrpt-magicdns','hosts-pereval','hosts-magicdns-se','hosts-magicdns-fi')
$script:ConflictServices = @('GoodbyeDPI','discordfix_zapret','winws1','winws2')
$script:TaskTimer = $null
$script:TaskProc = $null
$script:TaskOutTask = $null
$script:TaskErrTask = $null
$script:TaskContext = $null
$script:TaskBusyName = ''
$script:Ui = @{}
$script:Pages = @{}
$script:NavButtons = @{}
$script:LogBuffer = New-Object System.Text.StringBuilder
$script:DiagResults = @()
$script:GameUiMode = 'disabled'
$script:SelectedAiVariant = ''
$script:SelectedStrategy = ''
$script:SelectedFake = ''
$script:CurrentPage = 'dashboard'

function Test-Admin {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Admin)) {
    if ($env:TROPA_GUI_ALLOW_NONADMIN -eq '1') {
        $script:ReadOnlyPreview = $true
    } else {
        try {
            $args = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
            Start-Process -FilePath 'powershell.exe' -ArgumentList $args -Verb RunAs | Out-Null
            exit 0
        } catch {
            [System.Windows.Forms.MessageBox]::Show(($script:L.common.noAdminText), ($script:L.common.noAdminTitle), 'OK', 'Warning') | Out-Null
            exit 1
        }
    }
}

# ---------------------------------------------------------------------------
# Theme and UI primitives
# ---------------------------------------------------------------------------

$script:C = @{
    Bg          = [Drawing.ColorTranslator]::FromHtml('#0B1017')
    Sidebar     = [Drawing.ColorTranslator]::FromHtml('#0E1620')
    Card        = [Drawing.ColorTranslator]::FromHtml('#141E2A')
    Card2       = [Drawing.ColorTranslator]::FromHtml('#1A2737')
    CardHover   = [Drawing.ColorTranslator]::FromHtml('#1E2E40')
    Border      = [Drawing.ColorTranslator]::FromHtml('#243447')
    Input       = [Drawing.ColorTranslator]::FromHtml('#0D151F')
    NavHover    = [Drawing.ColorTranslator]::FromHtml('#162332')
    NavActive   = [Drawing.ColorTranslator]::FromHtml('#1C3047')
    Text        = [Drawing.ColorTranslator]::FromHtml('#E8EFF7')
    Muted       = [Drawing.ColorTranslator]::FromHtml('#8EA0B5')
    Dim         = [Drawing.ColorTranslator]::FromHtml('#64768A')
    Accent      = [Drawing.ColorTranslator]::FromHtml('#2F81F7')
    AccentHover = [Drawing.ColorTranslator]::FromHtml('#4A93FF')
    AccentDown  = [Drawing.ColorTranslator]::FromHtml('#1F6BE0')
    AccentLight = [Drawing.ColorTranslator]::FromHtml('#7CB7FF')
    Green       = [Drawing.ColorTranslator]::FromHtml('#22C55E')
    GreenText   = [Drawing.ColorTranslator]::FromHtml('#4ADE80')
    GreenBg     = [Drawing.ColorTranslator]::FromHtml('#123326')
    Yellow      = [Drawing.ColorTranslator]::FromHtml('#F59E0B')
    YellowText  = [Drawing.ColorTranslator]::FromHtml('#FBBF24')
    YellowBg    = [Drawing.ColorTranslator]::FromHtml('#3A2A0E')
    Red         = [Drawing.ColorTranslator]::FromHtml('#EF4444')
    RedText     = [Drawing.ColorTranslator]::FromHtml('#F87171')
    RedBg       = [Drawing.ColorTranslator]::FromHtml('#3B1518')
    BlueBg      = [Drawing.ColorTranslator]::FromHtml('#122A4D')
    White       = [Drawing.Color]::White
    Transparent = [Drawing.Color]::Transparent
}

$script:FontCache = @{}
function Get-UIFont {
    param([single]$Size = 9.5, [string]$Style = 'Regular', [string]$Family = 'Segoe UI')
    $key = '{0}|{1}|{2}' -f $Family, $Size, $Style
    if (-not $script:FontCache.ContainsKey($key)) {
        $fs = [Drawing.FontStyle]::Regular
        switch ($Style) {
            'Bold'    { $fs = [Drawing.FontStyle]::Bold }
            'SemiBold'{ $fs = [Drawing.FontStyle]::Bold }
            'Italic'  { $fs = [Drawing.FontStyle]::Italic }
        }
        $script:FontCache[$key] = New-Object System.Drawing.Font($Family, $Size, $fs)
    }
    return $script:FontCache[$key]
}

function ConvertTo-Anchor {
    param([string]$Value = 'Top,Left')
    try { return [System.Windows.Forms.AnchorStyles]$Value } catch { return [System.Windows.Forms.AnchorStyles]::Top }
}

function Set-RoundedRegion {
    param($Control, [int]$Radius = 10)
    try {
        $w = $Control.Width
        $h = $Control.Height
        if ($w -le 1 -or $h -le 1) { return }
        $d = $Radius * 2
        if ($d -gt $w) { $d = $w }
        if ($d -gt $h) { $d = $h }
        if ($d -le 0) { return }
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, $d, $d, 180, 90)
        $path.AddArc(($w - $d), 0, $d, $d, 270, 90)
        $path.AddArc(($w - $d), ($h - $d), $d, $d, 0, 90)
        $path.AddArc(0, ($h - $d), $d, $d, 90, 90)
        $path.CloseFigure()
        $old = $Control.Region
        $Control.Region = New-Object System.Drawing.Region($path)
        if ($old) { $old.Dispose() }
        $path.Dispose()
    } catch { }
}

function Get-SolidBrush {
    param([Drawing.Color]$Color)
    return New-Object System.Drawing.SolidBrush($Color)
}

function New-Card {
    param(
        $Parent,
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 300, [int]$H = 120,
        [string]$ColorKey = 'Card',
        [int]$Radius = 12
    )
    $p = New-Object System.Windows.Forms.Panel
    $p.BackColor = $script:C[$ColorKey]
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.Tag = $Radius
    $p.Add_Resize({
        param($s, $e)
        $r = 12
        if ($s.Tag -is [int]) { $r = [int]$s.Tag }
        Set-RoundedRegion -Control $s -Radius $r
    })
    $p.Add_Paint({
        param($s, $e)
        try {
            $r = 12
            if ($s.Tag -is [int]) { $r = [int]$s.Tag }
            $w = $s.Width - 1
            $h = $s.Height - 1
            if ($w -le 2 -or $h -le 2) { return }
            $d = $r * 2
            if ($d -gt $w) { $d = $w }
            if ($d -gt $h) { $d = $h }
            $path = New-Object System.Drawing.Drawing2D.GraphicsPath
            $path.AddArc(0, 0, $d, $d, 180, 90)
            $path.AddArc(($w - $d), 0, $d, $d, 270, 90)
            $path.AddArc(($w - $d), ($h - $d), $d, $d, 0, 90)
            $path.AddArc(0, ($h - $d), $d, $d, 90, 90)
            $path.CloseFigure()
            $pen = New-Object System.Drawing.Pen($script:C.Border, 1)
            $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $e.Graphics.DrawPath($pen, $path)
            $pen.Dispose()
            $path.Dispose()
        } catch { }
    })
    Set-RoundedRegion -Control $p -Radius $Radius
    if ($Parent) { $Parent.Controls.Add($p) }
    return $p
}

function New-Label {
    param(
        $Parent,
        [string]$Text = '',
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 200, [int]$H = 22,
        [single]$Size = 9.5,
        [string]$Style = 'Regular',
        [Drawing.Color]$Color,
        [string]$Anchor = 'Top,Left',
        [bool]$AutoEllipsis = $false,
        [string]$Family = 'Segoe UI'
    )
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Text
    $lbl.Location = New-Object System.Drawing.Point($X, $Y)
    $lbl.Size = New-Object System.Drawing.Size($W, $H)
    $lbl.Font = Get-UIFont -Size $Size -Style $Style -Family $Family
    if ($null -eq $Color) { $Color = $script:C.Text }
    $lbl.ForeColor = $Color
    if ($Parent) { $lbl.BackColor = $Parent.BackColor } else { $lbl.BackColor = $script:C.Bg }
    $lbl.Anchor = ConvertTo-Anchor $Anchor
    $lbl.AutoEllipsis = $AutoEllipsis
    $lbl.UseMnemonic = $false
    if ($Parent) { $Parent.Controls.Add($lbl) }
    return $lbl
}

function New-Pill {
    param(
        $Parent,
        [string]$Text = '',
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 112, [int]$H = 24,
        [string]$Kind = 'Muted',
        [string]$Anchor = 'Top,Left'
    )
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Text
    $lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lbl.Location = New-Object System.Drawing.Point($X, $Y)
    $lbl.Size = New-Object System.Drawing.Size($W, $H)
    $lbl.Font = Get-UIFont -Size 8.5 -Style 'Bold'
    $lbl.Anchor = ConvertTo-Anchor $Anchor
    $lbl.Tag = 9
    $lbl.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 9 })
    if ($Parent) { $Parent.Controls.Add($lbl) }
    Set-PillState -Label $lbl -Text $Text -Kind $Kind
    return $lbl
}

function Set-PillState {
    param($Label, [string]$Text, [string]$Kind = 'Muted')
    $bg = $script:C.Card2
    $fg = $script:C.Muted
    switch ($Kind) {
        'Ok'      { $bg = $script:C.GreenBg; $fg = $script:C.GreenText }
        'Warn'    { $bg = $script:C.YellowBg; $fg = $script:C.YellowText }
        'Error'   { $bg = $script:C.RedBg; $fg = $script:C.RedText }
        'Accent'  { $bg = $script:C.BlueBg; $fg = $script:C.AccentLight }
        'Muted'   { $bg = $script:C.Card2; $fg = $script:C.Muted }
    }
    $Label.Text = $Text
    $Label.BackColor = $bg
    $Label.ForeColor = $fg
}

function New-Button {
    param(
        $Parent,
        [string]$Text = '',
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 140, [int]$H = 36,
        [string]$Kind = 'Primary',
        [string]$Action = '',
        [string]$Anchor = 'Top,Left'
    )
    $bg = $script:C.Accent
    $fg = $script:C.White
    $hover = $script:C.AccentHover
    $down = $script:C.AccentDown
    switch ($Kind) {
        'Secondary' { $bg = $script:C.Card2; $fg = $script:C.Text; $hover = $script:C.CardHover; $down = $script:C.Border }
        'Ghost'     { $bg = $script:C.Sidebar; $fg = $script:C.Muted; $hover = $script:C.NavHover; $down = $script:C.NavActive }
        'Danger'    { $bg = [Drawing.ColorTranslator]::FromHtml('#C93C3C'); $fg = $script:C.White; $hover = $script:C.Red; $down = [Drawing.ColorTranslator]::FromHtml('#9E2B2B') }
        'Success'   { $bg = [Drawing.ColorTranslator]::FromHtml('#1E9E57'); $fg = $script:C.White; $hover = $script:C.Green; $down = [Drawing.ColorTranslator]::FromHtml('#157A42') }
        'Nav'       { $bg = $script:C.Sidebar; $fg = $script:C.Muted; $hover = $script:C.NavHover; $down = $script:C.NavActive }
    }
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size = New-Object System.Drawing.Size($W, $H)
    $b.Font = Get-UIFont -Size 9.5 -Style 'Bold'
    $b.BackColor = $bg
    $b.ForeColor = $fg
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = $hover
    $b.FlatAppearance.MouseDownBackColor = $down
    $b.UseVisualStyleBackColor = $false
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.TabStop = $false
    $b.Tag = 8
    $b.Anchor = ConvertTo-Anchor $Anchor
    $b.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 8 })
    if ($Kind -eq 'Nav') {
        $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $b.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)
        $b.Font = Get-UIFont -Size 9.5 -Style 'Regular'
    }
    if ($Action) {
        $b.AccessibleName = $Action
        $b.Add_Click({ param($s, $e) if ($s.AccessibleName) { Invoke-Action $s.AccessibleName } })
    }
    if ($Parent) { $Parent.Controls.Add($b) }
    Set-RoundedRegion -Control $b -Radius 8
    return $b
}

function New-TextInput {
    param(
        $Parent,
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 220, [int]$H = 36,
        [string]$Text = '',
        [string]$Anchor = 'Top,Left',
        [string]$FontFamily = 'Segoe UI',
        [single]$FontSize = 10,
        [bool]$Multiline = $false,
        [bool]$ReadOnly = $false
    )
    $wrap = New-Object System.Windows.Forms.Panel
    $wrap.BackColor = $script:C.Border
    $wrap.Location = New-Object System.Drawing.Point($X, $Y)
    $wrap.Size = New-Object System.Drawing.Size($W, $H)
    $wrap.Anchor = ConvertTo-Anchor $Anchor
    $wrap.Tag = 6
    $wrap.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 6 })
    $pad = 1
    $box = New-Object System.Windows.Forms.TextBox
    $box.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $box.BackColor = $script:C.Input
    $box.ForeColor = $script:C.Text
    $box.Font = Get-UIFont -Size $FontSize -Family $FontFamily
    $box.Text = $Text
    $box.Multiline = $Multiline
    $box.ReadOnly = $ReadOnly
    $box.Location = New-Object System.Drawing.Point($pad, $pad)
    $box.Size = New-Object System.Drawing.Size(($W - 2 * $pad), ($H - 2 * $pad))
    if ($Multiline) {
        $box.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
        $box.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        $box.Location = New-Object System.Drawing.Point($pad, $pad)
    } else {
        $box.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    }
    $wrap.Controls.Add($box)
    Set-RoundedRegion -Control $wrap -Radius 6
    if ($Parent) { $Parent.Controls.Add($wrap) }
    return @{ Wrapper = $wrap; Box = $box }
}

function Update-PageRootWidth {
    param($Page)
    $root = $Page.Tag
    if ($root -isnot [System.Windows.Forms.FlowLayoutPanel]) { return }
    $w = [Math]::Max(480, $Page.ClientSize.Width - 56 - 18)
    $changed = $false
    foreach ($child in $root.Controls) {
        if ($child.Width -ne $w) { $child.Width = $w; $changed = $true }
    }
    if ($changed) { $root.PerformLayout() }
}

function New-Page {
    param([string]$Key)
    $page = New-Object System.Windows.Forms.Panel
    $page.BackColor = $script:C.Bg
    $page.Location = New-Object System.Drawing.Point(0, 0)
    $page.Size = $script:Ui.PagesHost.ClientSize
    $page.Anchor = ConvertTo-Anchor 'Top,Bottom,Left,Right'
    $page.AutoScroll = $true
    $page.Visible = $false
    $script:Ui.PagesHost.Controls.Add($page)

    $root = New-Object System.Windows.Forms.FlowLayoutPanel
    $root.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
    $root.WrapContents = $false
    $root.AutoSize = $true
    $root.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowAndShrink
    $root.BackColor = $script:C.Bg
    $root.Location = New-Object System.Drawing.Point(28, 20)
    $root.Size = New-Object System.Drawing.Size(860, 10)
    $page.Controls.Add($root)
    $page.Tag = $root
    $page.Add_Resize({ param($s, $e) Update-PageRootWidth $s })
    $script:Pages[$Key] = @{ Page = $page; Root = $root }
    return @{ Page = $page; Root = $root }
}

function New-PageCard {
    param($Root, [int]$Height = 120)
    $card = New-Card -Parent $Root -W $Root.Width -H $Height -ColorKey 'Card' -Radius 12
    $card.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 16)
    $Root.Controls.Add($card)
    return $card
}

# ---------------------------------------------------------------------------
# Log helpers
# ---------------------------------------------------------------------------

function Add-Log {
    param([string]$Text, [string]$Level = 'INFO')
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $stamp = Get-Date -Format 'HH:mm:ss'
    $lines = $Text -split "`r?`n"
    $color = $script:C.Text
    switch ($Level) {
        'OK'   { $color = $script:C.GreenText }
        'WARN' { $color = $script:C.YellowText }
        'ERR'  { $color = $script:C.RedText }
        'CMD'  { $color = $script:C.AccentLight }
        'OUT'  { $color = $script:C.Text }
        'MUTED'{ $color = $script:C.Muted }
    }
    $rtb = $script:Ui.LogBox
    if ($rtb) {
        if ($rtb.TextLength -gt 120000) { $rtb.Clear(); $script:LogBuffer.Length = 0 }
        foreach ($line in $lines) {
            $full = '[{0}] {1}{2}' -f $stamp, $line, [Environment]::NewLine
            [void]$script:LogBuffer.Append($full)
            $rtb.SelectionStart = $rtb.TextLength
            $rtb.SelectionLength = 0
            $rtb.SelectionColor = $color
            $rtb.AppendText($full)
        }
        $rtb.SelectionStart = $rtb.TextLength
        $rtb.ScrollToCaret()
    } else {
        foreach ($line in $lines) {
            [void]$script:LogBuffer.Append(('[{0}] {1}{2}' -f $stamp, $line, [Environment]::NewLine))
        }
    }
}

# ---------------------------------------------------------------------------
# Background process runner
# ---------------------------------------------------------------------------

function Start-BgTask {
    param(
        [string]$Name,
        [string]$FileName,
        [string]$Arguments,
        [hashtable]$Context = @{},
        [string]$WorkDir = $script:Root
    )
    if ($script:TaskProc -and -not $script:TaskProc.HasExited) {
        Add-Log ($script:L.common.wait -f $script:TaskBusyName) 'WARN'
        return $false
    }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FileName
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.WorkingDirectory = $WorkDir
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        $script:TaskProc = $proc
        $script:TaskOutTask = $proc.StandardOutput.ReadToEndAsync()
        $script:TaskErrTask = $proc.StandardError.ReadToEndAsync()
        $script:TaskContext = $Context
        $script:TaskBusyName = $Name
        $script:Ui.StatusTask.Text = ($script:L.app.busy -f $Name)
        $script:Ui.StatusTask.ForeColor = $script:C.AccentLight
        $script:TaskTimer.Start()
        Add-Log ($script:L.log.taskStarted -f $Name) 'CMD'
        return $true
    } catch {
        Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
        return $false
    }
}

function Update-TaskTick {
    if ($null -eq $script:TaskProc) { $script:TaskTimer.Stop(); return }
    $proc = $script:TaskProc
    if (-not $proc.HasExited) { return }
    $script:TaskTimer.Stop()
    $code = $proc.ExitCode
    $out = ''
    $err = ''
    try { $out = [string]$script:TaskOutTask.Result } catch { }
    try { $err = [string]$script:TaskErrTask.Result } catch { }
    try { $proc.Dispose() } catch { }
    $name = $script:TaskBusyName
    $ctx = $script:TaskContext
    $script:TaskProc = $null
    $script:TaskOutTask = $null
    $script:TaskErrTask = $null
    $script:TaskContext = $null
    $script:TaskBusyName = ''
    if ($out -and $out.Trim().Length -gt 0) { Add-Log $out.TrimEnd() 'OUT' }
    if ($err -and $err.Trim().Length -gt 0) { Add-Log $err.TrimEnd() 'ERR' }
    if ($code -eq 0) {
        Add-Log ($script:L.log.taskDone -f $name, $code) 'OK'
    } else {
        Add-Log ($script:L.log.taskFailed -f $name, $code) 'WARN'
    }
    $script:Ui.StatusTask.Text = $script:L.app.ready
    $script:Ui.StatusTask.ForeColor = $script:C.Muted
    try { Complete-TaskAction -Code $code -Output $out -ErrorText $err -Context $ctx } catch {
        Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
    }
}

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

function Test-MutateAllowed {
    if ($script:ReadOnlyPreview) {
        [System.Windows.Forms.MessageBox]::Show($script:Ui.Form, $script:L.common.noAdminText, $script:L.common.noAdminTitle,
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return $false
    }
    return $true
}

function Show-InfoBox {
    param([string]$Text, [string]$Title = '', [string]$Icon = 'Information')
    if (-not $Title) { $Title = $script:L.common.infoTitle }
    $ic = [System.Windows.Forms.MessageBoxIcon]::Information
    switch ($Icon) {
        'Warning' { $ic = [System.Windows.Forms.MessageBoxIcon]::Warning }
        'Error'   { $ic = [System.Windows.Forms.MessageBoxIcon]::Error }
    }
    [System.Windows.Forms.MessageBox]::Show($script:Ui.Form, $Text, $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK, $ic) | Out-Null
}

function Confirm-Dialog {
    param([string]$Text, [string]$Title, [string]$Icon = 'Question')
    $ic = [System.Windows.Forms.MessageBoxIcon]::Question
    if ($Icon -eq 'Warning') { $ic = [System.Windows.Forms.MessageBoxIcon]::Warning }
    $res = [System.Windows.Forms.MessageBox]::Show($script:Ui.Form, $Text, $Title,
        [System.Windows.Forms.MessageBoxButtons]::YesNo, $ic)
    return ($res -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Set-ControlTextSafe {
    param($Control, [string]$Text)
    if ($Control) { $Control.Text = $Text }
}

function Get-AiVariantLabel {
    param([string]$Key)
    if (-not $Key -or $Key -eq 'disabled') { return $script:L.common.disabledF }
    $prop = $script:L.ai.variants.PSObject.Properties[$Key]
    if ($prop) { return [string]$prop.Value.label }
    return $Key
}

function Get-AiVariantDetails {
    param([string]$Key)
    $prop = $script:L.ai.variants.PSObject.Properties[$Key]
    if ($prop) { return [string]$prop.Value.details }
    return ''
}

# ---------------------------------------------------------------------------
# State readers
# ---------------------------------------------------------------------------

function Test-GameFilterRange {
    param([string]$Value)
    if ($null -eq $Value) { return $null }
    $v = ($Value -replace '\s+', '')
    if (-not $v) { return $null }
    foreach ($item in ($v -split ',')) {
        if ($item -notmatch '^[1-9][0-9]*(?:-[1-9][0-9]*)?$') { return $null }
        $parts = $item -split '-'
        $start = 0
        $end = 0
        if (-not [int]::TryParse($parts[0], [ref]$start)) { return $null }
        if ($parts.Count -eq 1) {
            $end = $start
        } else {
            if (-not [int]::TryParse($parts[1], [ref]$end)) { return $null }
        }
        if ($start -lt 1 -or $end -gt 65535 -or $start -gt $end) { return $null }
    }
    return $v
}

function Get-GameFilterState {
    $state = @{ Mode = 'disabled'; Tcp = '1024-65535'; Udp = '1024-65535' }
    if (-not (Test-Path -LiteralPath $script:Paths.GameFilter)) { return $state }
    $tcp = ''
    $udp = ''
    try {
        foreach ($line in (Get-Content -LiteralPath $script:Paths.GameFilter -ErrorAction Stop)) {
            if (-not $line) { continue }
            $idx = $line.IndexOf('=')
            if ($idx -lt 0) { continue }
            $key = $line.Substring(0, $idx).Trim().ToLowerInvariant()
            $val = $line.Substring($idx + 1).Trim()
            switch ($key) {
                'mode' { $state.Mode = $val.ToLowerInvariant() }
                'all'  { $state.Mode = 'all' }
                'tcp'  { if ($val -eq '') { $state.Mode = 'tcp' } else { $tcp = $val } }
                'udp'  { if ($val -eq '') { $state.Mode = 'udp' } else { $udp = $val } }
            }
        }
    } catch { }
    $vt = Test-GameFilterRange $tcp
    if ($null -ne $vt) { $state.Tcp = $vt }
    $vu = Test-GameFilterRange $udp
    if ($null -ne $vu) { $state.Udp = $vu }
    if (@('all', 'tcp', 'udp') -notcontains $state.Mode) { $state.Mode = 'disabled' }
    return $state
}

function Save-GameFilterFile {
    param([string]$Mode, [string]$Tcp, [string]$Udp)
    $text = "mode=$Mode`r`ntcp=$Tcp`r`nudp=$Udp`r`n"
    [System.IO.File]::WriteAllText($script:Paths.GameFilter, $text, (New-Object System.Text.ASCIIEncoding))
}

function Get-GameFilterModeLabel {
    param([string]$Mode)
    switch ($Mode) {
        'all' { return $script:L.game.modeAll }
        'tcp' { return $script:L.game.modeTcp }
        'udp' { return $script:L.game.modeUdp }
        default { return $script:L.game.modeDisabled }
    }
}

function Get-IpSetState {
    $listPath = Join-Path $script:Paths.ListsDir 'ipset-all.txt'
    $backupPath = $listPath + '.backup'
    $raw = ''
    $exists = Test-Path -LiteralPath $listPath
    if ($exists) {
        try { $raw = [System.IO.File]::ReadAllText($listPath) } catch { }
    }
    $count = 0
    if ($raw.Length -gt 0) {
        $count = ($raw -split "`r?`n").Count
        if ($raw.EndsWith("`n")) { $count-- }
    }
    $mode = 'loaded'
    if ($count -eq 0) {
        $mode = 'any'
    } elseif ($raw.Contains('203.0.113.113/32')) {
        $mode = 'none'
    }
    if (-not $exists) { $mode = 'loaded' }
    $modified = ''
    if ($exists) {
        try { $modified = (Get-Item -LiteralPath $listPath).LastWriteTime.ToString('dd.MM.yyyy HH:mm') } catch { }
    }
    $backupTime = ''
    $hasBackup = Test-Path -LiteralPath $backupPath
    if ($hasBackup) {
        try { $backupTime = (Get-Item -LiteralPath $backupPath).LastWriteTime.ToString('dd.MM.yyyy HH:mm') } catch { }
    }
    return @{ Mode = $mode; LineCount = $count; HasBackup = $hasBackup; BackupTime = $backupTime; Modified = $modified; Exists = $exists }
}

function Test-AutoUpdateTask {
    if (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue) {
        try {
            $t = Get-ScheduledTask -TaskName 'Tropa Auto-Update' -ErrorAction Stop
            return ($null -ne $t)
        } catch { return $false }
    }
    try {
        $p = Start-Process -FilePath 'schtasks.exe' -ArgumentList '/Query /TN "Tropa Auto-Update"' -WindowStyle Hidden -PassThru -Wait
        return ($p.ExitCode -eq 0)
    } catch { return $false }
}

function Get-AutoUpdateState {
    $flag = Test-Path -LiteralPath $script:Paths.CheckUpdates
    $task = Test-AutoUpdateTask
    $local = $script:Version
    $lastResult = ''
    $lastResultRaw = ''
    $lastCheck = ''
    $latest = ''
    if (Test-Path -LiteralPath $script:Paths.UpdateState) {
        try {
            $st = Get-Content -LiteralPath $script:Paths.UpdateState -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            $lastResultRaw = [string]$st.lastResult
            $latest = [string]$st.latestVersion
            $lastCheck = [string]$st.lastCheck
            if ($lastCheck) {
                try { $lastCheck = ([datetime]::Parse($lastCheck)).ToString('dd.MM.yyyy HH:mm') } catch { }
            }
            switch ($lastResultRaw) {
                'updated'    { $lastResult = $script:L.autoupdate.stateUpdated }
                'up-to-date' { $lastResult = $script:L.autoupdate.stateUpToDate }
                'failed'     { $lastResult = $script:L.autoupdate.stateFailed }
                'rolled-back'{ $lastResult = $script:L.autoupdate.stateRolledBack }
                default      { $lastResult = $lastResultRaw }
            }
        } catch { }
    }
    $backupName = ''
    if (Test-Path -LiteralPath $script:Paths.BackupDir) {
        try {
            $latestBackup = Get-ChildItem -LiteralPath $script:Paths.BackupDir -Directory -ErrorAction Stop |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($latestBackup) { $backupName = $latestBackup.Name }
        } catch { }
    }
    return @{
        Flag = $flag; Task = $task; Local = $local; Latest = $latest
        LastResult = $lastResult; LastResultRaw = $lastResultRaw
        LastCheck = $lastCheck; Backup = $backupName
    }
}

function Get-AiState {
    $key = 'disabled'
    if (Test-Path -LiteralPath $script:Paths.AiState) {
        try {
            $line = Get-Content -LiteralPath $script:Paths.AiState -ErrorAction Stop | Select-Object -First 1
            if ($line -and $line.Trim()) { $key = $line.Trim() }
        } catch { }
    }
    $hostsBlock = $false
    if (Test-Path -LiteralPath $script:Paths.HostsFile) {
        try {
            $content = [System.IO.File]::ReadAllText($script:Paths.HostsFile)
            $hostsBlock = ($content.Contains('# >>> zapret-ai-region-begin >>>') -and $content.Contains('# <<< zapret-ai-region-end <<<'))
        } catch { }
    }
    return @{ Key = $key; Label = (Get-AiVariantLabel $key); HostsBlock = $hostsBlock; Rules = -1; Doh = -1 }
}

function Get-AiStateDetailed {
    $state = Get-AiState
    $rules = -1
    if (Get-Command Get-DnsClientNrptRule -ErrorAction SilentlyContinue) {
        try {
            $rules = @(Get-DnsClientNrptRule -ErrorAction Stop | Where-Object { $_.Comment -like 'zapret-ai-region*' }).Count
        } catch { $rules = -1 }
    }
    $doh = -1
    if (Get-Command Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue) {
        try {
            $ips = @('153.80.200.170', '217.144.190.216', '109.120.187.249')
            $tpls = @('https://free.pereval.top/dns-query', 'https://dns.magicdns.ru/dns-query')
            $c = 0
            foreach ($ip in $ips) {
                $entry = Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($entry -and ($tpls -contains [string]$entry.DohTemplate)) { $c++ }
            }
            $doh = $c
        } catch { $doh = -1 }
    }
    $state.Rules = $rules
    $state.Doh = $doh
    return $state
}

function Get-FakesState {
    $notFound = $script:L.fakes.notFound
    $result = @{
        Discord = $notFound; Game = $notFound
        DiscordExists = $false; GameExists = $false
        DiscordFile = Join-Path $script:Paths.BinDir 'ACTIVE_DISCORD_UDP.bin'
        GameFile = Join-Path $script:Paths.BinDir 'ACTIVE_GAME_UDP.bin'
        Files = @()
    }
    if (-not (Test-Path -LiteralPath $script:Paths.BinDir)) { return $result }
    $files = @(Get-ChildItem -LiteralPath $script:Paths.BinDir -File -Filter '*.bin' -ErrorAction SilentlyContinue |
        Where-Object { $_.BaseName -notlike 'ACTIVE_*' } | Sort-Object Name)
    $byHash = @{}
    $list = @()
    foreach ($f in $files) {
        $h = ''
        try { $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash } catch { }
        if ($h) { $byHash[$h] = $f.BaseName }
        $list += @{ Name = $f.BaseName; FullName = $f.FullName; Hash = $h }
    }
    $result.Files = $list
    $result.DiscordExists = Test-Path -LiteralPath $result.DiscordFile
    $result.GameExists = Test-Path -LiteralPath $result.GameFile
    if ($result.DiscordExists) {
        try {
            $h = (Get-FileHash -LiteralPath $result.DiscordFile -Algorithm SHA256).Hash
            if ($byHash.ContainsKey($h)) { $result.Discord = $byHash[$h] }
        } catch { }
    }
    if ($result.GameExists) {
        try {
            $h = (Get-FileHash -LiteralPath $result.GameFile -Algorithm SHA256).Hash
            if ($byHash.ContainsKey($h)) { $result.Game = $byHash[$h] }
        } catch { }
    }
    return $result
}

function Get-StrategyFiles {
    $items = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $script:Root -File -Filter '*.bat' -ErrorAction SilentlyContinue)) {
        if ($f.Name -like 'service*') { continue }
        $key = [regex]::Replace($f.Name, '(\d+)', { param($m) $m.Value.PadLeft(8, '0') })
        $items += [pscustomobject]@{ Name = $f.Name; Sort = $key }
    }
    return @($items | Sort-Object Sort | ForEach-Object { $_.Name })
}

function Get-StrategyDescription {
    param([string]$Name)
    $prop = $script:L.service.strategyDescriptions.PSObject.Properties[$Name]
    if ($prop) { return [string]$prop.Value }
    return $script:L.service.strategyDefaultDesc
}

function Get-ServiceInfo {
    $svc = Get-Service -Name 'zapret' -ErrorAction SilentlyContinue
    $installed = $null -ne $svc
    $status = ''
    if ($installed) { $status = [string]$svc.Status }
    $winDivert = $null
    try { $winDivert = Get-Service -Name 'WinDivert' -ErrorAction SilentlyContinue } catch { }
    $winDivertStatus = ''
    if ($winDivert) { $winDivertStatus = [string]$winDivert.Status }
    $winws = @(Get-Process -Name 'winws' -ErrorAction SilentlyContinue)
    $strategy = ''
    $imagePath = ''
    $startType = -1
    try {
        $props = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret' -ErrorAction Stop
        if ($null -ne $props.'zapret-discord-youtube') { $strategy = [string]$props.'zapret-discord-youtube' }
        if ($null -ne $props.ImagePath) { $imagePath = [string]$props.ImagePath }
        if ($null -ne $props.Start) { $startType = [int]$props.Start }
    } catch { }
    return @{
        Installed = $installed; Status = $status; StartType = $startType
        Strategy = $strategy; ImagePath = $imagePath
        WinDivertInstalled = ($null -ne $winDivert); WinDivertStatus = $winDivertStatus
        WinwsCount = $winws.Count
    }
}

function Get-ServiceStatusLabel {
    param([string]$Status)
    switch ($Status) {
        'Running'      { return $script:L.common.running }
        'Stopped'      { return $script:L.common.stopped }
        ''             { return $script:L.common.notInstalled }
        'StartPending' { return 'StartPending' }
        'StopPending'  { return 'StopPending' }
        default        { return $Status }
    }
}

function Get-ServiceStatusKind {
    param([string]$Status)
    switch ($Status) {
        'Running' { return 'Ok' }
        'Stopped' { return 'Warn' }
        default   { return 'Muted' }
    }
}

function Get-StartTypeLabel {
    param([int]$StartType)
    switch ($StartType) {
        2 { return $script:L.service.startTypeAuto }
        3 { return $script:L.service.startTypeManual }
        4 { return $script:L.service.startTypeDisabled }
        default { return $script:L.service.startTypeUnknown }
    }
}

# ---------------------------------------------------------------------------
# Composite controls
# ---------------------------------------------------------------------------

function Set-ButtonStyle {
    param($Button, [string]$Kind = 'Secondary', [bool]$Enabled = $true)
    $bg = $script:C.Accent
    $fg = $script:C.White
    $hover = $script:C.AccentHover
    $down = $script:C.AccentDown
    switch ($Kind) {
        'Secondary' { $bg = $script:C.Card2; $fg = $script:C.Text; $hover = $script:C.CardHover; $down = $script:C.Border }
        'Ghost'     { $bg = $script:C.Sidebar; $fg = $script:C.Muted; $hover = $script:C.NavHover; $down = $script:C.NavActive }
        'Danger'    { $bg = [Drawing.ColorTranslator]::FromHtml('#C93C3C'); $fg = $script:C.White; $hover = $script:C.Red; $down = [Drawing.ColorTranslator]::FromHtml('#9E2B2B') }
        'Success'   { $bg = [Drawing.ColorTranslator]::FromHtml('#1E9E57'); $fg = $script:C.White; $hover = $script:C.Green; $down = [Drawing.ColorTranslator]::FromHtml('#157A42') }
    }
    $Button.BackColor = $bg
    $Button.ForeColor = $fg
    $Button.FlatAppearance.MouseOverBackColor = $hover
    $Button.FlatAppearance.MouseDownBackColor = $down
    $Button.Enabled = $Enabled
}

function New-SelectRow {
    param(
        $Parent,
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 400, [int]$H = 64,
        [string]$Title = '',
        [string]$Details = '',
        [string]$Value = '',
        [bool]$Selected = $false,
        [string]$Badge = '',
        [string]$BadgeKind = 'Ok',
        [scriptblock]$OnClick = $null,
        [bool]$ShowRadio = $true,
        [single]$TitleSize = 10,
        [string]$TitleFamily = 'Segoe UI',
        [bool]$DetailsWrap = $false
    )
    $p = New-Object System.Windows.Forms.Panel
    $p.BackColor = $script:C.Card2
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.Cursor = [System.Windows.Forms.Cursors]::Hand
    $p.Tag = @{
        Selected = $Selected; Hover = $false; Title = $Title; Details = $Details
        Value = $Value; Badge = $Badge; BadgeKind = $BadgeKind; ShowRadio = $ShowRadio
        TitleSize = $TitleSize; TitleFamily = $TitleFamily; OnClick = $OnClick
        DetailsWrap = $DetailsWrap
    }
    $p.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 8 })
    $p.Add_Paint({
        param($s, $e)
        $t = $s.Tag
        if ($t -isnot [hashtable]) { return }
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $w = $s.Width
        $h = $s.Height
        $bg = $script:C.Card2
        $border = $script:C.Border
        $bw = 1
        if ($t.Selected) {
            $bg = [Drawing.ColorTranslator]::FromHtml('#17293E')
            $border = $script:C.Accent
            $bw = 2
        } elseif ($t.Hover) {
            $bg = $script:C.CardHover
        }
        $d = 16
        if ($d -gt $w) { $d = $w }
        if ($d -gt $h) { $d = $h }
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, $d, $d, 180, 90)
        $path.AddArc(($w - $d), 0, $d, $d, 270, 90)
        $path.AddArc(($w - $d), ($h - $d), $d, $d, 0, 90)
        $path.AddArc(0, ($h - $d), $d, $d, 90, 90)
        $path.CloseFigure()
        $brBg = New-Object System.Drawing.SolidBrush($bg)
        $g.FillPath($brBg, $path)
        $brBg.Dispose()
        $pen = New-Object System.Drawing.Pen($border, $bw)
        $g.DrawPath($pen, $path)
        $pen.Dispose()
        $path.Dispose()

        $rightPad = 20
        if ($t.ShowRadio) { $rightPad += 30 }
        if ($t.Badge) { $rightPad += 108 }
        $textW = [Math]::Max(40, $w - 16 - $rightPad)
        $titleFont = Get-UIFont -Size $t.TitleSize -Style 'Bold' -Family $t.TitleFamily
        $titleBrush = New-Object System.Drawing.SolidBrush($script:C.Text)
        $sf = New-Object System.Drawing.StringFormat
        $sf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
        $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $titleRect = New-Object System.Drawing.RectangleF(16, 9, $textW, 22)
        $g.DrawString($t.Title, $titleFont, $titleBrush, $titleRect, $sf)
        $sf.Dispose()
        $titleBrush.Dispose()

        if ($t.Details) {
            $detailFont = Get-UIFont -Size 8.5 -Style 'Regular'
            $detailBrush = New-Object System.Drawing.SolidBrush($script:C.Muted)
            $sf2 = New-Object System.Drawing.StringFormat
            $sf2.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
            if (-not $t.DetailsWrap) { $sf2.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap }
            $detailRect = New-Object System.Drawing.RectangleF(16, 31, $textW, [Math]::Max(16, $h - 37))
            $g.DrawString($t.Details, $detailFont, $detailBrush, $detailRect, $sf2)
            $sf2.Dispose()
            $detailBrush.Dispose()
        }

        if ($t.Badge) {
            $bw2 = 96
            $bh = 20
            $bx = $w - 20 - $bw2
            if ($t.ShowRadio) { $bx = $w - 52 - $bw2 }
            $by = 12
            if ($h -le 56) { $by = [int](($h - $bh) / 2) }
            $bcol = $script:C.BlueBg
            $bfg = $script:C.AccentLight
            if ($t.BadgeKind -eq 'Ok') { $bcol = $script:C.GreenBg; $bfg = $script:C.GreenText }
            elseif ($t.BadgeKind -eq 'Warn') { $bcol = $script:C.YellowBg; $bfg = $script:C.YellowText }
            $bpath = New-Object System.Drawing.Drawing2D.GraphicsPath
            $bpath.AddArc($bx, $by, 12, 12, 180, 90)
            $bpath.AddArc($bx + $bw2 - 12, $by, 12, 12, 270, 90)
            $bpath.AddArc($bx + $bw2 - 12, $by + $bh - 12, 12, 12, 0, 90)
            $bpath.AddArc($bx, $by + $bh - 12, 12, 12, 90, 90)
            $bpath.CloseFigure()
            $bbr = New-Object System.Drawing.SolidBrush($bcol)
            $g.FillPath($bbr, $bpath)
            $bbr.Dispose()
            $bpath.Dispose()
            $bf = Get-UIFont -Size 8 -Style 'Bold'
            $bfgBrush = New-Object System.Drawing.SolidBrush($bfg)
            $bsf = New-Object System.Drawing.StringFormat
            $bsf.Alignment = [System.Drawing.StringAlignment]::Center
            $bsf.LineAlignment = [System.Drawing.StringAlignment]::Center
            $brect = New-Object System.Drawing.RectangleF($bx, $by, $bw2, $bh)
            $g.DrawString($t.Badge, $bf, $bfgBrush, $brect, $bsf)
            $bsf.Dispose()
            $bfgBrush.Dispose()
        }

        if ($t.ShowRadio) {
            $cx = $w - 30
            $cy = [int]($h / 2)
            if ($t.Selected) {
                $acbr = New-Object System.Drawing.SolidBrush($script:C.Accent)
                $g.FillEllipse($acbr, ($cx - 8), ($cy - 8), 16, 16)
                $acbr.Dispose()
                $wbr = New-Object System.Drawing.SolidBrush($script:C.White)
                $g.FillEllipse($wbr, ($cx - 3), ($cy - 3), 6, 6)
                $wbr.Dispose()
            } else {
                $ringPen = New-Object System.Drawing.Pen($script:C.Dim, 2)
                $g.DrawEllipse($ringPen, ($cx - 7), ($cy - 7), 14, 14)
                $ringPen.Dispose()
            }
        }
    })
    $p.Add_Click({
        param($s, $e)
        $t = $s.Tag
        if ($t -is [hashtable] -and $t.OnClick) { & $t.OnClick $t }
    })
    $p.Add_MouseEnter({
        param($s, $e)
        if ($s.Tag -is [hashtable]) { $s.Tag.Hover = $true; $s.Invalidate() }
    })
    $p.Add_MouseLeave({
        param($s, $e)
        if ($s.Tag -is [hashtable]) { $s.Tag.Hover = $false; $s.Invalidate() }
    })
    if ($Parent) { $Parent.Controls.Add($p) }
    Set-RoundedRegion -Control $p -Radius 8
    return $p
}

function Set-RowSelected {
    param($Row, [bool]$Selected)
    if ($Row -and $Row.Tag -is [hashtable]) {
        $Row.Tag.Selected = $Selected
        $Row.Invalidate()
    }
}

function New-PageHeader {
    param($Root, [string]$Title, [string]$Subtitle)
    $panel = New-Object System.Windows.Forms.Panel
    $panel.BackColor = $script:C.Bg
    $panel.Size = New-Object System.Drawing.Size($Root.Width, 78)
    $panel.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 8)
    $t = New-Label -Parent $panel -Text $Title -X 4 -Y 0 -W ($panel.Width - 8) -H 36 -Size 18 -Style 'Bold'
    $t.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $s = New-Label -Parent $panel -Text $Subtitle -X 5 -Y 40 -W ($panel.Width - 10) -H 34 -Size 9.5 -Color $script:C.Muted
    $s.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $Root.Controls.Add($panel)
    return $panel
}

function New-DashRow {
    param($Root, [int]$Height = 132)
    $row = New-Object System.Windows.Forms.Panel
    $row.BackColor = $script:C.Bg
    $row.Size = New-Object System.Drawing.Size($Root.Width, $Height)
    $row.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 16)
    $half = [int](($row.Width - 16) / 2)
    $left = New-Card -Parent $row -X 0 -Y 0 -W $half -H $Height -ColorKey 'Card' -Radius 12
    $right = New-Card -Parent $row -X ($half + 16) -Y 0 -W $half -H $Height -ColorKey 'Card' -Radius 12
    $row.Tag = @{ Left = $left; Right = $right }
    $row.Add_Resize({
        param($s, $e)
        $t = $s.Tag
        if ($t -isnot [hashtable]) { return }
        $h = [int](($s.Width - 16) / 2)
        if ($h -lt 100) { return }
        $t.Left.Size = New-Object System.Drawing.Size($h, $s.Height)
        $t.Right.Location = New-Object System.Drawing.Point(($h + 16), 0)
        $t.Right.Size = New-Object System.Drawing.Size($h, $s.Height)
    })
    $Root.Controls.Add($row)
    return @{ Row = $row; Left = $left; Right = $right }
}

function New-FullRow {
    param($Root, [int]$Height = 208)
    $row = New-Object System.Windows.Forms.Panel
    $row.BackColor = $script:C.Bg
    $row.Size = New-Object System.Drawing.Size($Root.Width, $Height)
    $row.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 16)
    $card = New-Card -Parent $row -X 0 -Y 0 -W $Root.Width -H $Height -ColorKey 'Card' -Radius 12
    $row.Tag = $card
    $row.Add_Resize({
        param($s, $e)
        $c = $s.Tag
        if ($c -is [System.Windows.Forms.Control]) {
            $c.Size = New-Object System.Drawing.Size($s.Width, $s.Height)
        }
    })
    $Root.Controls.Add($row)
    return $card
}

function Add-StatTitle {
    param($Card, [string]$Text, [string]$NavAction = '')
    $lbl = New-Label -Parent $Card -Text $Text -X 20 -Y 14 -W ($Card.Width - 140) -H 24 -Size 10.5 -Style 'Bold' -Anchor 'Top,Left,Right'
    if ($NavAction) {
        $btn = New-Button -Parent $Card -Text $script:L.dashboard.open -X ($Card.Width - 104) -Y 12 -W 84 -H 26 -Kind 'Secondary' -Action $NavAction -Anchor 'Top,Right'
        $btn.Font = Get-UIFont -Size 8.5 -Style 'Bold'
        $btn.Tag = @{ Radius = 8 }
        $btn.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 8 })
    }
    return $lbl
}

function Add-KeyValueLine {
    param($Parent, [int]$X, [int]$Y, [int]$W, [string]$Label, [string]$Value, [bool]$ValueBold = $false)
    $l = New-Label -Parent $Parent -Text $Label -X $X -Y $Y -W $W -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $v = New-Label -Parent $Parent -Text $Value -X $X -Y ($Y + 17) -W $W -H 22 -Size 9.5 -Style $(if ($ValueBold) { 'Bold' } else { 'Regular' }) -Anchor 'Top,Left,Right' -AutoEllipsis $true
    return $v
}

# ---------------------------------------------------------------------------
# Dashboard page
# ---------------------------------------------------------------------------

function Build-DashboardPage {
    $p = New-Page -Key 'dashboard'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.dashboard.title -Subtitle $script:L.dashboard.subtitle)

    # Row 1: service + AI
    $row1 = New-DashRow -Root $root -Height 132
    [void](Add-StatTitle -Card $row1.Left -Text $script:L.dashboard.serviceTitle -NavAction 'nav:service')
    $script:Ui.DashServicePill = New-Pill -Parent $row1.Left -X 20 -Y 46 -W 160 -H 26 -Kind 'Muted'
    $script:Ui.DashServiceStrategy = New-Label -Parent $row1.Left -Text '' -X 20 -Y 86 -W ($row1.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.DashServiceProcess = New-Label -Parent $row1.Left -Text '' -X 20 -Y 106 -W ($row1.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true

    [void](Add-StatTitle -Card $row1.Right -Text $script:L.dashboard.aiTitle -NavAction 'nav:ai')
    $aiSub = New-Label -Parent $row1.Right -Text $script:L.dashboard.aiActiveLabel -X 20 -Y 46 -W ($row1.Right.Width - 40) -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $script:Ui.DashAiActive = New-Label -Parent $row1.Right -Text '' -X 20 -Y 64 -W ($row1.Right.Width - 40) -H 26 -Size 11 -Style 'Bold' -Color $script:C.AccentLight -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.DashAiHosts = New-Label -Parent $row1.Right -Text '' -X 20 -Y 102 -W ($row1.Right.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true

    # Row 2: game + ipset
    $row2 = New-DashRow -Root $root -Height 132
    [void](Add-StatTitle -Card $row2.Left -Text $script:L.dashboard.gameTitle -NavAction 'nav:game')
    $script:Ui.DashGamePill = New-Pill -Parent $row2.Left -X 20 -Y 46 -W 160 -H 26 -Kind 'Muted'
    $script:Ui.DashGameTcp = New-Label -Parent $row2.Left -Text '' -X 20 -Y 86 -W ($row2.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.DashGameUdp = New-Label -Parent $row2.Left -Text '' -X 20 -Y 108 -W ($row2.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true

    [void](Add-StatTitle -Card $row2.Right -Text $script:L.dashboard.ipsetTitle -NavAction 'nav:ipset')
    $script:Ui.DashIpSetPill = New-Pill -Parent $row2.Right -X 20 -Y 46 -W 140 -H 26 -Kind 'Muted'
    $script:Ui.DashIpSetLines = New-Label -Parent $row2.Right -Text '' -X 20 -Y 86 -W ($row2.Right.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.DashIpSetModified = New-Label -Parent $row2.Right -Text '' -X 20 -Y 108 -W ($row2.Right.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true

    # Row 3: autoupdate + info
    $row3 = New-DashRow -Root $root -Height 132
    [void](Add-StatTitle -Card $row3.Left -Text $script:L.dashboard.updTitle -NavAction 'nav:autoupdate')
    $script:Ui.DashUpdateFlag = New-Pill -Parent $row3.Left -X 20 -Y 46 -W 130 -H 26 -Kind 'Muted'
    $script:Ui.DashUpdateTask = New-Pill -Parent $row3.Left -X 160 -Y 46 -W 150 -H 26 -Kind 'Muted'
    $script:Ui.DashUpdateVersion = New-Label -Parent $row3.Left -Text '' -X 20 -Y 86 -W ($row3.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.DashUpdateLast = New-Label -Parent $row3.Left -Text '' -X 20 -Y 108 -W ($row3.Left.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true

    [void](Add-StatTitle -Card $row3.Right -Text $script:L.dashboard.infoTitle)
    $info = New-Label -Parent $row3.Right -Text $script:L.dashboard.infoText -X 20 -Y 48 -W ($row3.Right.Width - 40) -H 72 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right'

    # Quick actions row
    $quick = New-FullRow -Root $root -Height 208
    [void](New-Label -Parent $quick -Text $script:L.dashboard.quickTitle -X 20 -Y 14 -W ($quick.Width - 40) -H 24 -Size 10.5 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $quick -Text $script:L.dashboard.quickSubtitle -X 20 -Y 38 -W ($quick.Width - 40) -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $btns = @()
    $btns += New-Button -Parent $quick -Text $script:L.dashboard.quickInstall -X 20 -Y 66 -W 300 -H 36 -Kind 'Primary' -Action 'nav:service'
    $btns += New-Button -Parent $quick -Text $script:L.dashboard.quickDiag -X 340 -Y 66 -W 300 -H 36 -Kind 'Secondary' -Action 'diag-quick'
    $btns += New-Button -Parent $quick -Text $script:L.dashboard.quickCheckUpdates -X 20 -Y 110 -W 300 -H 36 -Kind 'Secondary' -Action 'update-check'
    $btns += New-Button -Parent $quick -Text $script:L.dashboard.quickTests -X 340 -Y 110 -W 300 -H 36 -Kind 'Secondary' -Action 'tests-run'
    $btns += New-Button -Parent $quick -Text $script:L.dashboard.quickConsole -X 20 -Y 154 -W 300 -H 36 -Kind 'Secondary' -Action 'about-console'
    $script:Ui.QuickButtons = $btns
    $quick.Add_Resize({
        param($s, $e)
        $btns = $script:Ui.QuickButtons
        if (-not $btns -or $btns.Count -lt 5) { return }
        $w = [Math]::Max(160, [int](($s.Width - 40 - 12) / 2))
        $btns[0].Location = New-Object System.Drawing.Point(20, 66)
        $btns[0].Size = New-Object System.Drawing.Size($w, 36)
        $btns[1].Location = New-Object System.Drawing.Point((20 + $w + 12), 66)
        $btns[1].Size = New-Object System.Drawing.Size($w, 36)
        $btns[2].Location = New-Object System.Drawing.Point(20, 110)
        $btns[2].Size = New-Object System.Drawing.Size($w, 36)
        $btns[3].Location = New-Object System.Drawing.Point((20 + $w + 12), 110)
        $btns[3].Size = New-Object System.Drawing.Size($w, 36)
        $btns[4].Location = New-Object System.Drawing.Point(20, 154)
        $btns[4].Size = New-Object System.Drawing.Size($w, 36)
    })
    return $p
}

function Refresh-Dashboard {
    if (-not $script:Ui.DashServicePill) { return }
    $svc = Get-ServiceInfo
    if ($svc.Installed) {
        Set-PillState -Label $script:Ui.DashServicePill -Text (Get-ServiceStatusLabel $svc.Status) -Kind (Get-ServiceStatusKind $svc.Status)
    } else {
        Set-PillState -Label $script:Ui.DashServicePill -Text $script:L.common.notInstalled -Kind 'Muted'
    }
    $strat = $script:L.common.unknown
    if ($svc.Strategy) { $strat = $svc.Strategy } elseif ($svc.Installed) { $strat = $script:L.service.noStrategy }
    $script:Ui.DashServiceStrategy.Text = ('{0}: {1}' -f $script:L.dashboard.strategyLabel, $strat)
    $proc = $script:L.common.notRunningShort
    $procColor = $script:C.Muted
    if ($svc.WinwsCount -gt 0) { $proc = $script:L.common.runningShort; $procColor = $script:C.GreenText }
    $script:Ui.DashServiceProcess.Text = ('{0}: {1}' -f $script:L.dashboard.processLabel, $proc)
    $script:Ui.DashServiceProcess.ForeColor = $procColor

    $ai = Get-AiState
    $script:Ui.DashAiActive.Text = $ai.Label
    $hostsVal = $script:L.common.absent
    if ($ai.HostsBlock) { $hostsVal = $script:L.common.present }
    $script:Ui.DashAiHosts.Text = ('{0}: {1}' -f $script:L.dashboard.hostsBlockLabel, $hostsVal)

    $game = Get-GameFilterState
    $modeLabel = Get-GameFilterModeLabel $game.Mode
    $gameKind = 'Muted'
    if ($game.Mode -ne 'disabled') { $gameKind = 'Ok' }
    Set-PillState -Label $script:Ui.DashGamePill -Text $modeLabel -Kind $gameKind
    $script:Ui.DashGameTcp.Text = ('{0}: {1}' -f $script:L.dashboard.tcpShort, $game.Tcp)
    $script:Ui.DashGameUdp.Text = ('{0}: {1}' -f $script:L.dashboard.udpShort, $game.Udp)

    $ipset = Get-IpSetState
    $ipKind = 'Muted'
    if ($ipset.Mode -eq 'loaded') { $ipKind = 'Ok' } elseif ($ipset.Mode -eq 'none') { $ipKind = 'Warn' }
    Set-PillState -Label $script:Ui.DashIpSetPill -Text $ipset.Mode -Kind $ipKind
    $script:Ui.DashIpSetLines.Text = ('{0}: {1}' -f $script:L.dashboard.linesLabel, $ipset.LineCount)
    $modified = $script:L.ipset.noFile
    if ($ipset.Modified) { $modified = $ipset.Modified }
    $script:Ui.DashIpSetModified.Text = ('{0}: {1}' -f $script:L.ipset.modifiedLabel, $modified)

    $upd = Get-AutoUpdateState
    if ($upd.Flag) {
        Set-PillState -Label $script:Ui.DashUpdateFlag -Text $script:L.common.enabledF -Kind 'Ok'
    } else {
        Set-PillState -Label $script:Ui.DashUpdateFlag -Text $script:L.common.disabledF -Kind 'Muted'
    }
    if ($upd.Task) {
        Set-PillState -Label $script:Ui.DashUpdateTask -Text $script:L.dashboard.taskPresent -Kind 'Ok'
    } else {
        $tKind = 'Muted'
        if ($upd.Flag) { $tKind = 'Warn' }
        Set-PillState -Label $script:Ui.DashUpdateTask -Text $script:L.dashboard.taskAbsent -Kind $tKind
    }
    $ver = ('{0}: {1}' -f $script:L.dashboard.versionLabel, $upd.Local)
    if ($upd.Latest) { $ver += ('  /  {0}' -f $upd.Latest) }
    $script:Ui.DashUpdateVersion.Text = $ver
    $lastText = $script:L.autoupdate.noState
    if ($upd.LastResult) {
        $lastText = $upd.LastResult
        if ($upd.LastCheck) { $lastText += (' - ' + $upd.LastCheck) }
    }
    $script:Ui.DashUpdateLast.Text = ('{0}: {1}' -f $script:L.dashboard.lastLabel, $lastText)
}

# ---------------------------------------------------------------------------
# Service page
# ---------------------------------------------------------------------------

function Select-Strategy {
    param([string]$Name)
    $script:SelectedStrategy = $Name
    foreach ($row in $script:Ui.StrategyRows) {
        $t = $row.Tag
        if ($t -is [hashtable]) {
            $t.Selected = ($t.Value -eq $Name)
            $row.Invalidate()
        }
    }
    if ($script:Ui.BtnInstall) {
        $script:Ui.BtnInstall.Enabled = (-not [string]::IsNullOrEmpty($Name))
    }
}

function Build-ServicePage {
    $p = New-Page -Key 'service'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.service.title -Subtitle $script:L.service.subtitle)

    $card = New-PageCard -Root $root -Height 254
    $script:Ui.ServiceCard = $card
    [void](New-Label -Parent $card -Text $script:L.service.statusTitle -X 20 -Y 16 -W 300 -H 24 -Size 11 -Style 'Bold')
    $btnRefresh = New-Button -Parent $card -Text $script:L.service.refreshButton -X ($card.Width - 152) -Y 12 -W 132 -H 28 -Kind 'Secondary' -Action 'service-refresh' -Anchor 'Top,Right'
    $btnRefresh.Font = Get-UIFont -Size 8.5 -Style 'Bold'
    $script:Ui.ServicePill = New-Pill -Parent $card -X 20 -Y 48 -W 176 -H 26 -Kind 'Muted'
    $script:Ui.WinDivertPill = New-Pill -Parent $card -X 208 -Y 48 -W 176 -H 26 -Kind 'Muted'
    $script:Ui.ProcessPill = New-Pill -Parent $card -X 396 -Y 48 -W 188 -H 26 -Kind 'Muted'
    [void](New-Label -Parent $card -Text $script:L.service.strategyLabel -X 20 -Y 86 -W ($card.Width - 40) -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $script:Ui.ServiceStrategy = New-Label -Parent $card -Text '' -X 20 -Y 103 -W ($card.Width - 40) -H 24 -Size 10 -Style 'Bold' -Anchor 'Top,Left,Right' -AutoEllipsis $true
    [void](New-Label -Parent $card -Text $script:L.service.imagePathLabel -X 20 -Y 131 -W ($card.Width - 40) -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $script:Ui.ServiceImagePath = New-Label -Parent $card -Text '' -X 20 -Y 148 -W ($card.Width - 40) -H 22 -Size 8.25 -Color $script:C.Text -Anchor 'Top,Left,Right' -AutoEllipsis $true -Family 'Consolas'
    $script:Ui.ServiceStartType = New-Label -Parent $card -Text '' -X 20 -Y 176 -W ($card.Width - 40) -H 20 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $script:Ui.BtnStart = New-Button -Parent $card -Text $script:L.service.startButton -X 20 -Y 202 -W 130 -H 36 -Kind 'Success' -Action 'service-start'
    $script:Ui.BtnStop = New-Button -Parent $card -Text $script:L.service.stopButton -X 160 -Y 202 -W 130 -H 36 -Kind 'Secondary' -Action 'service-stop'
    $script:Ui.BtnRestart = New-Button -Parent $card -Text $script:L.service.restartButton -X 300 -Y 202 -W 140 -H 36 -Kind 'Secondary' -Action 'service-restart'
    $script:Ui.BtnRemove = New-Button -Parent $card -Text $script:L.service.removeButton -X 450 -Y 202 -W 160 -H 36 -Kind 'Danger' -Action 'service-remove'

    $card2 = New-PageCard -Root $root -Height 400
    $script:Ui.ServiceInstallCard = $card2
    [void](New-Label -Parent $card2 -Text $script:L.service.installTitle -X 20 -Y 18 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $lblIntro = New-Label -Parent $card2 -Text $script:L.service.installText -X 20 -Y 44 -W ($card2.Width - 40) -H 36 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    [void](New-Label -Parent $card2 -Text $script:L.service.listLabel -X 20 -Y 86 -W 300 -H 20 -Size 9 -Style 'Bold' -Color $script:C.Muted)

    $strategies = Get-StrategyFiles
    $rows = @()
    $y = 112
    $rowW = $card2.Width - 40
    $currentStrategy = ''
    try {
        $props = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret' -ErrorAction Stop
        if ($null -ne $props.'zapret-discord-youtube') { $currentStrategy = [string]$props.'zapret-discord-youtube' }
    } catch { }
    $preselect = ''
    if ($currentStrategy -and ($strategies -contains $currentStrategy)) {
        $preselect = $currentStrategy
    } elseif ($currentStrategy -and ($strategies -contains ($currentStrategy + '.bat'))) {
        $preselect = $currentStrategy + '.bat'
    } elseif ($strategies -contains $script:CanonicalStrategy) {
        $preselect = $script:CanonicalStrategy
    } elseif ($strategies.Count -gt 0) {
        $preselect = $strategies[0]
    }
    $script:SelectedStrategy = $preselect
    foreach ($sname in $strategies) {
        $row = New-SelectRow -Parent $card2 -X 20 -Y $y -W $rowW -H 68 -Title $sname -Details (Get-StrategyDescription $sname) -Value $sname -Selected ($sname -eq $preselect) -OnClick {
            param($rowArgs)
            Select-Strategy -Name $rowArgs.Value
        }
        $rows += $row
        $y += 78
    }
    $script:Ui.StrategyRows = $rows
    if ($strategies.Count -eq 0) {
        [void](New-Label -Parent $card2 -Text $script:L.service.noSelection -X 20 -Y 114 -W 400 -H 22 -Size 9 -Color $script:C.YellowText)
        $y = 144
    }
    $btnInstall = New-Button -Parent $card2 -Text $script:L.service.installButton -X 20 -Y $y -W 300 -H 38 -Kind 'Primary' -Action 'service-install'
    $script:Ui.BtnInstall = $btnInstall
    $btnInstall.Enabled = (-not [string]::IsNullOrEmpty($script:SelectedStrategy))
    $note = New-Label -Parent $card2 -Text $script:L.service.note -X 20 -Y ($y + 48) -W ($card2.Width - 40) -H 20 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $card2.Height = $y + 48 + 24 + 14
    $card2.Add_Resize({
        param($s, $e)
        foreach ($row in $script:Ui.StrategyRows) {
            if ($row -and -not $row.IsDisposed) {
                $row.Width = [Math]::Max(200, $s.ClientSize.Width - 40)
            }
        }
    })
    return $p
}

function Refresh-ServicePage {
    if (-not $script:Ui.ServicePill) { return }
    $info = Get-ServiceInfo
    if ($info.Installed) {
        Set-PillState -Label $script:Ui.ServicePill -Text ('zapret: ' + (Get-ServiceStatusLabel $info.Status)) -Kind (Get-ServiceStatusKind $info.Status)
    } else {
        Set-PillState -Label $script:Ui.ServicePill -Text ('zapret: ' + $script:L.common.notInstalled) -Kind 'Muted'
    }
    if ($info.WinDivertInstalled) {
        $wdLabel = Get-ServiceStatusLabel $info.WinDivertStatus
        $wdKind = Get-ServiceStatusKind $info.WinDivertStatus
        Set-PillState -Label $script:Ui.WinDivertPill -Text ('WinDivert: ' + $wdLabel) -Kind $wdKind
    } else {
        Set-PillState -Label $script:Ui.WinDivertPill -Text ('WinDivert: ' + $script:L.common.notInstalled) -Kind 'Muted'
    }
    if ($info.WinwsCount -gt 0) {
        Set-PillState -Label $script:Ui.ProcessPill -Text ('winws.exe: ' + $script:L.common.runningShort) -Kind 'Ok'
    } else {
        Set-PillState -Label $script:Ui.ProcessPill -Text ('winws.exe: ' + $script:L.common.notRunningShort) -Kind 'Muted'
    }
    $strat = $script:L.common.unknown
    if ($info.Strategy) { $strat = $info.Strategy } elseif ($info.Installed) { $strat = $script:L.service.noStrategy }
    $script:Ui.ServiceStrategy.Text = $strat
    if ($info.ImagePath) {
        $script:Ui.ServiceImagePath.Text = $info.ImagePath
        if ($script:Ui.ToolTip) { $script:Ui.ToolTip.SetToolTip($script:Ui.ServiceImagePath, $info.ImagePath) }
    } else {
        $script:Ui.ServiceImagePath.Text = '-'
    }
    $script:Ui.ServiceStartType.Text = ('{0}: {1}' -f $script:L.service.startTypeLabel, (Get-StartTypeLabel $info.StartType))
    $script:Ui.BtnStart.Enabled = ($info.Installed -and $info.Status -ne 'Running')
    $script:Ui.BtnStop.Enabled = ($info.Installed -and ($info.Status -eq 'Running' -or $info.WinwsCount -gt 0))
    $script:Ui.BtnRestart.Enabled = ($info.Installed)
    $script:Ui.BtnRemove.Enabled = ($info.Installed -or $info.WinDivertInstalled -or $info.WinwsCount -gt 0)
}

# ---------------------------------------------------------------------------
# Game filter page
# ---------------------------------------------------------------------------

function Update-GameModeButtons {
    if (-not $script:Ui.GameModeButtons) { return }
    foreach ($k in $script:Ui.GameModeButtons.Keys) {
        $btn = $script:Ui.GameModeButtons[$k]
        if ($k -eq $script:GameUiMode) {
            Set-ButtonStyle -Button $btn -Kind 'Primary'
        } else {
            Set-ButtonStyle -Button $btn -Kind 'Secondary'
        }
    }
}

function Set-GameMode {
    param([string]$Mode)
    if (@('disabled', 'all', 'tcp', 'udp') -notcontains $Mode) { return }
    $script:GameUiMode = $Mode
    Update-GameModeButtons
}

function Build-GamePage {
    $p = New-Page -Key 'game'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.game.title -Subtitle $script:L.game.subtitle)

    $card = New-PageCard -Root $root -Height 180
    [void](New-Label -Parent $card -Text $script:L.game.currentTitle -X 20 -Y 16 -W ($card.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $script:Ui.GameCurrentMode = Add-KeyValueLine -Parent $card -X 20 -Y 46 -W ($card.Width - 40) -Label $script:L.game.modeLabel -Value '' -ValueBold $true
    $script:Ui.GameCurrentTcp = Add-KeyValueLine -Parent $card -X 20 -Y 84 -W ($card.Width - 40) -Label $script:L.game.tcpLabel -Value ''
    $script:Ui.GameCurrentUdp = Add-KeyValueLine -Parent $card -X 20 -Y 122 -W ($card.Width - 40) -Label $script:L.game.udpLabel -Value ''

    $card2 = New-PageCard -Root $root -Height 312
    [void](New-Label -Parent $card2 -Text $script:L.game.settingsTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card2 -Text $script:L.game.modeLabel -X 20 -Y 46 -W 300 -H 20 -Size 9.5 -Style 'Bold')
    $modeKeys = @('disabled', 'all', 'tcp', 'udp')
    $modeLabels = @($script:L.game.modeDisabled, $script:L.game.modeAll, $script:L.game.modeTcp, $script:L.game.modeUdp)
    $script:Ui.GameModeButtons = @{}
    for ($i = 0; $i -lt $modeKeys.Count; $i++) {
        $mk = $modeKeys[$i]
        $btn = New-Button -Parent $card2 -Text $modeLabels[$i] -X (20 + $i * 190) -Y 68 -W 180 -H 36 -Kind 'Secondary' -Action ''
        $btn.AccessibleName = $mk
        $btn.Add_Click({ param($s, $e) Set-GameMode $s.AccessibleName })
        $script:Ui.GameModeButtons[$mk] = $btn
    }
    [void](New-Label -Parent $card2 -Text $script:L.game.tcpLabel -X 20 -Y 118 -W 280 -H 20 -Size 9.5 -Style 'Bold')
    [void](New-Label -Parent $card2 -Text $script:L.game.udpLabel -X 320 -Y 118 -W 280 -H 20 -Size 9.5 -Style 'Bold')
    $tcpInput = New-TextInput -Parent $card2 -X 20 -Y 142 -W 280 -H 36 -FontFamily 'Consolas' -FontSize 10
    $udpInput = New-TextInput -Parent $card2 -X 320 -Y 142 -W 280 -H 36 -FontFamily 'Consolas' -FontSize 10
    $script:Ui.GameTcpBox = $tcpInput.Box
    $script:Ui.GameUdpBox = $udpInput.Box
    $hint = New-Label -Parent $card2 -Text $script:L.game.rangeHint -X 20 -Y 188 -W ($card2.Width - 40) -H 34 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $script:Ui.GameHint = $hint
    $btnReset = New-Button -Parent $card2 -Text $script:L.game.reset -X 20 -Y 232 -W 240 -H 36 -Kind 'Secondary' -Action 'game-reset'
    $btnSave = New-Button -Parent $card2 -Text $script:L.game.save -X 272 -Y 232 -W 240 -H 36 -Kind 'Primary' -Action 'game-save'
    [void](New-Label -Parent $card2 -Text $script:L.game.note -X 20 -Y 276 -W ($card2.Width - 40) -H 20 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    return $p
}

function Refresh-GamePage {
    if (-not $script:Ui.GameCurrentMode) { return }
    $state = Get-GameFilterState
    $script:GameUiMode = $state.Mode
    $script:Ui.GameTcpBox.Text = $state.Tcp
    $script:Ui.GameUdpBox.Text = $state.Udp
    $script:Ui.GameCurrentMode.Text = Get-GameFilterModeLabel $state.Mode
    if ($state.Mode -eq 'disabled') { $script:Ui.GameCurrentMode.ForeColor = $script:C.Muted } else { $script:Ui.GameCurrentMode.ForeColor = $script:C.GreenText }
    $script:Ui.GameCurrentTcp.Text = $state.Tcp
    $script:Ui.GameCurrentUdp.Text = $state.Udp
    Update-GameModeButtons
}

# ---------------------------------------------------------------------------
# IPSet page
# ---------------------------------------------------------------------------

function Build-IpSetPage {
    $p = New-Page -Key 'ipset'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.ipset.title -Subtitle $script:L.ipset.subtitle)

    $card = New-PageCard -Root $root -Height 206
    [void](New-Label -Parent $card -Text $script:L.ipset.currentTitle -X 20 -Y 16 -W ($card.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $script:Ui.IpSetPill = New-Pill -Parent $card -X 20 -Y 48 -W 150 -H 26 -Kind 'Muted'
    $script:Ui.IpSetLines = Add-KeyValueLine -Parent $card -X 190 -Y 46 -W ($card.Width - 230) -Label $script:L.ipset.linesLabel -Value '' -ValueBold $true
    $script:Ui.IpSetBackup = Add-KeyValueLine -Parent $card -X 20 -Y 86 -W ($card.Width - 40) -Label $script:L.ipset.backupLabel -Value ''
    $script:Ui.IpSetModified = Add-KeyValueLine -Parent $card -X 20 -Y 124 -W ($card.Width - 40) -Label $script:L.ipset.modifiedLabel -Value ''

    $card2 = New-PageCard -Root $root -Height 122
    [void](New-Label -Parent $card2 -Text $script:L.ipset.switchTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $script:Ui.IpSetSwitchButtons = @{}
    $targets = @('loaded', 'none', 'any')
    for ($i = 0; $i -lt $targets.Count; $i++) {
        $target = $targets[$i]
        $btn = New-Button -Parent $card2 -Text ($script:L.ipset.switchTo -f $target) -X (20 + $i * 246) -Y 52 -W 236 -H 38 -Kind 'Secondary' -Action ('ipset-switch:' + $target)
        $script:Ui.IpSetSwitchButtons[$target] = $btn
    }

    $card3 = New-PageCard -Root $root -Height 166
    [void](New-Label -Parent $card3 -Text $script:L.ipset.updateTitle -X 20 -Y 16 -W ($card3.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card3 -Text $script:L.ipset.updateText -X 20 -Y 44 -W ($card3.Width - 40) -H 46 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    [void](New-Button -Parent $card3 -Text $script:L.ipset.updateButton -X 20 -Y 102 -W 260 -H 38 -Kind 'Primary' -Action 'ipset-update')

    $card4 = New-PageCard -Root $root -Height 178
    [void](New-Label -Parent $card4 -Text $script:L.hosts.title -X 20 -Y 16 -W ($card4.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card4 -Text $script:L.hosts.descText -X 20 -Y 44 -W ($card4.Width - 40) -H 56 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    [void](New-Button -Parent $card4 -Text $script:L.hosts.checkButton -X 20 -Y 114 -W 260 -H 38 -Kind 'Primary' -Action 'hosts-update')
    return $p
}

function Refresh-IpSetPage {
    if (-not $script:Ui.IpSetPill) { return }
    $st = Get-IpSetState
    $kind = 'Muted'
    if ($st.Mode -eq 'loaded') { $kind = 'Ok' } elseif ($st.Mode -eq 'none') { $kind = 'Warn' }
    Set-PillState -Label $script:Ui.IpSetPill -Text $st.Mode -Kind $kind
    $script:Ui.IpSetLines.Text = [string]$st.LineCount
    if ($st.HasBackup) {
        $script:Ui.IpSetBackup.Text = ('{0} ({1})' -f $script:L.common.present, $st.BackupTime)
    } else {
        $script:Ui.IpSetBackup.Text = $script:L.common.absent
    }
    if ($st.Modified) { $script:Ui.IpSetModified.Text = $st.Modified } else { $script:Ui.IpSetModified.Text = $script:L.ipset.noFile }
    foreach ($target in $script:Ui.IpSetSwitchButtons.Keys) {
        $btn = $script:Ui.IpSetSwitchButtons[$target]
        $enabled = ($target -ne $st.Mode)
        if ($target -eq 'loaded' -and -not $st.HasBackup) { $enabled = $false }
        $btn.Enabled = $enabled
        if ($script:Ui.ToolTip) {
            if ($target -eq 'loaded' -and -not $st.HasBackup) {
                $script:Ui.ToolTip.SetToolTip($btn, $script:L.ipset.switchNoBackup)
            } else {
                $script:Ui.ToolTip.SetToolTip($btn, '')
            }
        }
    }
}

# ---------------------------------------------------------------------------
# Auto-update page
# ---------------------------------------------------------------------------

function Build-AutoUpdatePage {
    $p = New-Page -Key 'autoupdate'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.autoupdate.title -Subtitle $script:L.autoupdate.subtitle)

    $card = New-PageCard -Root $root -Height 214
    [void](New-Label -Parent $card -Text $script:L.autoupdate.statusTitle -X 20 -Y 16 -W ($card.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $script:Ui.UpdateFlagPill = New-Pill -Parent $card -X 20 -Y 48 -W 190 -H 26 -Kind 'Muted'
    $script:Ui.UpdateTaskPill = New-Pill -Parent $card -X 220 -Y 48 -W 230 -H 26 -Kind 'Muted'
    $script:Ui.UpdateLocal = Add-KeyValueLine -Parent $card -X 20 -Y 86 -W ($card.Width - 40) -Label $script:L.autoupdate.localLabel -Value '' -ValueBold $true
    $script:Ui.UpdateLast = Add-KeyValueLine -Parent $card -X 20 -Y 122 -W ($card.Width - 40) -Label $script:L.autoupdate.lastLabel -Value ''
    $script:Ui.UpdateBackup = Add-KeyValueLine -Parent $card -X 20 -Y 158 -W ($card.Width - 40) -Label $script:L.autoupdate.backupLabel -Value ''

    $card2 = New-PageCard -Root $root -Height 262
    [void](New-Label -Parent $card2 -Text $script:L.autoupdate.manualTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    $btns = @()
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.enableButton -X 20 -Y 48 -W 300 -H 36 -Kind 'Success' -Action 'update-enable'
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.disableButton -X 340 -Y 48 -W 300 -H 36 -Kind 'Danger' -Action 'update-disable'
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.checkButton -X 20 -Y 96 -W 300 -H 36 -Kind 'Primary' -Action 'update-check'
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.installButton -X 340 -Y 96 -W 300 -H 36 -Kind 'Secondary' -Action 'update-install'
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.logButton -X 20 -Y 144 -W 300 -H 36 -Kind 'Secondary' -Action 'update-log'
    $btns += New-Button -Parent $card2 -Text $script:L.autoupdate.folderButton -X 340 -Y 144 -W 300 -H 36 -Kind 'Secondary' -Action 'update-folder'
    $script:Ui.UpdateButtons = $btns
    $card2.Add_Resize({
        param($s, $e)
        $arr = $script:Ui.UpdateButtons
        if (-not $arr -or $arr.Count -lt 6) { return }
        $w = [Math]::Max(150, [int](($s.ClientSize.Width - 40 - 12) / 2))
        for ($i = 0; $i -lt 6; $i++) {
            $col = $i % 2
            $row = [int][Math]::Floor($i / 2)
            $arr[$i].Location = New-Object System.Drawing.Point((20 + $col * ($w + 12)), (48 + $row * 48))
            $arr[$i].Size = New-Object System.Drawing.Size($w, 36)
        }
    })
    $note = New-Label -Parent $card2 -Text $script:L.autoupdate.installNote -X 20 -Y 196 -W ($card2.Width - 40) -H 46 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right'

    $card3 = New-PageCard -Root $root -Height 164
    [void](New-Label -Parent $card3 -Text $script:L.autoupdate.descTitle -X 20 -Y 16 -W ($card3.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card3 -Text $script:L.autoupdate.descText -X 20 -Y 44 -W ($card3.Width - 40) -H 100 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    return $p
}

function Refresh-AutoUpdatePage {
    if (-not $script:Ui.UpdateFlagPill) { return }
    $st = Get-AutoUpdateState
    if ($st.Flag) {
        Set-PillState -Label $script:Ui.UpdateFlagPill -Text ('{0}: {1}' -f $script:L.autoupdate.flagLabel, $script:L.common.enabled) -Kind 'Ok'
    } else {
        Set-PillState -Label $script:Ui.UpdateFlagPill -Text ('{0}: {1}' -f $script:L.autoupdate.flagLabel, $script:L.common.disabled) -Kind 'Muted'
    }
    if ($st.Task) {
        Set-PillState -Label $script:Ui.UpdateTaskPill -Text ('{0}: {1}' -f $script:L.autoupdate.taskLabel, $script:L.common.present) -Kind 'Ok'
    } else {
        $kind = 'Muted'
        if ($st.Flag) { $kind = 'Warn' }
        Set-PillState -Label $script:Ui.UpdateTaskPill -Text ('{0}: {1}' -f $script:L.autoupdate.taskLabel, $script:L.common.absent) -Kind $kind
    }
    $localText = $st.Local
    if ($st.Latest) { $localText += ('  /  ' + $st.Latest) }
    $script:Ui.UpdateLocal.Text = $localText
    if ($st.LastResult) {
        $last = $st.LastResult
        if ($st.LastCheck) { $last += (' - ' + $st.LastCheck) }
        $script:Ui.UpdateLast.Text = $last
    } else {
        $script:Ui.UpdateLast.Text = $script:L.autoupdate.noState
    }
    if ($st.Backup) { $script:Ui.UpdateBackup.Text = $st.Backup } else { $script:Ui.UpdateBackup.Text = $script:L.autoupdate.noState }
    if ($script:Ui.UpdateButtons -and $script:Ui.UpdateButtons.Count -ge 6) {
        $script:Ui.UpdateButtons[0].Enabled = (-not ($st.Flag -and $st.Task))
        $script:Ui.UpdateButtons[1].Enabled = $st.Flag
    }
}

# ---------------------------------------------------------------------------
# AI Region Bypass page
# ---------------------------------------------------------------------------

function Select-AiVariant {
    param([string]$Key)
    $script:SelectedAiVariant = $Key
    foreach ($row in $script:Ui.AiRows) {
        $t = $row.Tag
        if ($t -is [hashtable]) {
            $t.Selected = ($t.Value -eq $Key)
            $row.Invalidate()
        }
    }
    if ($script:Ui.BtnAiApply) {
        $script:Ui.BtnAiApply.Enabled = (-not [string]::IsNullOrEmpty($Key))
    }
    if ($script:Ui.AiSelectedLabel) {
        if ($Key) {
            $script:Ui.AiSelectedLabel.Text = ($script:L.ai.selectedLabel -f (Get-AiVariantLabel $Key))
        } else {
            $script:Ui.AiSelectedLabel.Text = ($script:L.ai.selectedLabel -f $script:L.ai.selectedNone)
        }
    }
}

function Build-AiPage {
    $p = New-Page -Key 'ai'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.ai.title -Subtitle $script:L.ai.subtitle)

    $card = New-PageCard -Root $root -Height 196
    [void](New-Label -Parent $card -Text $script:L.ai.currentTitle -X 20 -Y 16 -W ($card.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card -Text $script:L.ai.activeVariant -X 20 -Y 46 -W ($card.Width - 40) -H 18 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $script:Ui.AiActiveValue = New-Label -Parent $card -Text '' -X 20 -Y 63 -W ($card.Width - 40) -H 26 -Size 11 -Style 'Bold' -Color $script:C.AccentLight -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $script:Ui.AiHostsPill = New-Pill -Parent $card -X 20 -Y 100 -W 160 -H 26 -Kind 'Muted'
    $script:Ui.AiRulesPill = New-Pill -Parent $card -X 190 -Y 100 -W 180 -H 26 -Kind 'Muted'
    $script:Ui.AiDohPill = New-Pill -Parent $card -X 380 -Y 100 -W 180 -H 26 -Kind 'Muted'
    $script:Ui.BtnAiDiag = New-Button -Parent $card -Text $script:L.ai.diagButton -X 20 -Y 142 -W 170 -H 36 -Kind 'Secondary' -Action 'ai-diag'
    $script:Ui.BtnAiDisable = New-Button -Parent $card -Text $script:L.ai.disableButton -X 202 -Y 142 -W 220 -H 36 -Kind 'Danger' -Action 'ai-disable'

    $card2 = New-PageCard -Root $root -Height 606
    $script:Ui.AiVariantsCard = $card2
    [void](New-Label -Parent $card2 -Text $script:L.ai.variantsTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card2 -Text $script:L.ai.variantsHint -X 20 -Y 42 -W ($card2.Width - 40) -H 20 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $rows = @()
    $y = 72
    $rowW = $card2.Width - 40
    foreach ($key in $script:AiKeys) {
        $row = New-SelectRow -Parent $card2 -X 20 -Y $y -W $rowW -H 84 -Title (Get-AiVariantLabel $key) -Details (Get-AiVariantDetails $key) -Value $key -Selected $false -Badge '' -BadgeKind 'Ok' -TitleSize 10 -DetailsWrap $true -OnClick {
            param($rowArgs)
            Select-AiVariant -Key $rowArgs.Value
        }
        $rows += $row
        $y += 94
    }
    $script:Ui.AiRows = $rows
    $applyY = $y + 4
    $script:Ui.BtnAiApply = New-Button -Parent $card2 -Text $script:L.ai.applyButton -X 20 -Y $applyY -W 260 -H 38 -Kind 'Primary' -Action 'ai-apply'
    $script:Ui.BtnAiApply.Enabled = $false
    $script:Ui.AiSelectedLabel = New-Label -Parent $card2 -Text '' -X 292 -Y ($applyY + 9) -W ($card2.Width - 312) -H 22 -Size 9 -Color $script:C.Muted -Anchor 'Top,Left,Right' -AutoEllipsis $true
    $card2.Height = $applyY + 38 + 18
    $card2.Add_Resize({
        param($s, $e)
        foreach ($row in $script:Ui.AiRows) {
            if ($row -and -not $row.IsDisposed) {
                $row.Width = [Math]::Max(240, $s.ClientSize.Width - 40)
            }
        }
    })

    $card3 = New-PageCard -Root $root -Height 180
    [void](New-Label -Parent $card3 -Text $script:L.ai.notesTitle -X 20 -Y 16 -W ($card3.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card3 -Text $script:L.ai.notesText -X 20 -Y 44 -W ($card3.Width - 40) -H 120 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    return $p
}

function Refresh-AiPage {
    if (-not $script:Ui.AiActiveValue) { return }
    $st = Get-AiStateDetailed
    $activeKey = $st.Key
    if ($activeKey -and $activeKey -ne 'disabled') {
        $script:Ui.AiActiveValue.Text = $st.Label
        $script:Ui.AiActiveValue.ForeColor = $script:C.AccentLight
    } else {
        $script:Ui.AiActiveValue.Text = $script:L.common.disabledF
        $script:Ui.AiActiveValue.ForeColor = $script:C.Muted
    }
    $hostsText = $script:L.common.absent
    $hostsKind = 'Muted'
    if ($st.HostsBlock) { $hostsText = $script:L.common.present; $hostsKind = 'Ok' }
    Set-PillState -Label $script:Ui.AiHostsPill -Text ($script:L.ai.hostsPill -f $hostsText) -Kind $hostsKind

    $rulesText = $script:L.ai.unknownCount
    $rulesKind = 'Muted'
    if ($st.Rules -ge 0) { $rulesText = [string]$st.Rules; if ($st.Rules -gt 0) { $rulesKind = 'Accent' } }
    Set-PillState -Label $script:Ui.AiRulesPill -Text ($script:L.ai.rulesPill -f $rulesText) -Kind $rulesKind

    $dohText = $script:L.ai.unknownCount
    $dohKind = 'Muted'
    if ($st.Doh -ge 0) { $dohText = [string]$st.Doh; if ($st.Doh -gt 0) { $dohKind = 'Accent' } }
    Set-PillState -Label $script:Ui.AiDohPill -Text ($script:L.ai.dohPill -f $dohText) -Kind $dohKind

    if (-not $script:SelectedAiVariant -and $activeKey -and $activeKey -ne 'disabled' -and ($script:AiKeys -contains $activeKey)) {
        $script:SelectedAiVariant = $activeKey
    }
    foreach ($row in $script:Ui.AiRows) {
        $t = $row.Tag
        if ($t -isnot [hashtable]) { continue }
        if ($t.Value -eq $activeKey) {
            $t.Badge = $script:L.ai.activeBadge
            $t.BadgeKind = 'Ok'
        } else {
            $t.Badge = ''
        }
        $t.Selected = ($t.Value -eq $script:SelectedAiVariant)
        $row.Invalidate()
    }
    if ($script:SelectedAiVariant) {
        Select-AiVariant -Key $script:SelectedAiVariant
    } else {
        if ($script:Ui.BtnAiApply) { $script:Ui.BtnAiApply.Enabled = $false }
        if ($script:Ui.AiSelectedLabel) { $script:Ui.AiSelectedLabel.Text = ($script:L.ai.selectedLabel -f $script:L.ai.selectedNone) }
    }
}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------

function New-DiagRow {
    param($Parent, [int]$X = 0, [int]$Y = 0, [int]$W = 400, [int]$H = 56, [string]$Status = 'info', [string]$Title = '', [string]$Text = '')
    $p = New-Object System.Windows.Forms.Panel
    $p.BackColor = $script:C.Card2
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.Tag = @{ Status = $Status; Title = $Title; Text = $Text }
    $p.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 8 })
    $p.Add_Paint({
        param($s, $e)
        $t = $s.Tag
        if ($t -isnot [hashtable]) { return }
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $w = $s.Width
        $h = $s.Height
        $d = 16
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, $d, $d, 180, 90)
        $path.AddArc(($w - $d), 0, $d, $d, 270, 90)
        $path.AddArc(($w - $d), ($h - $d), $d, $d, 0, 90)
        $path.AddArc(0, ($h - $d), $d, $d, 90, 90)
        $path.CloseFigure()
        $brBg = New-Object System.Drawing.SolidBrush($script:C.Card2)
        $g.FillPath($brBg, $path)
        $brBg.Dispose()
        $path.Dispose()

        $dotColor = $script:C.AccentLight
        $pillText = $script:L.diag.resInfo
        $pillBg = $script:C.BlueBg
        $pillFg = $script:C.AccentLight
        switch ($t.Status) {
            'ok' {
                $dotColor = $script:C.GreenText
                $pillText = $script:L.diag.resOk
                $pillBg = $script:C.GreenBg
                $pillFg = $script:C.GreenText
            }
            'warn' {
                $dotColor = $script:C.YellowText
                $pillText = $script:L.diag.resWarn
                $pillBg = $script:C.YellowBg
                $pillFg = $script:C.YellowText
            }
            'error' {
                $dotColor = $script:C.RedText
                $pillText = $script:L.diag.resErr
                $pillBg = $script:C.RedBg
                $pillFg = $script:C.RedText
            }
        }
        $dotBrush = New-Object System.Drawing.SolidBrush($dotColor)
        $g.FillEllipse($dotBrush, 16, 12, 10, 10)
        $dotBrush.Dispose()
        $pillW = 96
        $pillH = 22
        $pillX = $w - 16 - $pillW
        $pillY = [int](($h - $pillH) / 2)
        $bpath = New-Object System.Drawing.Drawing2D.GraphicsPath
        $bpath.AddArc($pillX, $pillY, 12, 12, 180, 90)
        $bpath.AddArc(($pillX + $pillW - 12), $pillY, 12, 12, 270, 90)
        $bpath.AddArc(($pillX + $pillW - 12), ($pillY + $pillH - 12), 12, 12, 0, 90)
        $bpath.AddArc($pillX, ($pillY + $pillH - 12), 12, 12, 90, 90)
        $bpath.CloseFigure()
        $pbr = New-Object System.Drawing.SolidBrush($pillBg)
        $g.FillPath($pbr, $bpath)
        $pbr.Dispose()
        $bpath.Dispose()
        $pf = Get-UIFont -Size 8 -Style 'Bold'
        $pfgBrush = New-Object System.Drawing.SolidBrush($pillFg)
        $psf = New-Object System.Drawing.StringFormat
        $psf.Alignment = [System.Drawing.StringAlignment]::Center
        $psf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $prect = New-Object System.Drawing.RectangleF($pillX, $pillY, $pillW, $pillH)
        $g.DrawString($pillText, $pf, $pfgBrush, $prect, $psf)
        $psf.Dispose()
        $pfgBrush.Dispose()

        $textW = [Math]::Max(60, $w - 36 - $pillW - 28)
        $tf = Get-UIFont -Size 9.5 -Style 'Bold'
        $tbrush = New-Object System.Drawing.SolidBrush($script:C.Text)
        $tsf = New-Object System.Drawing.StringFormat
        $tsf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
        $tsf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $g.DrawString($t.Title, $tf, $tbrush, (New-Object System.Drawing.RectangleF(36, 7, $textW, 20)), $tsf)
        $tsf.Dispose()
        $tbrush.Dispose()
        $df = Get-UIFont -Size 8.5 -Style 'Regular'
        $dbrush = New-Object System.Drawing.SolidBrush($script:C.Muted)
        $dsf = New-Object System.Drawing.StringFormat
        $dsf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
        $dsf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $g.DrawString($t.Text, $df, $dbrush, (New-Object System.Drawing.RectangleF(36, 28, $textW, 20)), $dsf)
        $dsf.Dispose()
        $dbrush.Dispose()
    })
    if ($Parent) { $Parent.Controls.Add($p) }
    Set-RoundedRegion -Control $p -Radius 8
    return $p
}

function Add-DiagItem {
    param($List, [string]$Status, [string]$Title, [string]$Text)
    $List.Add(@{ Status = $Status; Title = $Title; Text = $Text })
}

function Invoke-DiagnosticsRun {
    $c = $script:L.diag.checks
    $results = New-Object 'System.Collections.Generic.List[object]'

    # Base Filtering Engine
    $bfeOk = $false
    try {
        $bfe = Get-Service -Name 'BFE' -ErrorAction Stop
        $bfeOk = ($bfe.Status -eq 'Running')
    } catch { $bfeOk = $false }
    if ($bfeOk) { Add-DiagItem -List $results -Status 'ok' -Title $c.bfe -Text $c.bfeOk }
    else { Add-DiagItem -List $results -Status 'error' -Title $c.bfe -Text $c.bfeBad }

    # System proxy
    $proxyOn = $false
    $proxyServer = ''
    try {
        $inet = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($inet.ProxyEnable -eq 1) {
            $proxyOn = $true
            if ($null -ne $inet.ProxyServer) { $proxyServer = [string]$inet.ProxyServer }
        }
    } catch { }
    if ($proxyOn) { Add-DiagItem -List $results -Status 'warn' -Title $c.proxy -Text ($c.proxyWarn -f $proxyServer) }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.proxy -Text $c.proxyOk }

    # TCP timestamps
    $tsOk = $false
    try {
        $tsOut = (& netsh interface tcp show global 2>$null | Out-String)
        $tsLine = @(($tsOut -split "`r?`n") | Where-Object { $_ -match '(?i)timestamps' } | Select-Object -First 1)
        if ($tsLine.Count -gt 0) {
            $tsOk = ($tsLine[0] -match '(?i)enabled')
        }
    } catch { }
    if ($tsOk) { Add-DiagItem -List $results -Status 'ok' -Title $c.timestamps -Text $c.timestampsOk }
    else { Add-DiagItem -List $results -Status 'warn' -Title $c.timestamps -Text $c.timestampsWarn }

    # Adguard
    $adg = @(Get-Process -Name 'AdguardSvc' -ErrorAction SilentlyContinue)
    if ($adg.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.adguard -Text $c.adguardBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.adguard -Text $c.adguardOk }

    # Services list for several checks
    $allServices = @()
    try { $allServices = @(Get-Service -ErrorAction SilentlyContinue) } catch { }

    $killerFound = @($allServices | Where-Object { $_.Name -match '(?i)killer' -or $_.DisplayName -match '(?i)killer' })
    if ($killerFound.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.killer -Text $c.killerBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.killer -Text $c.killerOk }

    $intelFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        ($hay -match '(?i)intel') -and ($hay -match '(?i)connectivity') -and ($hay -match '(?i)network')
    })
    if ($intelFound.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.intel -Text $c.intelBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.intel -Text $c.intelOk }

    $cpFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        ($hay -match '(?i)TracSrvWrapper') -or ($hay -match '(?i)EPWD')
    })
    if ($cpFound.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.checkpoint -Text $c.checkpointBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.checkpoint -Text $c.checkpointOk }

    $sbFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        $hay -match '(?i)smartbyte'
    })
    if ($sbFound.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.smartbyte -Text $c.smartbyteBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.smartbyte -Text $c.smartbyteOk }

    # Cyrillic path
    if ($script:Root -match '[\u0400-\u04FF]') { Add-DiagItem -List $results -Status 'warn' -Title $c.cyrillic -Text $c.cyrillicWarn }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.cyrillic -Text $c.cyrillicOk }

    # OneDrive folder
    $inOneDrive = $false
    if ($env:OneDrive) {
        try {
            $od = $env:OneDrive.TrimEnd('\') + '\'
            if ($script:Root.StartsWith($od, [System.StringComparison]::OrdinalIgnoreCase)) { $inOneDrive = $true }
        } catch { }
    }
    if ($inOneDrive) { Add-DiagItem -List $results -Status 'warn' -Title $c.onedrive -Text $c.onedriveWarn }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.onedrive -Text $c.onedriveOk }

    # WinDivert64.sys presence
    $sysOk = $false
    try { $sysOk = (@(Get-ChildItem -LiteralPath $script:Paths.BinDir -Filter '*.sys' -ErrorAction SilentlyContinue).Count -gt 0) } catch { $sysOk = $false }
    if ($sysOk) { Add-DiagItem -List $results -Status 'ok' -Title $c.windivertSys -Text $c.windivertOk }
    else { Add-DiagItem -List $results -Status 'error' -Title $c.windivertSys -Text $c.windivertBad }

    # VPN services
    $vpnFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        $hay -match '(?i)\bVPN\b' -or $hay -match '(?i)HappService'
    })
    if ($vpnFound.Count -gt 0) {
        $names = (@($vpnFound | Select-Object -First 5 | ForEach-Object { $_.Name })) -join ', '
        Add-DiagItem -List $results -Status 'warn' -Title $c.vpn -Text ($c.vpnWarn -f $names)
    } else {
        Add-DiagItem -List $results -Status 'ok' -Title $c.vpn -Text $c.vpnOk
    }

    # Windows secure DNS (DoH)
    $dohFound = $false
    try {
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters'
        if (Test-Path -LiteralPath $base) {
            $keys = @(Get-ChildItem -LiteralPath $base -Recurse -ErrorAction SilentlyContinue)
            foreach ($k in $keys) {
                try {
                    $props = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction Stop
                    if ($null -ne $props.DohFlags -and [int]$props.DohFlags -gt 0) { $dohFound = $true; break }
                } catch { }
            }
        }
    } catch { }
    if ($dohFound) { Add-DiagItem -List $results -Status 'ok' -Title $c.secureDns -Text $c.secureDnsOk }
    else { Add-DiagItem -List $results -Status 'warn' -Title $c.secureDns -Text $c.secureDnsWarn }

    # Hosts entries for YouTube
    $ytFound = $false
    try {
        if (Test-Path -LiteralPath $script:Paths.HostsFile) {
            foreach ($line in [System.IO.File]::ReadAllLines($script:Paths.HostsFile)) {
                $trim = $line.Trim()
                if (-not $trim) { continue }
                if ($trim.StartsWith('#')) { continue }
                if ($trim -match '(?i)youtube\.com' -or $trim -match '(?i)youtu\.be') { $ytFound = $true; break }
            }
        }
    } catch { }
    if ($ytFound) { Add-DiagItem -List $results -Status 'warn' -Title $c.hostsYoutube -Text $c.hostsYoutubeWarn }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.hostsYoutube -Text $c.hostsOk }

    # winws process
    $winwsCount = 0
    try { $winwsCount = @(Get-Process -Name 'winws' -ErrorAction SilentlyContinue).Count } catch { $winwsCount = 0 }
    if ($winwsCount -gt 0) { Add-DiagItem -List $results -Status 'info' -Title $c.winws -Text ($c.winwsRunning -f $winwsCount) }
    else { Add-DiagItem -List $results -Status 'info' -Title $c.winws -Text $c.winwsStopped }

    # WinDivert conflict
    $wdActive = $false
    try {
        $wdSvc = Get-Service -Name 'WinDivert' -ErrorAction SilentlyContinue
        if ($wdSvc -and $wdSvc.Status -in @('Running', 'StopPending')) { $wdActive = $true }
    } catch { }
    if ($winwsCount -eq 0 -and $wdActive) { Add-DiagItem -List $results -Status 'error' -Title $c.windivertConflict -Text $c.windivertConflictBad }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.windivertConflict -Text $c.windivertConflictOk }

    # Conflicting DPI services
    $conflicts = @()
    foreach ($n in $script:ConflictServices) {
        try {
            $s = Get-Service -Name $n -ErrorAction Stop
            if ($s) { $conflicts += $n }
        } catch { }
    }
    if ($conflicts.Count -gt 0) { Add-DiagItem -List $results -Status 'error' -Title $c.conflictServices -Text ($c.conflictServicesBad -f ($conflicts -join ', ')) }
    else { Add-DiagItem -List $results -Status 'ok' -Title $c.conflictServices -Text $c.conflictServicesOk }

    # zapret service
    $zapSvc = $null
    try { $zapSvc = Get-Service -Name 'zapret' -ErrorAction SilentlyContinue } catch { }
    if ($zapSvc) {
        if ($zapSvc.Status -eq 'Running') { Add-DiagItem -List $results -Status 'ok' -Title $c.serviceZapret -Text $c.serviceZapretRunning }
        else { Add-DiagItem -List $results -Status 'warn' -Title $c.serviceZapret -Text $c.serviceZapretStopped }
    } else {
        Add-DiagItem -List $results -Status 'warn' -Title $c.serviceZapret -Text $c.serviceZapretAbsent
    }

    $script:DiagResults = $results.ToArray()
    Render-DiagResults
    $okCount = @($script:DiagResults | Where-Object { $_.Status -eq 'ok' }).Count
    $warnCount = @($script:DiagResults | Where-Object { $_.Status -eq 'warn' }).Count
    $errCount = @($script:DiagResults | Where-Object { $_.Status -eq 'error' }).Count
    $summary = $script:L.diag.summary -f $okCount, $warnCount, $errCount
    $script:Ui.DiagSummary.Text = $summary
    if ($errCount -gt 0) { $script:Ui.DiagSummary.ForeColor = $script:C.RedText }
    elseif ($warnCount -gt 0) { $script:Ui.DiagSummary.ForeColor = $script:C.YellowText }
    else { $script:Ui.DiagSummary.ForeColor = $script:C.GreenText }
    Add-Log ('Diagnostics: ' + $summary) 'CMD'
    foreach ($r in $script:DiagResults) {
        if ($r.Status -ne 'ok') {
            Add-Log ('[{0}] {1}: {2}' -f $r.Status.ToUpperInvariant(), $r.Title, $r.Text) 'WARN'
        }
    }
}

function Update-DiagResultsLayout {
    $card = $script:Ui.DiagResultsCard
    if (-not $card) { return }
    $rows = $script:Ui.DiagRows
    if (-not $rows) { return }
    $w = [Math]::Max(200, $card.ClientSize.Width - 40)
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $row = $rows[$i]
        if ($row -and -not $row.IsDisposed) {
            $row.Width = $w
            $row.Location = New-Object System.Drawing.Point(0, ($i * 64))
        }
    }
}

function Render-DiagResults {
    $panel = $script:Ui.DiagListPanel
    if (-not $panel) { return }
    if ($script:Ui.DiagRows) {
        foreach ($row in $script:Ui.DiagRows) {
            try { $panel.Controls.Remove($row); $row.Dispose() } catch { }
        }
    }
    $script:Ui.DiagRows = @()
    $rows = @()
    $i = 0
    foreach ($r in $script:DiagResults) {
        $row = New-DiagRow -Parent $panel -X 0 -Y ($i * 64) -W 600 -H 56 -Status $r.Status -Title $r.Title -Text $r.Text
        $rows += $row
        $i++
    }
    $script:Ui.DiagRows = $rows
    $panel.Height = [Math]::Max(10, $rows.Count * 64 - 8)
    $card = $script:Ui.DiagResultsCard
    $card.Height = 16 + $panel.Height + 16
    $card.Visible = ($rows.Count -gt 0)
    Update-DiagResultsLayout
    try { $script:Pages['diagnostics'].Root.PerformLayout() } catch { }
}

function Build-DiagnosticsPage {
    $p = New-Page -Key 'diagnostics'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.diag.title -Subtitle $script:L.diag.subtitle)

    $card = New-PageCard -Root $root -Height 98
    $script:Ui.DiagSummary = New-Label -Parent $card -Text $script:L.diag.notRun -X 20 -Y 20 -W ($card.Width - 290) -H 56 -Size 9.5 -Style 'Bold' -Color $script:C.Muted -Anchor 'Top,Left,Right'
    $btn = New-Button -Parent $card -Text $script:L.diag.runButton -X ($card.Width - 260) -Y 26 -W 240 -H 40 -Kind 'Primary' -Action 'diag-run' -Anchor 'Top,Right'

    $resultsCard = New-PageCard -Root $root -Height 120
    $resultsCard.Visible = $false
    $script:Ui.DiagResultsCard = $resultsCard
    $listPanel = New-Object System.Windows.Forms.Panel
    $listPanel.BackColor = $script:C.Card
    $listPanel.Location = New-Object System.Drawing.Point(20, 16)
    $listPanel.Size = New-Object System.Drawing.Size(($resultsCard.Width - 40), 10)
    $listPanel.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $resultsCard.Controls.Add($listPanel)
    $script:Ui.DiagListPanel = $listPanel
    $resultsCard.Add_Resize({
        param($s, $e)
        $lp = $script:Ui.DiagListPanel
        if ($lp) { $lp.Width = [Math]::Max(200, $s.ClientSize.Width - 40) }
        Update-DiagResultsLayout
    })

    $fixCard = New-PageCard -Root $root -Height 150
    [void](New-Label -Parent $fixCard -Text $script:L.diag.fixTitle -X 20 -Y 16 -W ($fixCard.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $fixCard -Text $script:L.diag.fixText -X 20 -Y 44 -W ($fixCard.Width - 40) -H 34 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    [void](New-Button -Parent $fixCard -Text $script:L.diag.btnEnableTimestamps -X 20 -Y 92 -W 240 -H 36 -Kind 'Secondary' -Action 'diag-timestamps')
    [void](New-Button -Parent $fixCard -Text $script:L.diag.btnRemoveConflicts -X 272 -Y 92 -W 250 -H 36 -Kind 'Danger' -Action 'diag-remove-conflicts')
    [void](New-Button -Parent $fixCard -Text $script:L.diag.btnClearDiscord -X 534 -Y 92 -W 220 -H 36 -Kind 'Secondary' -Action 'diag-clear-discord')
    return $p
}

function Refresh-DiagnosticsPage {
    Update-DiagResultsLayout
}

# ---------------------------------------------------------------------------
# Fakes page
# ---------------------------------------------------------------------------

function Select-FakeName {
    param([string]$Name)
    $script:SelectedFake = $Name
    foreach ($row in $script:Ui.FakeRows) {
        $t = $row.Tag
        if ($t -is [hashtable]) {
            $t.Selected = ($t.Value -eq $Name)
            $row.Invalidate()
        }
    }
    if ($script:Ui.BtnReplaceDiscord) { $script:Ui.BtnReplaceDiscord.Enabled = (-not [string]::IsNullOrEmpty($Name)) }
    if ($script:Ui.BtnReplaceGame) { $script:Ui.BtnReplaceGame.Enabled = (-not [string]::IsNullOrEmpty($Name)) }
}

function Update-FakesLayout {
    $panel = $script:Ui.FakesListPanel
    if (-not $panel) { return }
    $rows = $script:Ui.FakeRows
    if (-not $rows) { return }
    $w = [Math]::Max(120, $panel.ClientSize.Width - 2)
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $row = $rows[$i]
        if ($row -and -not $row.IsDisposed) {
            $row.Width = $w
            $row.Location = New-Object System.Drawing.Point(1, ($i * 66))
        }
    }
}

function Build-FakesPage {
    $p = New-Page -Key 'fakes'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.fakes.title -Subtitle $script:L.fakes.subtitle)

    $card = New-PageCard -Root $root -Height 128
    [void](New-Label -Parent $card -Text $script:L.fakes.currentTitle -X 20 -Y 16 -W 400 -H 24 -Size 11 -Style 'Bold')
    $btn = New-Button -Parent $card -Text $script:L.fakes.refresh -X ($card.Width - 152) -Y 12 -W 132 -H 28 -Kind 'Secondary' -Action 'fakes-refresh' -Anchor 'Top,Right'
    $btn.Font = Get-UIFont -Size 8.5 -Style 'Bold'
    [void](New-Label -Parent $card -Text $script:L.fakes.discordLabel -X 20 -Y 52 -W 300 -H 20 -Size 9 -Style 'Bold' -Color $script:C.Muted)
    $script:Ui.FakeDiscordValue = New-Label -Parent $card -Text '' -X 20 -Y 74 -W 310 -H 30 -Size 11.5 -Style 'Bold' -Color $script:C.AccentLight -AutoEllipsis $true
    [void](New-Label -Parent $card -Text $script:L.fakes.gameLabel -X 360 -Y 52 -W ($card.Width - 380) -H 20 -Size 9 -Style 'Bold' -Color $script:C.Muted -Anchor 'Top,Left,Right')
    $script:Ui.FakeGameValue = New-Label -Parent $card -Text '' -X 360 -Y 74 -W ($card.Width - 380) -H 30 -Size 11.5 -Style 'Bold' -Color $script:C.AccentLight -Anchor 'Top,Left,Right' -AutoEllipsis $true

    $card2 = New-PageCard -Root $root -Height 484
    $script:Ui.FakesCard = $card2
    [void](New-Label -Parent $card2 -Text $script:L.fakes.availableTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card2 -Text $script:L.fakes.availableHint -X 20 -Y 42 -W ($card2.Width - 40) -H 24 -Size 8.5 -Color $script:C.Muted -Anchor 'Top,Left,Right')

    $listPanel = New-Object System.Windows.Forms.Panel
    $listPanel.BackColor = $script:C.Card
    $listPanel.Location = New-Object System.Drawing.Point(20, 72)
    $listPanel.Size = New-Object System.Drawing.Size(($card2.Width - 40), 342)
    $listPanel.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $listPanel.AutoScroll = $true
    $card2.Controls.Add($listPanel)
    $script:Ui.FakesListPanel = $listPanel

    $script:Ui.BtnReplaceDiscord = New-Button -Parent $card2 -Text $script:L.fakes.replaceDiscord -X 20 -Y 426 -W 250 -H 38 -Kind 'Primary' -Action 'fakes-replace-discord'
    $script:Ui.BtnReplaceGame = New-Button -Parent $card2 -Text $script:L.fakes.replaceGame -X 282 -Y 426 -W 250 -H 38 -Kind 'Primary' -Action 'fakes-replace-game'
    $script:Ui.BtnReplaceDiscord.Enabled = $false
    $script:Ui.BtnReplaceGame.Enabled = $false
    $script:Ui.FakeRows = @()
    $card2.Add_Resize({
        param($s, $e)
        Update-FakesLayout
    })
    return $p
}

function Refresh-FakesPage {
    if (-not $script:Ui.FakesCard) { return }
    $st = Get-FakesState
    $script:Ui.FakeDiscordValue.Text = $st.Discord
    $script:Ui.FakeGameValue.Text = $st.Game
    $card = $script:Ui.FakesCard
    $listPanel = $script:Ui.FakesListPanel
    if ($script:Ui.FakeRows) {
        foreach ($row in $script:Ui.FakeRows) {
            try { $listPanel.Controls.Remove($row); $row.Dispose() } catch { }
        }
    }
    if ($script:Ui.FakeEmptyLabel) {
        try { $listPanel.Controls.Remove($script:Ui.FakeEmptyLabel); $script:Ui.FakeEmptyLabel.Dispose() } catch { }
        $script:Ui.FakeEmptyLabel = $null
    }
    $rows = @()
    $names = @($st.Files | ForEach-Object { $_.Name })
    $preselect = ''
    if ($script:SelectedFake -and ($names -contains $script:SelectedFake)) { $preselect = $script:SelectedFake }
    elseif ($names.Count -gt 0) { $preselect = $names[0] }
    $y = 0
    $willScroll = ($names.Count * 66 -gt $listPanel.Height)
    $rowW = $listPanel.Width - 2
    if ($willScroll) { $rowW -= [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth }
    $selRow = $null
    foreach ($f in $st.Files) {
        $row = New-SelectRow -Parent $listPanel -X 1 -Y $y -W $rowW -H 56 -Title $f.Name -Details ([System.IO.Path]::Combine('bin', ($f.Name + '.bin'))) -Value $f.Name -Selected ($f.Name -eq $preselect) -OnClick {
            param($rowArgs)
            Select-FakeName -Name $rowArgs.Value
        }
        if ($f.Name -eq $preselect) { $selRow = $row }
        $rows += $row
        $y += 66
    }
    $script:Ui.FakeRows = $rows
    $script:SelectedFake = $preselect
    $listPanel.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
    if ($names.Count -eq 0) {
        $lbl = New-Label -Parent $listPanel -Text $script:L.fakes.noFakes -X 12 -Y 12 -W ($listPanel.ClientSize.Width - 24) -H 24 -Size 9.5 -Color $script:C.YellowText
        $script:Ui.FakeEmptyLabel = $lbl
    }
    $hasSel = (-not [string]::IsNullOrEmpty($preselect))
    $script:Ui.BtnReplaceDiscord.Enabled = $hasSel
    $script:Ui.BtnReplaceGame.Enabled = $hasSel
    Update-FakesLayout
    try { $script:Pages['fakes'].Root.PerformLayout() } catch { }
    if ($selRow) {
        try { $listPanel.ScrollControlIntoView($selRow) } catch { }
    }
}

# ---------------------------------------------------------------------------
# Tests page
# ---------------------------------------------------------------------------

function Build-TestsPage {
    $p = New-Page -Key 'tests'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.tests.title -Subtitle $script:L.tests.subtitle)

    $card = New-PageCard -Root $root -Height 184
    [void](New-Label -Parent $card -Text $script:L.tests.descTitle -X 20 -Y 16 -W ($card.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card -Text $script:L.tests.descText -X 20 -Y 44 -W ($card.Width - 40) -H 48 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    [void](New-Button -Parent $card -Text $script:L.tests.runButton -X 20 -Y 106 -W 240 -H 40 -Kind 'Primary' -Action 'tests-run')

    $card2 = New-PageCard -Root $root -Height 176
    [void](New-Label -Parent $card2 -Text $script:L.tests.targetsTitle -X 20 -Y 16 -W ($card2.Width - 40) -H 24 -Size 11 -Style 'Bold' -Anchor 'Top,Left,Right')
    [void](New-Label -Parent $card2 -Text $script:L.tests.targetsHint -X 20 -Y 44 -W ($card2.Width - 40) -H 40 -Size 8.75 -Color $script:C.Muted -Anchor 'Top,Left,Right')
    [void](New-Button -Parent $card2 -Text $script:L.tests.openTargets -X 20 -Y 100 -W 240 -H 38 -Kind 'Secondary' -Action 'tests-targets')
    [void](New-Button -Parent $card2 -Text $script:L.tests.openResults -X 272 -Y 100 -W 260 -H 38 -Kind 'Secondary' -Action 'tests-results')
    return $p
}

function Refresh-TestsPage { }

# ---------------------------------------------------------------------------
# Log page
# ---------------------------------------------------------------------------

function Build-LogPage {
    $p = New-Page -Key 'log'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.log.title -Subtitle $script:L.log.subtitle)

    $card = New-PageCard -Root $root -Height 440
    $wrap = New-Object System.Windows.Forms.Panel
    $wrap.BackColor = $script:C.Border
    $wrap.Location = New-Object System.Drawing.Point(16, 16)
    $wrap.Size = New-Object System.Drawing.Size(($card.Width - 32), 360)
    $wrap.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $wrap.Tag = 6
    $wrap.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 6 })
    $rtb = New-Object System.Windows.Forms.RichTextBox
    $rtb.BackColor = $script:C.Input
    $rtb.ForeColor = $script:C.Text
    $rtb.Font = Get-UIFont -Size 9 -Family 'Consolas'
    $rtb.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $rtb.Location = New-Object System.Drawing.Point(1, 1)
    $rtb.Size = New-Object System.Drawing.Size(($wrap.Width - 2), ($wrap.Height - 2))
    $rtb.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $rtb.ReadOnly = $true
    $rtb.DetectUrls = $false
    $rtb.HideSelection = $false
    $rtb.ScrollBars = [System.Windows.Forms.RichTextBoxScrollBars]::Vertical
    $wrap.Controls.Add($rtb)
    $card.Controls.Add($wrap)
    Set-RoundedRegion -Control $wrap -Radius 6
    $script:Ui.LogBox = $rtb
    if ($script:LogBuffer.Length -gt 0) {
        $rtb.Text = $script:LogBuffer.ToString()
        $rtb.SelectionStart = $rtb.TextLength
        $rtb.ScrollToCaret()
    }
    [void](New-Button -Parent $card -Text $script:L.log.clear -X 16 -Y 388 -W 170 -H 34 -Kind 'Secondary' -Action 'log-clear')
    [void](New-Button -Parent $card -Text $script:L.log.copy -X 198 -Y 388 -W 170 -H 34 -Kind 'Secondary' -Action 'log-copy')
    return $p
}

function Refresh-LogPage { }

# ---------------------------------------------------------------------------
# About page
# ---------------------------------------------------------------------------

function Build-AboutPage {
    $p = New-Page -Key 'about'
    $root = $p.Root
    [void](New-PageHeader -Root $root -Title $script:L.about.title -Subtitle $script:L.about.subtitle)

    $card = New-PageCard -Root $root -Height 336
    $aboutText = ''
    try { $aboutText = ($script:L.about.text -f $script:Version, $script:Root) } catch { $aboutText = $script:L.about.text }
    [void](New-Label -Parent $card -Text $aboutText -X 20 -Y 20 -W ($card.Width - 40) -H 232 -Size 9.5 -Color $script:C.Text -Anchor 'Top,Left,Right')
    $btns = @()
    $btns += New-Button -Parent $card -Text $script:L.about.openFolder -X 20 -Y 262 -W 300 -H 36 -Kind 'Primary' -Action 'about-folder'
    $btns += New-Button -Parent $card -Text $script:L.about.openReadme -X 332 -Y 262 -W 300 -H 36 -Kind 'Secondary' -Action 'about-readme'
    $btns += New-Button -Parent $card -Text $script:L.about.openGithub -X 20 -Y 306 -W 300 -H 36 -Kind 'Secondary' -Action 'about-github'
    $btns += New-Button -Parent $card -Text $script:L.about.console -X 332 -Y 306 -W 300 -H 36 -Kind 'Secondary' -Action 'about-console'
    $script:Ui.AboutButtons = $btns
    $card.Height = 360
    $card.Add_Resize({
        param($s, $e)
        $arr = $script:Ui.AboutButtons
        if (-not $arr -or $arr.Count -lt 4) { return }
        $w = [Math]::Max(150, [int](($s.ClientSize.Width - 40 - 12) / 2))
        $arr[0].Location = New-Object System.Drawing.Point(20, 262)
        $arr[0].Size = New-Object System.Drawing.Size($w, 36)
        $arr[1].Location = New-Object System.Drawing.Point((20 + $w + 12), 262)
        $arr[1].Size = New-Object System.Drawing.Size($w, 36)
        $arr[2].Location = New-Object System.Drawing.Point(20, 306)
        $arr[2].Size = New-Object System.Drawing.Size($w, 36)
        $arr[3].Location = New-Object System.Drawing.Point((20 + $w + 12), 306)
        $arr[3].Size = New-Object System.Drawing.Size($w, 36)
    })
    return $p
}

function Refresh-AboutPage { }

# ---------------------------------------------------------------------------
# Action helpers
# ---------------------------------------------------------------------------

function Test-EngineBusy {
    if ($script:TaskProc -and -not $script:TaskProc.HasExited) {
        Add-Log ($script:L.common.wait -f $script:TaskBusyName) 'WARN'
        return $true
    }
    return $false
}

function Get-EncodedCommandArgs {
    param([string]$Code)
    $bytes = [System.Text.Encoding]::Unicode.GetBytes($Code)
    $b64 = [Convert]::ToBase64String($bytes)
    return '-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + $b64
}

function Get-BatArguments {
    param([string]$Command, [string]$BatFile = $script:Paths.ActionsBat)
    return ('/d /c ""{0}" {1}"' -f $BatFile, $Command)
}

function Get-PsScriptArguments {
    param([string]$ScriptPath, [string]$Extra = '')
    $a = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $ScriptPath
    if ($Extra) { $a = $a + ' ' + $Extra }
    return $a
}

function Open-NotepadFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        Show-InfoBox ($script:L.common.openFailed -f $Path) $script:L.common.errorTitle 'Warning'
        return
    }
    try {
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $Path) | Out-Null
        Add-Log ($script:L.log.folderOpened -f $Path) 'MUTED'
    } catch {
        Add-Log ($script:L.common.openFailed -f $Path) 'ERR'
        Show-InfoBox ($script:L.common.openFailed -f $Path) $script:L.common.errorTitle 'Warning'
    }
}

function Open-ExplorerPath {
    param([string]$Path, [switch]$SelectFile)
    try {
        if (-not (Test-Path -LiteralPath $Path)) {
            if ($SelectFile) {
                $parent = Split-Path -Parent $Path
                if ($parent -and (Test-Path -LiteralPath $parent)) { $Path = $parent } else { return }
            } else {
                New-Item -ItemType Directory -Path $Path -Force | Out-Null
            }
        }
        if ($SelectFile) {
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $Path) | Out-Null
        } else {
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $Path) | Out-Null
        }
        Add-Log ($script:L.log.folderOpened -f $Path) 'MUTED'
    } catch {
        Add-Log ($script:L.common.openFailed -f $Path) 'ERR'
        Show-InfoBox ($script:L.common.openFailed -f $Path) $script:L.common.errorTitle 'Warning'
    }
}

function Start-UpdateCheckTask {
    $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action check'
    [void](Start-BgTask -Name $script:L.autoupdate.checkButton -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'update-check' })
}

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

function Invoke-Action {
    param([string]$Action)
    if ([string]::IsNullOrWhiteSpace($Action)) { return }
    if ($Action.StartsWith('nav:')) {
        Show-Page $Action.Substring(4)
        return
    }
    try {
        switch -Regex ($Action) {
            '^service-refresh$' {
                Refresh-ServicePage
                Refresh-Dashboard
                Add-Log $script:L.log.refreshDone 'MUTED'
                break
            }
            '^service-install$' {
                if (-not (Test-MutateAllowed)) { break }
                $name = $script:SelectedStrategy
                if ([string]::IsNullOrWhiteSpace($name)) {
                    Show-InfoBox $script:L.service.noSelection $script:L.common.infoTitle 'Information'
                    break
                }
                $text = $script:L.service.installConfirmText -f $name
                if (-not (Confirm-Dialog -Text $text -Title $script:L.service.installConfirmTitle -Icon 'Warning')) { break }
                $arguments = Get-BatArguments -Command ('install_strategy "{0}"' -f $name)
                [void](Start-BgTask -Name ($script:L.service.installRunning -f $name) -FileName 'cmd.exe' -Arguments $arguments -Context @{ Kind = 'install'; Strategy = $name })
                break
            }
            '^service-start$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.service.starting -FileName 'cmd.exe' -Arguments '/d /c "net start zapret"' -Context @{ Kind = 'service-start' })
                break
            }
            '^service-stop$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.service.stopping -FileName 'cmd.exe' -Arguments '/d /c "net stop zapret"' -Context @{ Kind = 'service-stop' })
                break
            }
            '^service-restart$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.service.restarting -FileName 'cmd.exe' -Arguments '/d /c "net stop zapret & ping -n 2 127.0.0.1 >nul & net start zapret"' -Context @{ Kind = 'service-restart' })
                break
            }
            '^service-remove$' {
                if (-not (Test-MutateAllowed)) { break }
                if (-not (Confirm-Dialog -Text $script:L.service.removeConfirmText -Title $script:L.service.removeConfirmTitle -Icon 'Warning')) { break }
                [void](Start-BgTask -Name $script:L.service.removing -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'remove_services') -Context @{ Kind = 'service-remove' })
                break
            }
            '^game-reset$' {
                $script:Ui.GameTcpBox.Text = '1024-65535'
                $script:Ui.GameUdpBox.Text = '1024-65535'
                break
            }
            '^game-save$' {
                if (-not (Test-MutateAllowed)) { break }
                $tcpRaw = $script:Ui.GameTcpBox.Text.Trim()
                $udpRaw = $script:Ui.GameUdpBox.Text.Trim()
                if (-not $tcpRaw -or -not $udpRaw) {
                    Show-InfoBox $script:L.game.emptyRange $script:L.common.warn 'Warning'
                    break
                }
                $tcp = Test-GameFilterRange $tcpRaw
                if ($null -eq $tcp) {
                    Show-InfoBox ($script:L.game.invalidTcp -f $tcpRaw) $script:L.common.warn 'Warning'
                    break
                }
                $udp = Test-GameFilterRange $udpRaw
                if ($null -eq $udp) {
                    Show-InfoBox ($script:L.game.invalidUdp -f $udpRaw) $script:L.common.warn 'Warning'
                    break
                }
                Save-GameFilterFile -Mode $script:GameUiMode -Tcp $tcp -Udp $udp
                $script:Ui.GameTcpBox.Text = $tcp
                $script:Ui.GameUdpBox.Text = $udp
                Add-Log $script:L.game.saved 'OK'
                Refresh-GamePage
                Refresh-Dashboard
                Show-InfoBox $script:L.game.savedNeedsApply $script:L.common.successTitle 'Information'
                break
            }
            '^ipset-switch:(.+)$' {
                if (-not (Test-MutateAllowed)) { break }
                $target = $Matches[1]
                if (@('loaded', 'none', 'any') -notcontains $target) { break }
                $st = Get-IpSetState
                $current = $st.Mode
                if ($target -eq $current) { break }
                if ($target -eq 'loaded' -and -not $st.HasBackup) {
                    Show-InfoBox $script:L.ipset.switchNoBackup $script:L.common.warn 'Warning'
                    break
                }
                $text = $script:L.ipset.switchConfirmText -f $current, $target
                if (-not (Confirm-Dialog -Text $text -Title $script:L.ipset.switchConfirmTitle -Icon 'Question')) { break }
                $listPath = Join-Path $script:Paths.ListsDir 'ipset-all.txt'
                $backupPath = $listPath + '.backup'
                $ascii = New-Object System.Text.ASCIIEncoding
                $listsDir = $script:Paths.ListsDir
                if (-not (Test-Path -LiteralPath $listsDir)) { New-Item -ItemType Directory -Path $listsDir -Force | Out-Null }
                if ($current -eq 'loaded') {
                    if (Test-Path -LiteralPath $listPath) {
                        if (Test-Path -LiteralPath $backupPath) { Remove-Item -LiteralPath $backupPath -Force }
                        Move-Item -LiteralPath $listPath -Destination $backupPath -Force
                    }
                    if ($target -eq 'none') {
                        [System.IO.File]::WriteAllText($listPath, "203.0.113.113/32`r`n", $ascii)
                    } else {
                        [System.IO.File]::WriteAllText($listPath, '', $ascii)
                    }
                } elseif ($target -eq 'loaded') {
                    if (-not (Test-Path -LiteralPath $backupPath)) {
                        Show-InfoBox $script:L.ipset.switchNoBackup $script:L.common.warn 'Warning'
                        break
                    }
                    if (Test-Path -LiteralPath $listPath) { Remove-Item -LiteralPath $listPath -Force }
                    Move-Item -LiteralPath $backupPath -Destination $listPath -Force
                } else {
                    if ($target -eq 'none') {
                        [System.IO.File]::WriteAllText($listPath, "203.0.113.113/32`r`n", $ascii)
                    } else {
                        [System.IO.File]::WriteAllText($listPath, '', $ascii)
                    }
                }
                $msg = $script:L.ipset.switched -f $current, $target
                Add-Log $msg 'OK'
                Refresh-IpSetPage
                Refresh-Dashboard
                Show-InfoBox $msg $script:L.common.successTitle 'Information'
                break
            }
            '^ipset-update$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.ipset.updateRunning -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'ipset_update_ext') -Context @{ Kind = 'ipset-update' })
                break
            }
            '^hosts-update$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.hosts.running -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'hosts_update_ext') -Context @{ Kind = 'hosts-update' })
                break
            }
            '^update-enable$' {
                if (-not (Test-MutateAllowed)) { break }
                if (Test-EngineBusy) { break }
                try {
                    [System.IO.File]::WriteAllText($script:Paths.CheckUpdates, 'ENABLED')
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                    Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
                    break
                }
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action install-task -Quiet'
                $ok = Start-BgTask -Name $script:L.autoupdate.enableButton -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'update-enable' }
                if (-not $ok) {
                    try { Remove-Item -LiteralPath $script:Paths.CheckUpdates -Force -ErrorAction SilentlyContinue } catch { }
                }
                break
            }
            '^update-disable$' {
                if (-not (Test-MutateAllowed)) { break }
                if (Test-EngineBusy) { break }
                try {
                    if (Test-Path -LiteralPath $script:Paths.CheckUpdates) {
                        Remove-Item -LiteralPath $script:Paths.CheckUpdates -Force -ErrorAction Stop
                    }
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                    Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
                    break
                }
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action remove-task -Quiet'
                [void](Start-BgTask -Name $script:L.autoupdate.disableButton -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'update-disable' })
                break
            }
            '^update-check$' {
                Start-UpdateCheckTask
                break
            }
            '^update-install$' {
                if (-not (Test-MutateAllowed)) { break }
                if (-not (Confirm-Dialog -Text $script:L.autoupdate.installConfirmText -Title $script:L.autoupdate.installConfirmTitle -Icon 'Warning')) { break }
                $arguments = '-NoExit ' + (Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action install')
                try {
                    Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments | Out-Null
                    Add-Log $script:L.autoupdate.installStarted 'CMD'
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                    Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
                }
                break
            }
            '^update-log$' {
                if (Test-Path -LiteralPath $script:Paths.UpdateLog) {
                    Open-NotepadFile -Path $script:Paths.UpdateLog
                } else {
                    Show-InfoBox ($script:L.autoupdate.logMissing -f $script:Paths.UpdateLog) $script:L.common.infoTitle 'Information'
                }
                break
            }
            '^update-folder$' {
                Open-ExplorerPath -Path $script:Paths.DataDir
                break
            }
            '^ai-diag$' {
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra '-Action diagnostics'
                [void](Start-BgTask -Name $script:L.ai.diagRunning -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'ai-diag' })
                break
            }
            '^ai-apply$' {
                if (-not (Test-MutateAllowed)) { break }
                $key = $script:SelectedAiVariant
                if ([string]::IsNullOrWhiteSpace($key)) {
                    Show-InfoBox $script:L.ai.selectVariant $script:L.common.infoTitle 'Information'
                    break
                }
                $label = Get-AiVariantLabel $key
                $text = $script:L.ai.applyConfirmText -f $label
                if (-not (Confirm-Dialog -Text $text -Title $script:L.ai.applyConfirmTitle -Icon 'Question')) { break }
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra ('-Action apply -Key ' + $key)
                [void](Start-BgTask -Name $script:L.ai.applying -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'ai-apply'; Key = $key })
                break
            }
            '^ai-disable$' {
                if (-not (Test-MutateAllowed)) { break }
                if (-not (Confirm-Dialog -Text $script:L.ai.disableConfirmText -Title $script:L.ai.disableConfirmTitle -Icon 'Question')) { break }
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra '-Action disable'
                [void](Start-BgTask -Name $script:L.ai.disabling -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'ai-disable' })
                break
            }
            '^diag-run$' {
                $script:Ui.DiagSummary.Text = $script:L.diag.running
                $script:Ui.DiagSummary.ForeColor = $script:C.AccentLight
                try {
                    $script:Ui.Form.UseWaitCursor = $true
                    Invoke-DiagnosticsRun
                } finally {
                    $script:Ui.Form.UseWaitCursor = $false
                }
                break
            }
            '^diag-quick$' {
                Show-Page 'diagnostics'
                Invoke-Action 'diag-run'
                break
            }
            '^diag-timestamps$' {
                if (-not (Test-MutateAllowed)) { break }
                [void](Start-BgTask -Name $script:L.diag.btnEnableTimestamps -FileName 'cmd.exe' -Arguments '/d /c "netsh interface tcp set global timestamps=enabled"' -Context @{ Kind = 'diag-timestamps' })
                break
            }
            '^diag-remove-conflicts$' {
                if (-not (Test-MutateAllowed)) { break }
                if (-not (Confirm-Dialog -Text $script:L.diag.confirmRemoveText -Title $script:L.diag.confirmRemoveTitle -Icon 'Warning')) { break }
                $code = @'
$ErrorActionPreference = 'SilentlyContinue'
$names = @('GoodbyeDPI', 'discordfix_zapret', 'winws1', 'winws2', 'WinDivert', 'WinDivert14')
foreach ($n in $names) {
    $s = Get-Service -Name $n -ErrorAction SilentlyContinue
    if ($s) {
        if ($s.Status -ne 'Stopped') { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue }
        & sc.exe delete $n | Out-Null
    }
}
exit 0
'@
                $arguments = Get-EncodedCommandArgs -Code $code
                [void](Start-BgTask -Name $script:L.diag.btnRemoveConflicts -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'diag-conflicts' })
                break
            }
            '^diag-clear-discord$' {
                if (-not (Test-MutateAllowed)) { break }
                if (-not (Confirm-Dialog -Text $script:L.diag.confirmDiscordText -Title $script:L.diag.confirmDiscordTitle -Icon 'Warning')) { break }
                $code = @'
$ErrorActionPreference = 'SilentlyContinue'
$targets = @(
    @('Discord', 'Discord.exe'),
    @('discordptb', 'DiscordPTB.exe'),
    @('discordcanary', 'DiscordCanary.exe'),
    @('discorddevelopment', 'DiscordDevelopment.exe')
)
$found = $false
foreach ($t in $targets) {
    $dir = Join-Path $env:APPDATA $t[0]
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    $found = $true
    $procName = [System.IO.Path]::GetFileNameWithoutExtension($t[1])
    Get-Process -Name $procName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 600
foreach ($t in $targets) {
    $dir = Join-Path $env:APPDATA $t[0]
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($sub in @('Cache', 'Code Cache', 'GPUCache')) {
        $p = Join-Path $dir $sub
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
if (-not $found) { exit 3 }
exit 0
'@
                $arguments = Get-EncodedCommandArgs -Code $code
                [void](Start-BgTask -Name $script:L.diag.btnClearDiscord -FileName 'powershell.exe' -Arguments $arguments -Context @{ Kind = 'diag-discord' })
                break
            }
            '^fakes-refresh$' {
                Refresh-FakesPage
                Add-Log $script:L.log.refreshDone 'MUTED'
                break
            }
            '^fakes-replace-discord$' {
                Invoke-FakeReplace -Target 'ACTIVE_DISCORD_UDP.bin'
                break
            }
            '^fakes-replace-game$' {
                Invoke-FakeReplace -Target 'ACTIVE_GAME_UDP.bin'
                break
            }
            '^tests-run$' {
                if (-not (Test-Path -LiteralPath $script:Paths.TestScript)) {
                    Show-InfoBox ($script:L.common.openFailed -f $script:Paths.TestScript) $script:L.common.errorTitle 'Warning'
                    break
                }
                $arguments = Get-PsScriptArguments -ScriptPath $script:Paths.TestScript
                try {
                    Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments | Out-Null
                    Add-Log $script:L.tests.started 'OK'
                    Add-Log ($script:L.log.startedExternal -f $script:L.tests.title) 'CMD'
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                    Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
                }
                break
            }
            '^tests-targets$' {
                Open-NotepadFile -Path $script:Paths.Targets
                break
            }
            '^tests-results$' {
                Open-ExplorerPath -Path $script:Paths.TestResults
                break
            }
            '^log-clear$' {
                if ($script:Ui.LogBox) {
                    $script:Ui.LogBox.Clear()
                    [void]$script:LogBuffer.Clear()
                }
                Add-Log $script:L.log.cleared 'MUTED'
                break
            }
            '^log-copy$' {
                $text = ''
                if ($script:Ui.LogBox) { $text = $script:Ui.LogBox.Text }
                if ([string]::IsNullOrEmpty($text)) {
                    Show-InfoBox $script:L.log.empty $script:L.common.infoTitle 'Information'
                    break
                }
                try {
                    [System.Windows.Forms.Clipboard]::SetText($text)
                    Show-InfoBox $script:L.log.copied $script:L.common.infoTitle 'Information'
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                }
                break
            }
            '^about-folder$' {
                Open-ExplorerPath -Path $script:Root
                break
            }
            '^about-readme$' {
                Open-NotepadFile -Path $script:Paths.Readme
                break
            }
            '^about-github$' {
                try {
                    Start-Process -FilePath 'https://github.com/MRLAIME/Tropa' | Out-Null
                } catch {
                    Add-Log ($script:L.common.openFailed -f 'https://github.com/MRLAIME/Tropa') 'ERR'
                }
                break
            }
            '^about-console$' {
                try {
                    Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c ""{0}" admin"' -f $script:Paths.ServiceBat) | Out-Null
                    Add-Log ($script:L.log.startedExternal -f $script:L.app.consoleButton) 'CMD'
                } catch {
                    Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
                    Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
                }
                break
            }
            default {
                Add-Log ('Unknown action: ' + $Action) 'WARN'
            }
        }
    } catch {
        Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
        Show-InfoBox ($script:L.log.exception -f $_.Exception.Message) $script:L.common.errorTitle 'Error'
    }
}

function Invoke-FakeReplace {
    param([string]$Target)
    if (-not (Test-MutateAllowed)) { return }
    $sel = $script:SelectedFake
    if ([string]::IsNullOrWhiteSpace($sel)) {
        Show-InfoBox $script:L.fakes.selectFake $script:L.common.infoTitle 'Information'
        return
    }
    $source = Join-Path $script:Paths.BinDir ($sel + '.bin')
    $dest = Join-Path $script:Paths.BinDir $Target
    if (-not (Test-Path -LiteralPath $source)) {
        Show-InfoBox ($script:L.fakes.replaceFail -f $script:L.fakes.selectFake) $script:L.common.errorTitle 'Error'
        return
    }
    $text = $script:L.fakes.replaceConfirmText -f ($sel + '.bin'), $Target
    if (-not (Confirm-Dialog -Text $text -Title $script:L.fakes.replaceConfirmTitle -Icon 'Warning')) { return }
    try {
        Copy-Item -LiteralPath $source -Destination $dest -Force -ErrorAction Stop
        $msg = $script:L.fakes.replaceSuccess -f $Target, $sel
        Add-Log $msg 'OK'
        Refresh-FakesPage
        Refresh-Dashboard
        Show-InfoBox $msg $script:L.common.successTitle 'Information'
    } catch {
        $msg = $script:L.fakes.replaceFail -f $_.Exception.Message
        Add-Log $msg 'ERR'
        Show-InfoBox $msg $script:L.common.errorTitle 'Error'
    }
}

# ---------------------------------------------------------------------------
# Action completion
# ---------------------------------------------------------------------------

function Refresh-AfterAction {
    try { Refresh-Dashboard } catch { }
    try { Refresh-ServicePage } catch { }
    try { Refresh-IpSetPage } catch { }
    try { Refresh-AutoUpdatePage } catch { }
    try { Refresh-AiPage } catch { }
    $page = $script:CurrentPage
    if ($page -eq 'game') {
        try { Refresh-GamePage } catch { }
    } elseif ($page -eq 'fakes') {
        try { Refresh-FakesPage } catch { }
    } elseif ($page -eq 'diagnostics') {
        try { Update-DiagResultsLayout } catch { }
    }
}

function Complete-TaskAction {
    param([int]$Code, [string]$Output = '', [string]$ErrorText = '', $Context = $null)
    $kind = ''
    $strategy = ''
    if ($Context -is [hashtable]) {
        if ($Context.ContainsKey('Kind')) { $kind = [string]$Context.Kind }
        if ($Context.ContainsKey('Strategy')) { $strategy = [string]$Context.Strategy }
    }
    switch ($kind) {
        'install' {
            if ($Code -eq 0) {
                $msg = $script:L.service.installSuccess -f $strategy
                Add-Log $msg 'OK'
                Show-InfoBox $msg $script:L.service.installSuccessTitle 'Information'
            } else {
                Show-InfoBox ($script:L.service.installFailed -f $Code) $script:L.service.installFailedTitle 'Error'
            }
        }
        'service-start' {
            if ($Code -eq 0) { Show-InfoBox $script:L.service.startOk $script:L.common.successTitle 'Information' }
            else { Show-InfoBox ($script:L.service.startFail -f $Code) $script:L.common.errorTitle 'Error' }
        }
        'service-stop' {
            if ($Code -eq 0) { Show-InfoBox $script:L.service.stopOk $script:L.common.successTitle 'Information' }
            else { Show-InfoBox ($script:L.service.stopFail -f $Code) $script:L.common.errorTitle 'Error' }
        }
        'service-restart' {
            if ($Code -eq 0) { Show-InfoBox $script:L.service.restartOk $script:L.common.successTitle 'Information' }
            else { Show-InfoBox ($script:L.service.restartFail -f $Code) $script:L.common.errorTitle 'Error' }
        }
        'service-remove' {
            if ($Code -eq 0) {
                Add-Log $script:L.service.removeDone 'OK'
                Show-InfoBox $script:L.service.removeDone $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox ($script:L.service.removeFail -f $Code) $script:L.common.errorTitle 'Error'
            }
        }
        'update-enable' {
            if ($Code -eq 0) {
                Add-Log $script:L.autoupdate.enableSuccess 'OK'
                Show-InfoBox $script:L.autoupdate.enableSuccess $script:L.common.successTitle 'Information'
            } else {
                try { Remove-Item -LiteralPath $script:Paths.CheckUpdates -Force -ErrorAction SilentlyContinue } catch { }
                Show-InfoBox $script:L.autoupdate.enableFail $script:L.autoupdate.enableButton 'Error'
            }
        }
        'update-disable' {
            if ($Code -eq 0) {
                Add-Log $script:L.autoupdate.disableSuccess 'OK'
                Show-InfoBox $script:L.autoupdate.disableSuccess $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox ($script:L.autoupdate.disableFail -f $Code) $script:L.autoupdate.disableButton 'Warning'
            }
        }
        'update-check' {
            $status = ''
            $localVer = ''
            $latestVer = ''
            foreach ($line in ($Output -split "`r?`n")) {
                if ($line -match '^\s*Local version\s*:\s*(.+)$') { $localVer = $Matches[1].Trim() }
                elseif ($line -match '^\s*Latest version\s*:\s*(.+)$') { $latestVer = $Matches[1].Trim() }
                elseif ($line -match '^\s*Status\s*:\s*(.+)$') { $status = $Matches[1].Trim() }
            }
            $icon = 'Information'
            $level = 'OK'
            $msg = $script:L.autoupdate.checkDone -f $Code
            if ($status -match 'up to date') {
                $msg = $script:L.autoupdate.checkUpToDate -f $localVer
            } elseif ($status -match 'update available') {
                $msg = $script:L.autoupdate.checkAvailable -f $localVer, $latestVer
            } elseif ($status -match 'check failed') {
                $msg = $script:L.autoupdate.checkNoNetwork
                $icon = 'Warning'
                $level = 'WARN'
            } elseif ($Code -ne 0) {
                $msg = $script:L.autoupdate.checkFailed -f $Code
                $icon = 'Error'
                $level = 'WARN'
            }
            Add-Log $msg $level
            Show-InfoBox $msg $script:L.autoupdate.checkDoneTitle $icon
        }
        'ai-apply' {
            if ($Code -eq 0) {
                Add-Log $script:L.ai.appliedSuccess 'OK'
                Show-InfoBox $script:L.ai.appliedSuccess $script:L.ai.appliedSuccessTitle 'Information'
            } else {
                Show-InfoBox ($script:L.ai.applyFailed -f $Code) $script:L.ai.applyFailedTitle 'Error'
            }
        }
        'ai-disable' {
            if ($Code -eq 0) {
                Add-Log $script:L.ai.disabledSuccess 'OK'
                Show-InfoBox $script:L.ai.disabledSuccess $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox ($script:L.ai.disableFailed -f $Code) $script:L.ai.disableFailedTitle 'Error'
            }
        }
        'ai-diag' {
            Show-InfoBox $script:L.ai.diagDoneText $script:L.ai.diagDoneTitle 'Information'
        }
        'ipset-update' {
            if ($Code -eq 0) {
                Add-Log $script:L.ipset.updateSuccess 'OK'
                Show-InfoBox $script:L.ipset.updateSuccess $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox ($script:L.ipset.updateFail -f $Code) $script:L.common.errorTitle 'Error'
            }
        }
        'hosts-update' {
            if ($Code -eq 0) {
                Add-Log $script:L.hosts.upToDate 'OK'
                Show-InfoBox $script:L.hosts.upToDate $script:L.common.successTitle 'Information'
            } elseif ($Code -eq 2) {
                Add-Log $script:L.hosts.needsUpdate 'WARN'
                Show-InfoBox $script:L.hosts.needsUpdate $script:L.hosts.needsUpdateTitle 'Warning'
            } else {
                Show-InfoBox ($script:L.hosts.failed -f $Code) $script:L.common.errorTitle 'Error'
            }
        }
        'diag-timestamps' {
            if ($Code -eq 0) {
                Add-Log $script:L.diag.timestampsUpdated 'OK'
                Show-InfoBox $script:L.diag.timestampsUpdated $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox $script:L.diag.timestampsFailed $script:L.common.errorTitle 'Error'
            }
        }
        'diag-conflicts' {
            if ($Code -eq 0) {
                Add-Log $script:L.diag.conflictsRemoved 'OK'
                Show-InfoBox $script:L.diag.conflictsRemoved $script:L.common.successTitle 'Information'
            } else {
                Show-InfoBox ($script:L.diag.conflictsFailed -f $Code) $script:L.common.errorTitle 'Error'
            }
        }
        'diag-discord' {
            if ($Code -eq 0) {
                Add-Log $script:L.diag.discordCleared 'OK'
                Show-InfoBox $script:L.diag.discordCleared $script:L.common.successTitle 'Information'
            } elseif ($Code -eq 3) {
                Show-InfoBox $script:L.diag.discordNotFound $script:L.common.infoTitle 'Information'
            } else {
                Show-InfoBox ($script:L.diag.discordFailed -f $Code) $script:L.common.errorTitle 'Error'
            }
        }
        default { }
    }
    Refresh-AfterAction
}

# ---------------------------------------------------------------------------
# Navigation helpers
# ---------------------------------------------------------------------------

function Update-NavVisual {
    param([string]$Key)
    $item = $script:NavButtons[$Key]
    if (-not $item) { return }
    $t = $item.Panel.Tag
    if ($t -isnot [hashtable]) { return }
    $active = [bool]$t.Active
    $hover = [bool]$t.Hover -and -not $active
    $bg = $script:C.Sidebar
    $fg = $script:C.Muted
    $iconFg = $script:C.Muted
    $style = 'Regular'
    if ($active) {
        $bg = $script:C.NavActive
        $fg = $script:C.Text
        $iconFg = $script:C.AccentLight
        $style = 'Bold'
    } elseif ($hover) {
        $bg = $script:C.NavHover
        $fg = $script:C.Text
        $iconFg = $script:C.AccentLight
    }
    $item.Panel.BackColor = $bg
    $item.Icon.BackColor = $bg
    $item.Text.BackColor = $bg
    $item.Icon.ForeColor = $iconFg
    $item.Text.ForeColor = $fg
    $item.Text.Font = Get-UIFont -Size 9.5 -Style $style
    $item.Bar.Visible = $active
}

function New-NavButton {
    param(
        $Parent,
        [string]$Key,
        [string]$Text,
        [int]$IconCode,
        [int]$X = 0, [int]$Y = 0,
        [int]$W = 208, [int]$H = 36
    )
    $p = New-Object System.Windows.Forms.Panel
    $p.BackColor = $script:C.Sidebar
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.Cursor = [System.Windows.Forms.Cursors]::Hand
    $p.Tag = @{ Key = $Key; Active = $false; Hover = $false }

    $bar = New-Object System.Windows.Forms.Panel
    $bar.BackColor = $script:C.Accent
    $bar.Location = New-Object System.Drawing.Point(0, 8)
    $bar.Size = New-Object System.Drawing.Size(3, ($H - 16))
    $bar.Visible = $false

    $ico = New-Object System.Windows.Forms.Label
    $ico.AutoSize = $false
    $ico.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $ico.Font = Get-UIFont -Size 11 -Style 'Regular' -Family 'Segoe MDL2 Assets'
    $ico.ForeColor = $script:C.Muted
    $ico.BackColor = $script:C.Sidebar
    $ico.Location = New-Object System.Drawing.Point(10, 0)
    $ico.Size = New-Object System.Drawing.Size(26, $H)
    $ico.Text = [string][char]$IconCode
    $ico.Cursor = [System.Windows.Forms.Cursors]::Hand

    $txt = New-Object System.Windows.Forms.Label
    $txt.AutoSize = $false
    $txt.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $txt.Font = Get-UIFont -Size 9.5 -Style 'Regular'
    $txt.ForeColor = $script:C.Muted
    $txt.BackColor = $script:C.Sidebar
    $txt.Location = New-Object System.Drawing.Point(40, 0)
    $txt.Size = New-Object System.Drawing.Size(($W - 46), $H)
    $txt.Text = $Text
    $txt.AutoEllipsis = $true
    $txt.UseMnemonic = $false
    $txt.Cursor = [System.Windows.Forms.Cursors]::Hand

    $p.Controls.Add($bar)
    $p.Controls.Add($ico)
    $p.Controls.Add($txt)
    Set-RoundedRegion -Control $p -Radius 8
    $p.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 8 })

    $p.Add_Click({ param($s, $e) Show-Page ([string]$s.Tag.Key) })
    $ico.Add_Click({ param($s, $e) $nav = $s.Parent; Show-Page ([string]$nav.Tag.Key) })
    $txt.Add_Click({ param($s, $e) $nav = $s.Parent; Show-Page ([string]$nav.Tag.Key) })

    $p.Add_MouseEnter({ param($s, $e) $s.Tag.Hover = $true; Update-NavVisual ([string]$s.Tag.Key) })
    $p.Add_MouseLeave({ param($s, $e) $s.Tag.Hover = $false; Update-NavVisual ([string]$s.Tag.Key) })
    $ico.Add_MouseEnter({ param($s, $e) $nav = $s.Parent; $nav.Tag.Hover = $true; Update-NavVisual ([string]$nav.Tag.Key) })
    $ico.Add_MouseLeave({ param($s, $e) $nav = $s.Parent; $nav.Tag.Hover = $false; Update-NavVisual ([string]$nav.Tag.Key) })
    $txt.Add_MouseEnter({ param($s, $e) $nav = $s.Parent; $nav.Tag.Hover = $true; Update-NavVisual ([string]$nav.Tag.Key) })
    $txt.Add_MouseLeave({ param($s, $e) $nav = $s.Parent; $nav.Tag.Hover = $false; Update-NavVisual ([string]$nav.Tag.Key) })

    if ($Parent) { $Parent.Controls.Add($p) }
    $script:NavButtons[$Key] = @{ Panel = $p; Icon = $ico; Text = $txt; Bar = $bar }
    return $p
}

function Refresh-PageByKey {
    param([string]$Key)
    switch ($Key) {
        'dashboard'   { Refresh-Dashboard }
        'service'     { Refresh-ServicePage }
        'game'        { Refresh-GamePage }
        'ipset'       { Refresh-IpSetPage }
        'autoupdate'  { Refresh-AutoUpdatePage }
        'ai'          { Refresh-AiPage }
        'diagnostics' { Refresh-DiagnosticsPage }
        'fakes'       { Refresh-FakesPage }
        'tests'       { Refresh-TestsPage }
        'log'         { Refresh-LogPage }
        'about'       { Refresh-AboutPage }
    }
}

function Show-Page {
    param([string]$Key)
    if (-not $script:Pages.ContainsKey($Key)) { return }
    foreach ($k in @($script:Pages.Keys)) {
        $page = $script:Pages[$k].Page
        $page.Visible = ($k -eq $Key)
    }
    $script:CurrentPage = $Key
    foreach ($k in @($script:NavButtons.Keys)) {
        $item = $script:NavButtons[$k]
        $item.Panel.Tag.Active = ($k -eq $Key)
        Update-NavVisual $k
    }
    $pageInfo = $script:Pages[$Key]
    try {
        Update-PageRootWidth $pageInfo.Page
        $pageInfo.Root.PerformLayout()
    } catch { }
    try {
        Refresh-PageByKey $Key
    } catch {
        Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
    }
    if ($Key -eq 'log' -and $script:Ui.LogBox) {
        try {
            $script:Ui.LogBox.SelectionStart = $script:Ui.LogBox.TextLength
            $script:Ui.LogBox.ScrollToCaret()
        } catch { }
    }
}

# ---------------------------------------------------------------------------
# Main window
# ---------------------------------------------------------------------------

function Build-MainWindow {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = ($script:L.app.title + ' ' + ($script:L.app.version -f $script:Version))
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(1220, 800)
    $form.MinimumSize = New-Object System.Drawing.Size(1024, 720)
    $form.BackColor = $script:C.Bg
    $form.ForeColor = $script:C.Text
    $form.Font = Get-UIFont -Size 9.5
    $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    try { $form.DoubleBuffered = $true } catch { }
    try {
        $exe = Join-Path $script:Paths.BinDir 'winws.exe'
        if (Test-Path -LiteralPath $exe) {
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($exe)
            if ($icon) { $form.Icon = $icon }
        }
    } catch { }
    $script:Ui.Form = $form

    $main = New-Object System.Windows.Forms.Panel
    $main.Dock = [System.Windows.Forms.DockStyle]::Fill
    $main.BackColor = $script:C.Bg
    $form.Controls.Add($main)

    $sidebar = New-Object System.Windows.Forms.Panel
    $sidebar.Dock = [System.Windows.Forms.DockStyle]::Left
    $sidebar.Width = 232
    $sidebar.BackColor = $script:C.Sidebar
    $form.Controls.Add($sidebar)

    # Brand
    $logo = New-Object System.Windows.Forms.Label
    $logo.Text = 'T'
    $logo.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $logo.Font = Get-UIFont -Size 15 -Style 'Bold'
    $logo.BackColor = $script:C.Accent
    $logo.ForeColor = $script:C.White
    $logo.Location = New-Object System.Drawing.Point(20, 18)
    $logo.Size = New-Object System.Drawing.Size(36, 36)
    $logo.UseMnemonic = $false
    $logo.Add_Resize({ param($s, $e) Set-RoundedRegion -Control $s -Radius 10 })
    Set-RoundedRegion -Control $logo -Radius 10
    $sidebar.Controls.Add($logo)

    [void](New-Label -Parent $sidebar -Text $script:L.app.title -X 66 -Y 14 -W 154 -H 26 -Size 13 -Style 'Bold')
    [void](New-Label -Parent $sidebar -Text $script:L.app.tagline -X 66 -Y 38 -W 154 -H 28 -Size 7.75 -Color $script:C.Muted -AutoEllipsis $true)
    [void](New-Label -Parent $sidebar -Text ($script:L.app.version -f $script:Version) -X 66 -Y 62 -W 154 -H 16 -Size 7.75 -Color $script:C.Dim)

    # Footer (docked before nav items)
    $footer = New-Object System.Windows.Forms.Panel
    $footer.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $footer.Height = 84
    $footer.BackColor = $script:C.Sidebar
    $sep = New-Object System.Windows.Forms.Panel
    $sep.BackColor = $script:C.Border
    $sep.Location = New-Object System.Drawing.Point(16, 0)
    $sep.Size = New-Object System.Drawing.Size(200, 1)
    $footer.Controls.Add($sep)
    $script:Ui.StatusTask = New-Label -Parent $footer -Text $script:L.app.ready -X 20 -Y 14 -W 196 -H 24 -Size 8.5 -Color $script:C.Muted -AutoEllipsis $true
    $adminText = $script:L.app.admin
    if ($script:ReadOnlyPreview) { $adminText = $script:L.app.noAdmin }
    $adminLabel = New-Label -Parent $footer -Text $adminText -X 20 -Y 42 -W 196 -H 18 -Size 8 -Color $script:C.Dim -AutoEllipsis $true
    $sidebar.Controls.Add($footer)

    # Navigation
    $navDefs = @(
        @{ Type = 'section'; Text = $script:L.nav.sectionOverview },
        @{ Type = 'item'; Key = 'dashboard';   Text = $script:L.nav.dashboard;   Icon = 0xE80F },
        @{ Type = 'section'; Text = $script:L.nav.sectionSettings },
        @{ Type = 'item'; Key = 'service';     Text = $script:L.nav.service;     Icon = 0xE7E8 },
        @{ Type = 'item'; Key = 'game';        Text = $script:L.nav.game;        Icon = 0xE7FC },
        @{ Type = 'item'; Key = 'ipset';       Text = $script:L.nav.ipset;       Icon = 0xE774 },
        @{ Type = 'item'; Key = 'autoupdate';  Text = $script:L.nav.autoupdate;  Icon = 0xE895 },
        @{ Type = 'item'; Key = 'ai';          Text = $script:L.nav.ai;          Icon = 0xE945 },
        @{ Type = 'section'; Text = $script:L.nav.sectionTools },
        @{ Type = 'item'; Key = 'diagnostics'; Text = $script:L.nav.diagnostics; Icon = 0xE9D9 },
        @{ Type = 'item'; Key = 'fakes';       Text = $script:L.nav.fakes;       Icon = 0xE8AB },
        @{ Type = 'item'; Key = 'tests';       Text = $script:L.nav.tests;       Icon = 0xE73E },
        @{ Type = 'item'; Key = 'log';         Text = $script:L.nav.log;         Icon = 0xE7C3 },
        @{ Type = 'item'; Key = 'about';       Text = $script:L.nav.about;       Icon = 0xE946 }
    )
    $y = 88
    foreach ($def in $navDefs) {
        if ($def.Type -eq 'section') {
            [void](New-Label -Parent $sidebar -Text $def.Text -X 24 -Y ($y + 6) -W 180 -H 16 -Size 7.5 -Style 'Bold' -Color $script:C.Dim)
            $y += 26
        } else {
            [void](New-NavButton -Parent $sidebar -Key $def.Key -Text $def.Text -IconCode $def.Icon -X 12 -Y $y -W 208 -H 36)
            $y += 40
        }
    }

    # Pages host
    $pagesHostPanel = New-Object System.Windows.Forms.Panel
    $pagesHostPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pagesHostPanel.BackColor = $script:C.Bg
    $main.Controls.Add($pagesHostPanel)
    $script:Ui.PagesHost = $pagesHostPanel
    $script:Ui.ToolTip = New-Object System.Windows.Forms.ToolTip
    $form.PerformLayout()

    # Build all pages
    [void](Build-DashboardPage)
    [void](Build-ServicePage)
    [void](Build-GamePage)
    [void](Build-IpSetPage)
    [void](Build-AutoUpdatePage)
    [void](Build-AiPage)
    [void](Build-DiagnosticsPage)
    [void](Build-FakesPage)
    [void](Build-TestsPage)
    [void](Build-LogPage)
    [void](Build-AboutPage)

    # Background task timer
    $script:TaskTimer = New-Object System.Windows.Forms.Timer
    $script:TaskTimer.Interval = 200
    $script:TaskTimer.Add_Tick({ Update-TaskTick })

    $form.Add_Shown({
        try {
            Show-Page 'dashboard'
            Add-Log ($script:L.log.sessionStart -f $script:Version, $script:Root) 'CMD'
            if ($script:ReadOnlyPreview) { Add-Log $script:L.app.noAdmin 'WARN' }
        } catch {
            Add-Log ($script:L.log.exception -f $_.Exception.Message) 'ERR'
        }
    })

    $form.Add_FormClosing({
        param($s, $e)
        if ($script:TaskProc -and -not $script:TaskProc.HasExited) {
            $e.Cancel = $true
            Show-InfoBox $script:L.common.closeBusy $script:L.app.title 'Warning'
        }
    })

    return $form
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
try {
    $mainForm = Build-MainWindow
    [System.Windows.Forms.Application]::Run($mainForm)
} catch {
    $ex = $_.Exception
    $msg = $ex.Message
    $stack = ''
    try { $stack = [string]$_.ScriptStackTrace } catch { }
    $logPath = ''
    try {
        $logPath = Join-Path $env:TEMP 'tropa-gui-error.log'
        $body = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "`r`n" + $ex.ToString() + "`r`n" + $stack + "`r`n"
        [System.IO.File]::WriteAllText($logPath, $body, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    try {
        $text = ($script:L.log.exception -f $msg)
        if ($logPath) { $text = $text + [Environment]::NewLine + [Environment]::NewLine + $logPath }
        [System.Windows.Forms.MessageBox]::Show($text, $script:L.common.errorTitle,
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    } catch { }
    exit 1
}
exit 0

# === EOF ===
