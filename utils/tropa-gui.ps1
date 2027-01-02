<#
    Tropa local web interface server (utils\tropa-gui.ps1)

    Serves the browser UI from utils\gui on 127.0.0.1 (random port) and exposes
    a small JSON API for state queries and actions. Windows PowerShell 5.1,
    no external modules. The script is ASCII-only; all visible Russian text
    lives in utils\tropa-gui.strings.json and utils\gui\*. Files below are
    ASCII-only as well except the UTF-8 frontend assets.

    Run through tropa-gui.bat. Non-interactive helpers live in
    utils\tropa-gui-actions.bat; service.bat keeps its original terminal menu.
#>

$ErrorActionPreference = 'Stop'

$script:ErrorLog = Join-Path $env:TEMP 'tropa-gui-error.log'

function Write-GuiLog {
    param([string]$Message)
    try {
        $line = '[{0}] {1}{2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message, [Environment]::NewLine
        [System.IO.File]::AppendAllText($script:ErrorLog, $line, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

$script:Root        = Split-Path -Parent $PSScriptRoot
$script:StringsPath = Join-Path $PSScriptRoot 'tropa-gui.strings.json'
$script:GuiDir      = Join-Path $PSScriptRoot 'gui'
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
$script:MutationActions = @(
    'service.install','service.start','service.stop','service.restart','service.remove',
    'game.save','ipset.switch','ipset.update','hosts.update',
    'update.enable','update.disable','update.install',
    'ai.apply','ai.disable',
    'diag.timestamps','diag.removeConflicts','diag.clearDiscord','fakes.replace'
)

$script:ReadOnlyPreview = $false
$script:Token = ''
$script:Port = 0
$script:LastSeen = [DateTime]::UtcNow
$script:ByeAt = $null
$script:StopRequested = $false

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
            $a = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
            Start-Process -FilePath 'powershell.exe' -ArgumentList $a -Verb RunAs | Out-Null
            exit 0
        } catch {
            Write-GuiLog ('Elevation failed: ' + $_.Exception.Message)
            exit 1
        }
    }
}

# ---------------------------------------------------------------------------
# Localized helpers
# ---------------------------------------------------------------------------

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

function Get-GameFilterModeLabel {
    param([string]$Mode)
    switch ($Mode) {
        'all' { return $script:L.game.modeAll }
        'tcp' { return $script:L.game.modeTcp }
        'udp' { return $script:L.game.modeUdp }
        default { return $script:L.game.modeDisabled }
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

function Get-GuiState {
    $svc = Get-ServiceInfo
    if ($svc.Installed) {
        $svcStatusLabel = Get-ServiceStatusLabel $svc.Status
        $svcStatusKind = (Get-ServiceStatusKind $svc.Status).ToLowerInvariant()
    } else {
        $svcStatusLabel = $script:L.common.notInstalled
        $svcStatusKind = 'muted'
    }
    if ($svc.WinDivertInstalled) {
        $wdLabel = Get-ServiceStatusLabel $svc.WinDivertStatus
        $wdKind = (Get-ServiceStatusKind $svc.WinDivertStatus).ToLowerInvariant()
    } else {
        $wdLabel = $script:L.common.notInstalled
        $wdKind = 'muted'
    }
    $serviceObj = [ordered]@{
        installed = [bool]$svc.Installed
        status = [string]$svc.Status
        statusLabel = [string]$svcStatusLabel
        statusKind = [string]$svcStatusKind
        startType = [int]$svc.StartType
        startTypeLabel = [string](Get-StartTypeLabel ([int]$svc.StartType))
        strategy = [string]$svc.Strategy
        imagePath = [string]$svc.ImagePath
        winDivertInstalled = [bool]$svc.WinDivertInstalled
        winDivertStatus = [string]$svc.WinDivertStatus
        winDivertStatusLabel = [string]$wdLabel
        winDivertStatusKind = [string]$wdKind
        winwsCount = [int]$svc.WinwsCount
    }

    $strategyNames = @(Get-StrategyFiles)
    $strategies = @()
    foreach ($n in $strategyNames) {
        $strategies += [ordered]@{
            name = [string]$n
            description = [string](Get-StrategyDescription $n)
            recommended = ($n -eq $script:CanonicalStrategy)
        }
    }
    $preselected = ''
    if ($svc.Strategy -and ($strategyNames -contains [string]$svc.Strategy)) {
        $preselected = [string]$svc.Strategy
    } elseif ($strategyNames -contains $script:CanonicalStrategy) {
        $preselected = $script:CanonicalStrategy
    } elseif ($strategyNames.Count -gt 0) {
        $preselected = [string]$strategyNames[0]
    }

    $game = Get-GameFilterState
    $gameObj = [ordered]@{ mode = [string]$game.Mode; tcp = [string]$game.Tcp; udp = [string]$game.Udp }

    $ip = Get-IpSetState
    $ipsetObj = [ordered]@{
        mode = [string]$ip.Mode
        lineCount = [int]$ip.LineCount
        hasBackup = [bool]$ip.HasBackup
        backupTime = [string]$ip.BackupTime
        modified = [string]$ip.Modified
        exists = [bool]$ip.Exists
    }

    $u = Get-AutoUpdateState
    $updObj = [ordered]@{
        flag = [bool]$u.Flag
        task = [bool]$u.Task
        local = [string]$u.Local
        latest = [string]$u.Latest
        lastResult = [string]$u.LastResult
        lastResultRaw = [string]$u.LastResultRaw
        lastCheck = [string]$u.LastCheck
        backup = [string]$u.Backup
    }

    $ai = Get-AiStateDetailed
    $variants = @()
    foreach ($k in $script:AiKeys) {
        $variants += [ordered]@{
            key = [string]$k
            label = [string](Get-AiVariantLabel $k)
            details = [string](Get-AiVariantDetails $k)
        }
    }
    $aiObj = [ordered]@{
        key = [string]$ai.Key
        label = [string]$ai.Label
        hostsBlock = [bool]$ai.HostsBlock
        rules = [int]$ai.Rules
        doh = [int]$ai.Doh
        variants = $variants
    }

    $fk = Get-FakesState
    $filesArr = @()
    foreach ($f in @($fk.Files)) {
        $filesArr += [ordered]@{ name = [string]$f.Name; hash = [string]$f.Hash }
    }
    $fakesObj = [ordered]@{
        discord = [string]$fk.Discord
        game = [string]$fk.Game
        discordExists = [bool]$fk.DiscordExists
        gameExists = [bool]$fk.GameExists
        files = $filesArr
    }

    return [ordered]@{
        service = $serviceObj
        strategies = $strategies
        preselectedStrategy = $preselected
        game = $gameObj
        ipset = $ipsetObj
        autoupdate = $updObj
        ai = $aiObj
        fakes = $fakesObj
    }
}
# ---------------------------------------------------------------------------
# Process helpers
# ---------------------------------------------------------------------------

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

function Invoke-ProcessCapture {
    param(
        [string]$FileName,
        [string]$Arguments = '',
        [int]$TimeoutMs = 300000,
        [string]$WorkDir = $script:Root
    )
    $result = @{ Code = -1; Output = ''; ErrorText = ''; TimedOut = $false }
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
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $exited = $proc.WaitForExit($TimeoutMs)
        if (-not $exited) {
            $result.TimedOut = $true
            $result.Code = 124
            try { $proc.Kill() } catch { }
        } else {
            $proc.WaitForExit()
            $result.Code = [int]$proc.ExitCode
        }
        try { $result.Output = [string]$outTask.Result } catch { }
        try { $result.ErrorText = [string]$errTask.Result } catch { }
        try { $proc.Dispose() } catch { }
    } catch {
        $result.ErrorText = [string]$_.Exception.Message
        $result.Code = -1
    }
    return $result
}

function Start-DetachedProcess {
    param([string]$FileName, [string]$Arguments = '')
    try {
        if ($Arguments) {
            Start-Process -FilePath $FileName -ArgumentList $Arguments | Out-Null
        } else {
            Start-Process -FilePath $FileName | Out-Null
        }
        return ''
    } catch {
        return [string]$_.Exception.Message
    }
}

function New-ActionResult {
    param(
        [bool]$Ok = $true,
        [int]$Code = 0,
        [string]$Title = '',
        [string]$Message = '',
        [string]$Level = 'ok',
        [string]$Output = '',
        [string]$ErrorText = '',
        [bool]$Silent = $false,
        $Data = $null
    )
    return [ordered]@{
        ok = $Ok
        code = $Code
        title = $Title
        message = $Message
        level = $Level
        output = $Output
        errorText = $ErrorText
        silent = $Silent
        data = $Data
    }
}

function Get-ParamValue {
    param($Params, [string]$Name)
    if ($null -eq $Params) { return '' }
    $prop = $Params.PSObject.Properties[$Name]
    if ($prop -and $null -ne $prop.Value) { return [string]$prop.Value }
    return ''
}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------

function Invoke-DiagnosticsCheck {
    $c = $script:L.diag.checks
    $results = New-Object 'System.Collections.Generic.List[object]'

    function Add-Check {
        param([string]$Status, [string]$Title, [string]$Text)
        [void]$results.Add([ordered]@{ status = $Status; title = $Title; text = $Text })
    }

    $bfeOk = $false
    try {
        $bfe = Get-Service -Name 'BFE' -ErrorAction Stop
        $bfeOk = ($bfe.Status -eq 'Running')
    } catch { $bfeOk = $false }
    if ($bfeOk) { Add-Check 'ok' $c.bfe $c.bfeOk } else { Add-Check 'error' $c.bfe $c.bfeBad }

    $proxyOn = $false
    $proxyServer = ''
    try {
        $inet = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($inet.ProxyEnable -eq 1) {
            $proxyOn = $true
            if ($null -ne $inet.ProxyServer) { $proxyServer = [string]$inet.ProxyServer }
        }
    } catch { }
    if ($proxyOn) { Add-Check 'warn' $c.proxy ($c.proxyWarn -f $proxyServer) } else { Add-Check 'ok' $c.proxy $c.proxyOk }

    $tsOk = $false
    try {
        $tsOut = (& netsh interface tcp show global 2>$null | Out-String)
        $tsLine = @(($tsOut -split "`r?`n") | Where-Object { $_ -match '(?i)timestamps' } | Select-Object -First 1)
        if ($tsLine.Count -gt 0) {
            $tsOk = ($tsLine[0] -match '(?i)enabled')
        }
    } catch { }
    if ($tsOk) { Add-Check 'ok' $c.timestamps $c.timestampsOk } else { Add-Check 'warn' $c.timestamps $c.timestampsWarn }

    $adg = @(Get-Process -Name 'AdguardSvc' -ErrorAction SilentlyContinue)
    if ($adg.Count -gt 0) { Add-Check 'error' $c.adguard $c.adguardBad } else { Add-Check 'ok' $c.adguard $c.adguardOk }

    $allServices = @()
    try { $allServices = @(Get-Service -ErrorAction SilentlyContinue) } catch { }

    $killerFound = @($allServices | Where-Object { $_.Name -match '(?i)killer' -or $_.DisplayName -match '(?i)killer' })
    if ($killerFound.Count -gt 0) { Add-Check 'error' $c.killer $c.killerBad } else { Add-Check 'ok' $c.killer $c.killerOk }

    $intelFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        ($hay -match '(?i)intel') -and ($hay -match '(?i)connectivity') -and ($hay -match '(?i)network')
    })
    if ($intelFound.Count -gt 0) { Add-Check 'error' $c.intel $c.intelBad } else { Add-Check 'ok' $c.intel $c.intelOk }

    $cpFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        ($hay -match '(?i)TracSrvWrapper') -or ($hay -match '(?i)EPWD')
    })
    if ($cpFound.Count -gt 0) { Add-Check 'error' $c.checkpoint $c.checkpointBad } else { Add-Check 'ok' $c.checkpoint $c.checkpointOk }

    $sbFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        $hay -match '(?i)smartbyte'
    })
    if ($sbFound.Count -gt 0) { Add-Check 'error' $c.smartbyte $c.smartbyteBad } else { Add-Check 'ok' $c.smartbyte $c.smartbyteOk }

    if ($script:Root -match '[\u0400-\u04FF]') { Add-Check 'warn' $c.cyrillic $c.cyrillicWarn } else { Add-Check 'ok' $c.cyrillic $c.cyrillicOk }

    $inOneDrive = $false
    if ($env:OneDrive) {
        try {
            $od = $env:OneDrive.TrimEnd('\') + '\'
            if ($script:Root.StartsWith($od, [System.StringComparison]::OrdinalIgnoreCase)) { $inOneDrive = $true }
        } catch { }
    }
    if ($inOneDrive) { Add-Check 'warn' $c.onedrive $c.onedriveWarn } else { Add-Check 'ok' $c.onedrive $c.onedriveOk }

    $sysOk = $false
    try { $sysOk = (@(Get-ChildItem -LiteralPath $script:Paths.BinDir -Filter '*.sys' -ErrorAction SilentlyContinue).Count -gt 0) } catch { $sysOk = $false }
    if ($sysOk) { Add-Check 'ok' $c.windivertSys $c.windivertOk } else { Add-Check 'error' $c.windivertSys $c.windivertBad }

    $vpnFound = @($allServices | Where-Object {
        $hay = ('{0} {1}' -f $_.Name, $_.DisplayName)
        $hay -match '(?i)\bVPN\b' -or $hay -match '(?i)HappService'
    })
    if ($vpnFound.Count -gt 0) {
        $names = (@($vpnFound | Select-Object -First 5 | ForEach-Object { $_.Name })) -join ', '
        Add-Check 'warn' $c.vpn ($c.vpnWarn -f $names)
    } else {
        Add-Check 'ok' $c.vpn $c.vpnOk
    }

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
    if ($dohFound) { Add-Check 'ok' $c.secureDns $c.secureDnsOk } else { Add-Check 'warn' $c.secureDns $c.secureDnsWarn }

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
    if ($ytFound) { Add-Check 'warn' $c.hostsYoutube $c.hostsYoutubeWarn } else { Add-Check 'ok' $c.hostsYoutube $c.hostsOk }

    $winwsCount = 0
    try { $winwsCount = @(Get-Process -Name 'winws' -ErrorAction SilentlyContinue).Count } catch { $winwsCount = 0 }
    if ($winwsCount -gt 0) { Add-Check 'info' $c.winws ($c.winwsRunning -f $winwsCount) } else { Add-Check 'info' $c.winws $c.winwsStopped }

    $wdActive = $false
    try {
        $wdSvc = Get-Service -Name 'WinDivert' -ErrorAction SilentlyContinue
        if ($wdSvc -and $wdSvc.Status -in @('Running', 'StopPending')) { $wdActive = $true }
    } catch { }
    if ($winwsCount -eq 0 -and $wdActive) { Add-Check 'error' $c.windivertConflict $c.windivertConflictBad } else { Add-Check 'ok' $c.windivertConflict $c.windivertConflictOk }

    $conflicts = @()
    foreach ($n in $script:ConflictServices) {
        try {
            $s = Get-Service -Name $n -ErrorAction Stop
            if ($s) { $conflicts += $n }
        } catch { }
    }
    if ($conflicts.Count -gt 0) { Add-Check 'error' $c.conflictServices ($c.conflictServicesBad -f ($conflicts -join ', ')) } else { Add-Check 'ok' $c.conflictServices $c.conflictServicesOk }

    $zapSvc = $null
    try { $zapSvc = Get-Service -Name 'zapret' -ErrorAction SilentlyContinue } catch { }
    if ($zapSvc) {
        if ($zapSvc.Status -eq 'Running') { Add-Check 'ok' $c.serviceZapret $c.serviceZapretRunning } else { Add-Check 'warn' $c.serviceZapret $c.serviceZapretStopped }
    } else {
        Add-Check 'warn' $c.serviceZapret $c.serviceZapretAbsent
    }

    return $results.ToArray()
}
# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

function Invoke-ApiAction {
    param([string]$Action, $Params)
    if ([string]::IsNullOrWhiteSpace($Action)) {
        return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.warn -Message $script:L.web.badRequest)
    }
    if ($script:MutationActions -contains $Action) {
        if ($script:ReadOnlyPreview) {
            return (New-ActionResult -Ok $false -Code 403 -Level 'error' -Title $script:L.common.noAdminTitle -Message $script:L.common.noAdminText)
        }
    }
    try {
        switch ($Action) {
            'service.install' {
                $name = Get-ParamValue $Params 'strategy'
                $available = @(Get-StrategyFiles)
                if ([string]::IsNullOrWhiteSpace($name) -or ($available -notcontains $name)) {
                    return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.warn -Message $script:L.service.noSelection)
                }
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command ('install_strategy "{0}"' -f $name)) -TimeoutMs 300000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.service.installSuccessTitle -Message ($script:L.service.installSuccess -f $name) -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.service.installFailedTitle -Message ($script:L.service.installFailed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'service.start' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments '/d /c "net start zapret"' -TimeoutMs 60000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.service.startOk -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.service.startFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'service.stop' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments '/d /c "net stop zapret"' -TimeoutMs 60000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.service.stopOk -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.service.stopFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'service.restart' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments '/d /c "net stop zapret & ping -n 2 127.0.0.1 >nul & net start zapret"' -TimeoutMs 90000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.service.restartOk -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.service.restartFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'service.remove' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'remove_services') -TimeoutMs 120000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.service.removeDone -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.service.removeFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'game.save' {
                $mode = (Get-ParamValue $Params 'mode').ToLowerInvariant()
                $tcpRaw = (Get-ParamValue $Params 'tcp').Trim()
                $udpRaw = (Get-ParamValue $Params 'udp').Trim()
                if (@('disabled', 'all', 'tcp', 'udp') -notcontains $mode) {
                    return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.warn -Message $script:L.web.badRequest)
                }
                if (-not $tcpRaw -or -not $udpRaw) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.warn -Message $script:L.game.emptyRange)
                }
                $tcp = Test-GameFilterRange $tcpRaw
                if ($null -eq $tcp) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.warn -Message ($script:L.game.invalidTcp -f $tcpRaw))
                }
                $udp = Test-GameFilterRange $udpRaw
                if ($null -eq $udp) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.warn -Message ($script:L.game.invalidUdp -f $udpRaw))
                }
                Save-GameFilterFile -Mode $mode -Tcp $tcp -Udp $udp
                $msg = $script:L.game.saved + [Environment]::NewLine + $script:L.game.savedNeedsApply
                $data = [ordered]@{ game = [ordered]@{ mode = $mode; tcp = $tcp; udp = $udp } }
                return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $msg -Data $data)
            }
            'ipset.switch' {
                $target = (Get-ParamValue $Params 'target').ToLowerInvariant()
                if (@('loaded', 'none', 'any') -notcontains $target) {
                    return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.warn -Message $script:L.web.badRequest)
                }
                $st = Get-IpSetState
                $current = [string]$st.Mode
                if ($target -eq $current) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Title '' -Message '' -Silent $true)
                }
                if ($target -eq 'loaded' -and -not $st.HasBackup) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.warn -Message $script:L.ipset.switchNoBackup)
                }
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
                        return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.warn -Message $script:L.ipset.switchNoBackup)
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
                return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $msg)
            }
            'ipset.update' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'ipset_update_ext') -TimeoutMs 180000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.ipset.updateSuccess -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.ipset.updateFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'hosts.update' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments (Get-BatArguments -Command 'hosts_update_ext') -TimeoutMs 180000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.hosts.upToDate -Output $r.Output -ErrorText $r.ErrorText)
                }
                if ($r.Code -eq 2) {
                    return (New-ActionResult -Ok $true -Code 2 -Level 'warn' -Title $script:L.hosts.needsUpdateTitle -Message $script:L.hosts.needsUpdate -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.hosts.failed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'update.enable' {
                try {
                    [System.IO.File]::WriteAllText($script:Paths.CheckUpdates, 'ENABLED')
                } catch {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.log.exception -f $_.Exception.Message))
                }
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action install-task -Quiet') -TimeoutMs 120000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.autoupdate.enableSuccess -Output $r.Output -ErrorText $r.ErrorText)
                }
                try { Remove-Item -LiteralPath $script:Paths.CheckUpdates -Force -ErrorAction SilentlyContinue } catch { }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.autoupdate.enableButton -Message $script:L.autoupdate.enableFail -Output $r.Output -ErrorText $r.ErrorText)
            }
            'update.disable' {
                try {
                    if (Test-Path -LiteralPath $script:Paths.CheckUpdates) {
                        Remove-Item -LiteralPath $script:Paths.CheckUpdates -Force -ErrorAction Stop
                    }
                } catch {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.log.exception -f $_.Exception.Message))
                }
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action remove-task -Quiet') -TimeoutMs 120000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.autoupdate.disableSuccess -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'warn' -Title $script:L.autoupdate.disableButton -Message ($script:L.autoupdate.disableFail -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'update.check' {
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action check') -TimeoutMs 120000
                $status = ''
                $localVer = ''
                $latestVer = ''
                foreach ($line in ($r.Output -split "`r?`n")) {
                    if ($line -match '^\s*Local version\s*:\s*(.+)$') { $localVer = $Matches[1].Trim() }
                    elseif ($line -match '^\s*Latest version\s*:\s*(.+)$') { $latestVer = $Matches[1].Trim() }
                    elseif ($line -match '^\s*Status\s*:\s*(.+)$') { $status = $Matches[1].Trim() }
                }
                $level = 'ok'
                $msg = $script:L.autoupdate.checkDone -f $r.Code
                $ok = ($r.Code -eq 0)
                if ($status -match 'up to date') {
                    $msg = $script:L.autoupdate.checkUpToDate -f $localVer
                } elseif ($status -match 'update available') {
                    $msg = $script:L.autoupdate.checkAvailable -f $localVer, $latestVer
                } elseif ($status -match 'check failed') {
                    $msg = $script:L.autoupdate.checkNoNetwork
                    $level = 'warn'
                    $ok = $false
                } elseif ($r.Code -ne 0) {
                    $msg = $script:L.autoupdate.checkFailed -f $r.Code
                    $level = 'warn'
                }
                return (New-ActionResult -Ok $ok -Code $r.Code -Level $level -Title $script:L.autoupdate.checkDoneTitle -Message $msg -Output $r.Output -ErrorText $r.ErrorText)
            }
            'update.install' {
                $arguments = '-NoExit ' + (Get-PsScriptArguments -ScriptPath $script:Paths.AutoScript -Extra '-Action install')
                $err = Start-DetachedProcess -FileName 'powershell.exe' -Arguments $arguments
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.log.exception -f $err))
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.autoupdate.installStarted)
            }
            'update.openLog' {
                if (-not (Test-Path -LiteralPath $script:Paths.UpdateLog)) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Title $script:L.common.infoTitle -Message ($script:L.autoupdate.logMissing -f $script:Paths.UpdateLog))
                }
                $err = Start-DetachedProcess -FileName 'notepad.exe' -Arguments ('"{0}"' -f $script:Paths.UpdateLog)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.UpdateLog) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Paths.UpdateLog) -Silent $true)
            }
            'update.openFolder' {
                try {
                    if (-not (Test-Path -LiteralPath $script:Paths.DataDir)) { New-Item -ItemType Directory -Path $script:Paths.DataDir -Force | Out-Null }
                } catch { }
                $err = Start-DetachedProcess -FileName 'explorer.exe' -Arguments ('"{0}"' -f $script:Paths.DataDir)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.DataDir) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Paths.DataDir) -Silent $true)
            }
            'ai.apply' {
                $key = Get-ParamValue $Params 'key'
                if (-not $key -or ($script:AiKeys -notcontains $key)) {
                    return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.infoTitle -Message $script:L.ai.selectVariant)
                }
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra ('-Action apply -Key ' + $key)) -TimeoutMs 300000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.ai.appliedSuccessTitle -Message $script:L.ai.appliedSuccess -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.ai.applyFailedTitle -Message ($script:L.ai.applyFailed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'ai.disable' {
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra '-Action disable') -TimeoutMs 300000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.ai.disabledSuccess -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.ai.disableFailedTitle -Message ($script:L.ai.disableFailed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'ai.diag' {
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.AiScript -Extra '-Action diagnostics') -TimeoutMs 120000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.ai.diagDoneTitle -Message $script:L.ai.diagDoneText -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.ai.diagDoneTitle -Message ($script:L.log.exception -f ('exit code ' + $r.Code)) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'diag.run' {
                $list = @(Invoke-DiagnosticsCheck)
                $okCount = 0
                $warnCount = 0
                $errCount = 0
                $infoCount = 0
                foreach ($item in $list) {
                    switch ([string]$item.status) {
                        'ok'    { $okCount++ }
                        'warn'  { $warnCount++ }
                        'error' { $errCount++ }
                        default { $infoCount++ }
                    }
                }
                $summary = $script:L.diag.summary -f $okCount, $warnCount, $errCount
                $data = [ordered]@{
                    results = $list
                    summary = $summary
                    counts = [ordered]@{ ok = $okCount; warn = $warnCount; error = $errCount; info = $infoCount }
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message $summary -Silent $true -Data $data)
            }
            'diag.timestamps' {
                $r = Invoke-ProcessCapture -FileName 'cmd.exe' -Arguments '/d /c "netsh interface tcp set global timestamps=enabled"' -TimeoutMs 30000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.diag.timestampsUpdated -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message $script:L.diag.timestampsFailed -Output $r.Output -ErrorText $r.ErrorText)
            }
            'diag.removeConflicts' {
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
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-EncodedCommandArgs -Code $code) -TimeoutMs 60000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.diag.conflictsRemoved -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.diag.conflictsFailed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'diag.clearDiscord' {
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
                $r = Invoke-ProcessCapture -FileName 'powershell.exe' -Arguments (Get-EncodedCommandArgs -Code $code) -TimeoutMs 60000
                if ($r.Code -eq 0) {
                    return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $script:L.diag.discordCleared -Output $r.Output -ErrorText $r.ErrorText)
                }
                if ($r.Code -eq 3) {
                    return (New-ActionResult -Ok $true -Code 3 -Level 'info' -Title $script:L.common.infoTitle -Message $script:L.diag.discordNotFound -Output $r.Output -ErrorText $r.ErrorText)
                }
                return (New-ActionResult -Ok $false -Code $r.Code -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.diag.discordFailed -f $r.Code) -Output $r.Output -ErrorText $r.ErrorText)
            }
            'fakes.replace' {
                $target = Get-ParamValue $Params 'target'
                $source = Get-ParamValue $Params 'source'
                if (@('ACTIVE_DISCORD_UDP.bin', 'ACTIVE_GAME_UDP.bin') -notcontains $target) {
                    return (New-ActionResult -Ok $false -Code 400 -Level 'warn' -Title $script:L.common.warn -Message $script:L.web.badRequest)
                }
                $fakeState = Get-FakesState
                $names = @($fakeState.Files | ForEach-Object { [string]$_.Name })
                if (-not $source -or ($names -notcontains $source)) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'warn' -Title $script:L.common.infoTitle -Message $script:L.fakes.selectFake)
                }
                $srcPath = Join-Path $script:Paths.BinDir ($source + '.bin')
                $dstPath = Join-Path $script:Paths.BinDir $target
                if (-not (Test-Path -LiteralPath $srcPath)) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.fakes.replaceFail -f $script:L.fakes.selectFake))
                }
                try {
                    Copy-Item -LiteralPath $srcPath -Destination $dstPath -Force -ErrorAction Stop
                } catch {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.fakes.replaceFail -f $_.Exception.Message))
                }
                $msg = $script:L.fakes.replaceSuccess -f $target, $source
                return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title $script:L.common.successTitle -Message $msg)
            }
            'tests.run' {
                if (-not (Test-Path -LiteralPath $script:Paths.TestScript)) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.TestScript))
                }
                $err = Start-DetachedProcess -FileName 'powershell.exe' -Arguments (Get-PsScriptArguments -ScriptPath $script:Paths.TestScript)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.log.exception -f $err))
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'ok' -Title '' -Message $script:L.tests.started)
            }
            'tests.openTargets' {
                if (-not (Test-Path -LiteralPath $script:Paths.Targets)) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.Targets))
                }
                $err = Start-DetachedProcess -FileName 'notepad.exe' -Arguments ('"{0}"' -f $script:Paths.Targets)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.Targets) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Paths.Targets) -Silent $true)
            }
            'tests.openResults' {
                try {
                    if (-not (Test-Path -LiteralPath $script:Paths.TestResults)) { New-Item -ItemType Directory -Path $script:Paths.TestResults -Force | Out-Null }
                } catch { }
                $err = Start-DetachedProcess -FileName 'explorer.exe' -Arguments ('"{0}"' -f $script:Paths.TestResults)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.TestResults) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Paths.TestResults) -Silent $true)
            }
            'about.openFolder' {
                $err = Start-DetachedProcess -FileName 'explorer.exe' -Arguments ('"{0}"' -f $script:Root)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Root) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Root) -Silent $true)
            }
            'about.openReadme' {
                if (-not (Test-Path -LiteralPath $script:Paths.Readme)) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.Readme))
                }
                $err = Start-DetachedProcess -FileName 'notepad.exe' -Arguments ('"{0}"' -f $script:Paths.Readme)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $script:Paths.Readme) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.folderOpened -f $script:Paths.Readme) -Silent $true)
            }
            'about.openGithub' {
                $url = 'https://github.com/MRLAIME/Tropa'
                $err = Start-DetachedProcess -FileName $url
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.common.openFailed -f $url) -ErrorText $err)
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.startedExternal -f $url) -Silent $true)
            }
            'about.console' {
                $err = Start-DetachedProcess -FileName 'cmd.exe' -Arguments ('/c ""{0}" admin"' -f $script:Paths.ServiceBat)
                if ($err) {
                    return (New-ActionResult -Ok $false -Code 1 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.log.exception -f $err))
                }
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message ($script:L.log.startedExternal -f $script:L.app.consoleButton) -Silent $true)
            }
            'app.shutdown' {
                $script:StopRequested = $true
                return (New-ActionResult -Ok $true -Code 0 -Level 'info' -Message $script:L.web.serverStopped -Silent $true)
            }
            default {
                return (New-ActionResult -Ok $false -Code 404 -Level 'warn' -Title $script:L.common.warn -Message ($script:L.web.unknownAction -f $Action))
            }
        }
    } catch {
        Write-GuiLog ('Action failed [' + $Action + ']: ' + $_.Exception.Message)
        return (New-ActionResult -Ok $false -Code 500 -Level 'error' -Title $script:L.common.errorTitle -Message ($script:L.web.serverError -f $_.Exception.Message))
    }
}
# ---------------------------------------------------------------------------
# HTTP helpers
# ---------------------------------------------------------------------------

function New-SessionToken {
    $bytes = New-Object 'byte[]' 32
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    return ([BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
}

function Read-HttpRequest {
    param($Stream)
    $buffer = New-Object System.IO.MemoryStream
    $chunk = New-Object 'byte[]' 4096
    $headerEnd = -1
    $all = $null
    while ($true) {
        $n = 0
        try { $n = $Stream.Read($chunk, 0, $chunk.Length) } catch { return $null }
        if ($n -le 0) { break }
        $buffer.Write($chunk, 0, $n)
        $all = $buffer.ToArray()
        for ($i = 0; $i -le ($all.Length - 4); $i++) {
            if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) {
                $headerEnd = $i
                break
            }
        }
        if ($headerEnd -ge 0) { break }
        if ($all.Length -gt 65536) { return $null }
    }
    if ($headerEnd -lt 0) { return $null }

    $headerText = [System.Text.Encoding]::ASCII.GetString($all, 0, $headerEnd)
    $lines = $headerText -split "`r`n"
    if ($lines.Count -lt 1) { return $null }
    $reqParts = $lines[0] -split ' '
    if ($reqParts.Count -lt 2) { return $null }
    $method = $reqParts[0].ToUpperInvariant()
    $target = $reqParts[1]
    $path = $target
    $query = ''
    $qIdx = $target.IndexOf('?')
    if ($qIdx -ge 0) {
        $path = $target.Substring(0, $qIdx)
        $query = $target.Substring($qIdx + 1)
    }
    if (-not $path) { $path = '/' }

    $headers = @{}
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $ln = $lines[$i]
        $idx = $ln.IndexOf(':')
        if ($idx -gt 0) {
            $k = $ln.Substring(0, $idx).Trim().ToLowerInvariant()
            $v = $ln.Substring($idx + 1).Trim()
            $headers[$k] = $v
        }
    }

    $contentLength = 0
    if ($headers.ContainsKey('content-length')) {
        [void][int]::TryParse([string]$headers['content-length'], [ref]$contentLength)
    }
    if ($contentLength -lt 0) { $contentLength = 0 }
    if ($contentLength -gt 131072) {
        return @{ Method = $method; Path = $path; Query = $query; Headers = $headers; Body = ''; TooLarge = $true }
    }

    $bodyOffset = $headerEnd + 4
    $bodyStream = New-Object System.IO.MemoryStream
    $prefixLen = $all.Length - $bodyOffset
    if ($prefixLen -gt 0) { $bodyStream.Write($all, $bodyOffset, $prefixLen) }
    while ($bodyStream.Length -lt $contentLength) {
        $need = [int]($contentLength - $bodyStream.Length)
        $tmp = New-Object 'byte[]' ([Math]::Min(8192, $need))
        $n = 0
        try { $n = $Stream.Read($tmp, 0, $tmp.Length) } catch { break }
        if ($n -le 0) { break }
        $bodyStream.Write($tmp, 0, $n)
    }
    $bodyText = ''
    if ($contentLength -gt 0) {
        $bodyBytes = $bodyStream.ToArray()
        $take = [Math]::Min($bodyBytes.Length, $contentLength)
        if ($take -gt 0) { $bodyText = [System.Text.Encoding]::UTF8.GetString($bodyBytes, 0, $take) }
    }
    $bodyStream.Dispose()

    return @{ Method = $method; Path = $path; Query = $query; Headers = $headers; Body = $bodyText; TooLarge = $false }
}

function Send-HttpResponse {
    param(
        $Stream,
        [int]$Status,
        [string]$ContentType,
        [byte[]]$Body,
        [hashtable]$ExtraHeaders = @{}
    )
    if ($null -eq $Body) { $Body = New-Object 'byte[]' 0 }
    $reason = 'OK'
    switch ($Status) {
        200 { $reason = 'OK' }
        204 { $reason = 'No Content' }
        400 { $reason = 'Bad Request' }
        403 { $reason = 'Forbidden' }
        404 { $reason = 'Not Found' }
        405 { $reason = 'Method Not Allowed' }
        413 { $reason = 'Payload Too Large' }
        500 { $reason = 'Internal Server Error' }
        default { $reason = 'Status' }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append(('HTTP/1.1 {0} {1}{2}' -f $Status, $reason, "`r`n"))
    [void]$sb.Append(('Content-Type: {0}{1}' -f $ContentType, "`r`n"))
    [void]$sb.Append(('Content-Length: {0}{1}' -f $Body.Length, "`r`n"))
    [void]$sb.Append("Connection: close`r`n")
    [void]$sb.Append("Cache-Control: no-store`r`n")
    [void]$sb.Append("X-Content-Type-Options: nosniff`r`n")
    [void]$sb.Append("Referrer-Policy: no-referrer`r`n")
    [void]$sb.Append("X-Frame-Options: DENY`r`n")
    foreach ($k in $ExtraHeaders.Keys) {
        [void]$sb.Append(('{0}: {1}{2}' -f $k, $ExtraHeaders[$k], "`r`n"))
    }
    [void]$sb.Append("`r`n")
    try {
        $headBytes = [System.Text.Encoding]::ASCII.GetBytes($sb.ToString())
        $Stream.Write($headBytes, 0, $headBytes.Length)
        if ($Body.Length -gt 0) { $Stream.Write($Body, 0, $Body.Length) }
        $Stream.Flush()
    } catch { }
}

function Send-JsonResponse {
    param($Stream, $Object, [int]$Status = 200)
    $json = ConvertTo-Json -InputObject $Object -Depth 10 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-HttpResponse -Stream $Stream -Status $Status -ContentType 'application/json; charset=utf-8' -Body $bytes
}

function Get-StaticFileInfo {
    param([string]$Path)
    switch ($Path) {
        '/'             { return @{ File = 'index.html'; Type = 'text/html; charset=utf-8'; Template = $true } }
        '/index.html'   { return @{ File = 'index.html'; Type = 'text/html; charset=utf-8'; Template = $true } }
        '/app.css'      { return @{ File = 'app.css'; Type = 'text/css; charset=utf-8'; Template = $false } }
        '/app.js'       { return @{ File = 'app.js'; Type = 'application/javascript; charset=utf-8'; Template = $false } }
        '/pages.js'     { return @{ File = 'pages.js'; Type = 'application/javascript; charset=utf-8'; Template = $false } }
        '/pages-tools.js' { return @{ File = 'pages-tools.js'; Type = 'application/javascript; charset=utf-8'; Template = $false } }
        '/favicon.svg'  { return @{ File = 'favicon.svg'; Type = 'image/svg+xml'; Template = $false } }
        default         { return $null }
    }
}

function Send-StaticFile {
    param($Stream, [string]$Path)
    $info = Get-StaticFileInfo $Path
    if ($null -eq $info) {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes('Not found')
        Send-HttpResponse -Stream $Stream -Status 404 -ContentType 'text/plain; charset=utf-8' -Body $bytes
        return
    }
    $fullPath = Join-Path $script:GuiDir $info.File
    if (-not (Test-Path -LiteralPath $fullPath)) {
        Write-GuiLog ('Missing GUI asset: ' + $fullPath)
        $bytes = [System.Text.Encoding]::UTF8.GetBytes('GUI asset not found: ' + $info.File)
        Send-HttpResponse -Stream $Stream -Status 404 -ContentType 'text/plain; charset=utf-8' -Body $bytes
        return
    }
    try {
        if ($info.Template) {
            $text = [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
            $text = $text.Replace('{{TROPA_TOKEN}}', $script:Token)
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
        } else {
            $bytes = [System.IO.File]::ReadAllBytes($fullPath)
        }
        $csp = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
        Send-HttpResponse -Stream $Stream -Status 200 -ContentType $info.Type -Body $bytes -ExtraHeaders @{ 'Content-Security-Policy' = $csp }
    } catch {
        Write-GuiLog ('Static file error [' + $info.File + ']: ' + $_.Exception.Message)
        $bytes = [System.Text.Encoding]::UTF8.GetBytes('Internal error')
        Send-HttpResponse -Stream $Stream -Status 500 -ContentType 'text/plain; charset=utf-8' -Body $bytes
    }
}
function Handle-Client {
    param($Client)
    $stream = $null
    try {
        $Client.ReceiveTimeout = 8000
        $Client.SendTimeout = 15000
        $stream = $Client.GetStream()
        $req = Read-HttpRequest -Stream $stream
        if ($null -eq $req) { return }
        if ($req.TooLarge) {
            Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 413; message = 'Payload too large' } -Status 413
            return
        }
        $hostHeader = ''
        if ($req.Headers.ContainsKey('host')) { $hostHeader = [string]$req.Headers['host'] }
        $allowedHosts = @(('127.0.0.1:{0}' -f $script:Port), ('localhost:{0}' -f $script:Port))
        if ($allowedHosts -notcontains $hostHeader.ToLowerInvariant()) {
            Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 403; message = 'Forbidden' } -Status 403
            return
        }

        $path = [string]$req.Path
        $method = [string]$req.Method

        if ($path -eq '/api' -or $path.StartsWith('/api/')) {
            $token = ''
            if ($req.Headers.ContainsKey('x-tropa-token')) { $token = [string]$req.Headers['x-tropa-token'] }
            if ($token -ne $script:Token) {
                Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 403; message = 'Forbidden' } -Status 403
                return
            }
            if ($method -eq 'POST') {
                $origin = ''
                if ($req.Headers.ContainsKey('origin')) { $origin = [string]$req.Headers['origin'] }
                if ($origin) {
                    $allowedOrigins = @(('http://127.0.0.1:{0}' -f $script:Port), ('http://localhost:{0}' -f $script:Port))
                    if ($allowedOrigins -notcontains $origin.ToLowerInvariant()) {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 403; message = 'Forbidden' } -Status 403
                        return
                    }
                }
            }
            if ($path -eq '/api/bye') {
                if ($method -ne 'POST') {
                    Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                    return
                }
                $script:ByeAt = [DateTime]::UtcNow
                Send-JsonResponse -Stream $stream -Object @{ ok = $true } -Status 200
                return
            }

            $script:LastSeen = [DateTime]::UtcNow
            $script:ByeAt = $null

            switch ($path) {
                '/api/strings' {
                    if ($method -ne 'GET') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    $rawText = [System.IO.File]::ReadAllText($script:StringsPath, [System.Text.Encoding]::UTF8)
                    $rawBytes = [System.Text.Encoding]::UTF8.GetBytes($rawText)
                    Send-HttpResponse -Stream $stream -Status 200 -ContentType 'application/json; charset=utf-8' -Body $rawBytes
                    return
                }
                '/api/bootstrap' {
                    if ($method -ne 'GET') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    $boot = [ordered]@{
                        version = $script:Version
                        root = $script:Root
                        isAdmin = (-not $script:ReadOnlyPreview)
                        readOnly = $script:ReadOnlyPreview
                    }
                    Send-JsonResponse -Stream $stream -Object $boot -Status 200
                    return
                }
                '/api/state' {
                    if ($method -ne 'GET') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    $state = Get-GuiState
                    Send-JsonResponse -Stream $stream -Object $state -Status 200
                    return
                }
                '/api/hello' {
                    if ($method -ne 'POST') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    Send-JsonResponse -Stream $stream -Object @{ ok = $true } -Status 200
                    return
                }
                '/api/ping' {
                    if ($method -ne 'POST') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    Send-JsonResponse -Stream $stream -Object @{ ok = $true } -Status 200
                    return
                }
                '/api/action' {
                    if ($method -ne 'POST') {
                        Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
                        return
                    }
                    $action = ''
                    $params = $null
                    if ($req.Body -and $req.Body.Trim().Length -gt 0) {
                        $payload = $null
                        try {
                            $payload = ConvertFrom-Json -InputObject $req.Body
                        } catch {
                            $bad = [ordered]@{
                                ok = $false; code = 400; title = $script:L.common.warn; message = $script:L.web.badRequest
                                level = 'warn'; output = ''; errorText = ''; silent = $false; data = $null
                            }
                            Send-JsonResponse -Stream $stream -Object $bad -Status 200
                            return
                        }
                        if ($null -ne $payload) {
                            $ap = $payload.PSObject.Properties['action']
                            if ($ap -and $null -ne $ap.Value) { $action = [string]$ap.Value }
                            $pp = $payload.PSObject.Properties['params']
                            if ($pp) { $params = $pp.Value }
                        }
                    }
                    $res = Invoke-ApiAction -Action $action -Params $params
                    Send-JsonResponse -Stream $stream -Object $res -Status 200
                    return
                }
                default {
                    Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 404; message = 'Not found' } -Status 404
                    return
                }
            }
        }

        if ($method -ne 'GET') {
            Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 405; message = 'Method not allowed' } -Status 405
            return
        }
        Send-StaticFile -Stream $stream -Path $path
    } catch {
        Write-GuiLog ('Request error: ' + $_.Exception.Message)
        if ($stream) {
            try {
                Send-JsonResponse -Stream $stream -Object @{ ok = $false; code = 500; message = 'Internal error' } -Status 500
            } catch { }
        }
    } finally {
        try { $Client.Close() } catch { }
    }
}

# ---------------------------------------------------------------------------
# Startup and server loop
# ---------------------------------------------------------------------------

$script:Token = New-SessionToken
$listenPort = 0
if ($env:TROPA_GUI_PORT) {
    [void][int]::TryParse($env:TROPA_GUI_PORT, [ref]$listenPort)
}
if ($listenPort -lt 1 -or $listenPort -gt 65535) { $listenPort = 0 }

$listener = $null
try {
    $listener = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), $listenPort
    $listener.Start()
    $script:Port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
} catch {
    Write-GuiLog ('Failed to start listener: ' + $_.Exception.Message)
    exit 1
}

$url = 'http://127.0.0.1:{0}/' -f $script:Port
Write-GuiLog ('Started on ' + $url + ' readOnly=' + $script:ReadOnlyPreview)

if ($env:TROPA_GUI_NO_BROWSER -ne '1') {
    $browserErr = Start-DetachedProcess -FileName $url
    if ($browserErr) {
        Write-GuiLog ('Browser launch failed: ' + $browserErr)
        $explorerErr = Start-DetachedProcess -FileName 'explorer.exe' -Arguments $url
        if ($explorerErr) { Write-GuiLog ('Explorer fallback failed: ' + $explorerErr) }
    }
}

$script:LastSeen = [DateTime]::UtcNow
try {
    while (-not $script:StopRequested) {
        if ($listener.Pending()) {
            try {
                $client = $listener.AcceptTcpClient()
                Handle-Client -Client $client
            } catch {
                Write-GuiLog ('Accept error: ' + $_.Exception.Message)
            }
            continue
        }
        $now = [DateTime]::UtcNow
        if ($null -ne $script:ByeAt -and ($now - $script:ByeAt).TotalSeconds -gt 5) { break }
        if (($now - $script:LastSeen).TotalMinutes -gt 30) { break }
        Start-Sleep -Milliseconds 15
    }
} catch {
    Write-GuiLog ('Server loop error: ' + $_.Exception.Message)
} finally {
    try { $listener.Stop() } catch { }
    Write-GuiLog 'Server stopped'
}

