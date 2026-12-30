<#
    Tropa auto-updater (utils\tropa-autoupdate.ps1)

    Checks the GitHub releases of https://github.com/MRLAIME/Tropa and installs
    a newer version over the current installation. Invoked by service.bat
    (menu options 6 and 10) and by the "Tropa Auto-Update" scheduled task.

    Actions:
      auto         background update (scheduled task, at startup +2 min)
      check        report only, never modifies the installation
      install      manual update (menu option 10)
      status       local/latest version, task and last state (no admin)
      install-task register the scheduled task   (menu option 6, admin)
      remove-task  unregister the scheduled task (menu option 6, admin)

    Switches:
      -Force   reinstall even when the local version is not older
      -DryRun  download + validate + print the plan, change nothing (no admin)
      -Quiet   no host output (the log file is still written)

    Exit codes: 0 = success / up to date / tolerated network failure /
    mutex already held; nonzero = failed installation, missing admin rights,
    failed task registration or failed rollback.

    Windows PowerShell 5.1 compatible, ASCII only.
#>

param(
  [ValidateSet('auto','check','install','status','install-task','remove-task')]
  [string]$Action = 'auto',
  [switch]$Force,
  [switch]$DryRun,
  [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Paths and constants (everything is derived from $PSScriptRoot: the install
# root contains spaces and Cyrillic characters, never hardcode it)
# ---------------------------------------------------------------------------

$ScriptPath  = $MyInvocation.MyCommand.Path
$Root        = Split-Path -Parent $PSScriptRoot
$DataDir     = Join-Path $env:ProgramData 'Tropa'
$BackupDir   = Join-Path $DataDir 'backups'
$LogFile     = Join-Path $DataDir 'autoupdate.log'
$StateFile   = Join-Path $DataDir 'autoupdate.json'
$TaskName    = 'Tropa Auto-Update'
$ApiUrl      = 'https://api.github.com/repos/MRLAIME/Tropa/releases?per_page=30'
$AiScript    = Join-Path $PSScriptRoot 'ai-region-bypass.ps1'
$AiStateFile = Join-Path $PSScriptRoot 'ai-region.state'

$ValidAiKeys = @(
    'nrpt-pereval',
    'nrpt-magicdns',
    'hosts-pereval',
    'hosts-magicdns-se',
    'hosts-magicdns-fi'
)

# Directories and files that must survive an update (robocopy /XD and /XF).
$ExcludeDirs = @('.git', '.opencode', 'test results')
$ExcludeFiles = @(
    'ai-region.state',
    'ai-region.hosts.backup',
    'game_filter.enabled',
    'check_updates.enabled',
    'targets.txt',
    '*-user.txt',
    'ipset-all.txt.backup',
    'service.bat',
    'tropa-autoupdate.ps1'
)

# Files that are copied last, with retries, because they may be locked by the
# running updater or by the parent service.bat window.
$LastFiles = @(
    @{ Source = 'service.bat';                Target = 'service.bat' },
    @{ Source = 'utils\tropa-autoupdate.ps1'; Target = 'utils\tropa-autoupdate.ps1' }
)

$MutexName = 'Global\TropaAutoUpdate'

# ---------------------------------------------------------------------------
# Logging helpers
# ---------------------------------------------------------------------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = 'INFO'
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try {
        if (-not (Test-Path -LiteralPath $DataDir)) {
            New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        }
        if (Test-Path -LiteralPath $LogFile) {
            $fi = Get-Item -LiteralPath $LogFile -ErrorAction SilentlyContinue
            if ($fi -and $fi.Length -gt 1MB) {
                $old = $LogFile + '.1'
                if (Test-Path -LiteralPath $old) {
                    Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
                }
                Move-Item -LiteralPath $LogFile -Destination $old -Force -ErrorAction SilentlyContinue
            }
        }
        $enc = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($LogFile, ($line + [Environment]::NewLine), $enc)
    } catch {
        # logging must never break the updater
    }
    if (-not $Quiet) {
        if ($Level -eq 'ERROR') {
            Write-Host $line -ForegroundColor Red
        } elseif ($Level -eq 'WARN') {
            Write-Host $line -ForegroundColor Yellow
        } else {
            Write-Host $line
        }
    }
}

function Write-Report {
    # User facing report line (check / status). Suppressed by -Quiet.
    param([string]$Message)
    if (-not $Quiet) { Write-Host $Message }
}

function Test-Admin {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-IpsetMode {
    # Mirrors :ipset_switch_status in service.bat:
    #   0 lines                     -> 'any'    (empty list, IPSet filter off)
    #   contains the sentinel line  -> 'none'   (203.0.113.113/32, IPSet off)
    #   otherwise                   -> 'loaded' (real IP list, filter active)
    # A missing file behaves like an empty one ('any'): nothing to preserve.
    $listFile = Join-Path $Root 'lists\ipset-all.txt'
    if (-not (Test-Path -LiteralPath $listFile)) {
        return 'any'
    }
    try {
        $lines = @(Get-Content -LiteralPath $listFile -ErrorAction Stop)
        if ($lines.Count -eq 0) {
            return 'any'
        }
        foreach ($line in $lines) {
            if ($line -like '*203.0.113.113/32*') {
                return 'none'
            }
        }
        return 'loaded'
    } catch {
        return 'any'
    }
}

# ---------------------------------------------------------------------------
# Version helpers (SemVer 2.0 style comparison)
# ---------------------------------------------------------------------------

function Get-LocalVersion {
    $path = Join-Path $Root 'VERSION'
    if (Test-Path -LiteralPath $path) {
        try {
            $text = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
            if ($null -ne $text) {
                $text = $text.Trim()
                if ($text.Length -gt 0) { return $text }
            }
        } catch { }
    }
    return '0.0.0'
}

function ConvertTo-SemVer {
    # "v1.0.0-alpha" -> @{ Major; Minor; Patch; PreIds = @('alpha') }
    param([string]$Tag)
    $t = $Tag.Trim()
    if ($t.Length -gt 0 -and ($t[0] -eq 'v' -or $t[0] -eq 'V')) {
        $t = $t.Substring(1)
    }
    $plus = $t.IndexOf('+')
    if ($plus -ge 0) { $t = $t.Substring(0, $plus) }   # drop build metadata
    $pre = ''
    $dash = $t.IndexOf('-')
    if ($dash -ge 0) {
        $pre = $t.Substring($dash + 1)
        $t = $t.Substring(0, $dash)
    }
    $parts = @($t -split '\.')
    while ($parts.Count -lt 3) { $parts += '0' }
    $major = 0; $minor = 0; $patch = 0
    [void][int]::TryParse($parts[0], [ref]$major)
    [void][int]::TryParse($parts[1], [ref]$minor)
    [void][int]::TryParse($parts[2], [ref]$patch)
    $preIds = @()
    if ($pre.Length -gt 0) { $preIds = @($pre -split '\.') }
    return @{
        Major  = $major
        Minor  = $minor
        Patch  = $patch
        PreIds = $preIds
    }
}

function Compare-SemVer {
    # Returns <0 when A is older, 0 when equal, >0 when A is newer.
    param($A, $B)
    if ($A.Major -ne $B.Major) { return [Math]::Sign($A.Major - $B.Major) }
    if ($A.Minor -ne $B.Minor) { return [Math]::Sign($A.Minor - $B.Minor) }
    if ($A.Patch -ne $B.Patch) { return [Math]::Sign($A.Patch - $B.Patch) }

    $aPre = ($A.PreIds.Count -gt 0)
    $bPre = ($B.PreIds.Count -gt 0)
    if (-not $aPre -and -not $bPre) { return 0 }
    if (-not $aPre) { return 1 }    # a release outranks the same prerelease
    if (-not $bPre) { return -1 }

    $n = [Math]::Min($A.PreIds.Count, $B.PreIds.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $x = [string]$A.PreIds[$i]
        $y = [string]$B.PreIds[$i]
        $xn = 0; $yn = 0
        $xNum = [int]::TryParse($x, [ref]$xn)
        $yNum = [int]::TryParse($y, [ref]$yn)
        if ($xNum -and $yNum) {
            if ($xn -ne $yn) { return [Math]::Sign($xn - $yn) }
        } elseif ($xNum) {
            return -1               # numeric identifiers are lower than alphanumeric
        } elseif ($yNum) {
            return 1
        } else {
            $c = [StringComparer]::Ordinal.Compare($x, $y)
            if ($c -ne 0) { return $c }
        }
    }
    # A shorter identifier list (prefix of B) is lower.
    return [Math]::Sign($A.PreIds.Count - $B.PreIds.Count)
}

function Normalize-Tag {
    param([string]$Tag)
    $t = $Tag.Trim()
    if ($t.Length -gt 0 -and ($t[0] -eq 'v' -or $t[0] -eq 'V')) {
        $t = $t.Substring(1)
    }
    return $t
}

function Get-AiStateKey {
    if (Test-Path -LiteralPath $AiStateFile) {
        $first = Get-Content -LiteralPath $AiStateFile -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $first) {
            $key = ([string]$first).Trim()
            if ($key.Length -gt 0) { return $key }
        }
    }
    return 'disabled'
}

function Test-ValidAiKey {
    param([string]$Key)
    return (@($ValidAiKeys) -contains $Key)
}

# ---------------------------------------------------------------------------
# Network: latest release lookup (retries 3x) and payload download
# ---------------------------------------------------------------------------

function Enable-Tls12 {
    try {
        [Net.ServicePointManager]::SecurityProtocol = `
            [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
}

function Get-GitHubHeaders {
    return @{
        'User-Agent' = 'Tropa-Updater'
        'Accept'     = 'application/vnd.github+json'
    }
}

function Get-LatestRelease {
    # Returns @{ Tag; ZipUrl; SemVer } or $null (network failure / no releases).
    Enable-Tls12
    $headers = Get-GitHubHeaders
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $resp   = Invoke-WebRequest -Uri $ApiUrl -Headers $headers -UseBasicParsing -TimeoutSec 30
            $items  = $resp.Content | ConvertFrom-Json
            $best   = $null
            foreach ($rel in @($items)) {
                if ($null -eq $rel) { continue }
                if ($rel.draft) { continue }                       # ignore drafts
                if ([string]::IsNullOrWhiteSpace([string]$rel.tag_name)) { continue }
                if ([string]::IsNullOrWhiteSpace([string]$rel.zipball_url)) { continue }
                $sv = ConvertTo-SemVer ([string]$rel.tag_name)     # prereleases count
                if ($null -eq $best) {
                    $best = @{ Tag = [string]$rel.tag_name; ZipUrl = [string]$rel.zipball_url; SemVer = $sv }
                } elseif ((Compare-SemVer -A $sv -B $best.SemVer) -gt 0) {
                    $best = @{ Tag = [string]$rel.tag_name; ZipUrl = [string]$rel.zipball_url; SemVer = $sv }
                }
            }
            return $best
        } catch {
            Write-Log ("GitHub API attempt {0}/3 failed: {1}" -f $attempt, $_.Exception.Message) 'WARN'
            if ($attempt -lt 3) { Start-Sleep -Seconds 2 }
        }
    }
    return $null
}

function Get-ReleasePayload {
    # Downloads the zipball, extracts it, validates the layout.
    # Returns @{ Root; ZipPath } or $null.
    param($Release, [string]$WorkDir)

    Enable-Tls12
    $headers  = Get-GitHubHeaders
    $zipPath  = Join-Path $WorkDir 'release.zip'
    $got = $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Write-Log ("Downloading {0} (attempt {1}/3)..." -f $Release.ZipUrl, $attempt)
            Invoke-WebRequest -Uri $Release.ZipUrl -Headers $headers -OutFile $zipPath `
                -UseBasicParsing -TimeoutSec 120 | Out-Null
            $got = $true
            break
        } catch {
            Write-Log ("Download attempt {0}/3 failed: {1}" -f $attempt, $_.Exception.Message) 'WARN'
            if ($attempt -lt 3) { Start-Sleep -Seconds 2 }
        }
    }
    if (-not $got) {
        Write-Log 'Download failed after 3 attempts.' 'ERROR'
        return $null
    }
    if (-not (Test-Path -LiteralPath $zipPath)) {
        Write-Log 'Downloaded zip is missing.' 'ERROR'
        return $null
    }

    try {
        $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
        Write-Log ("Downloaded zip SHA-256: {0}" -f $hash)
    } catch {
        Write-Log ("Could not hash the zip: {0}" -f $_.Exception.Message) 'WARN'
    }

    $extractDir = Join-Path $WorkDir 'extracted'
    New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
    try {
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force -ErrorAction Stop
    } catch {
        Write-Log ("Extract failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $null
    }

    # The GitHub zipball has exactly one root directory (MRLAIME-Tropa-<sha>).
    $roots = @(Get-ChildItem -LiteralPath $extractDir -Directory -ErrorAction SilentlyContinue |
        Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'service.bat')) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'VERSION'))
        })
    if ($roots.Count -ne 1) {
        Write-Log ("Expected exactly 1 release root with service.bat + VERSION, found {0}." -f $roots.Count) 'ERROR'
        return $null
    }
    $srcRoot = $roots[0].FullName

    # Required files must be present.
    $required = @(
        'service.bat',
        'VERSION',
        (Join-Path 'utils' 'ai-region-bypass.ps1'),
        (Join-Path 'bin' 'winws.exe'),
        (Join-Path 'lists' 'list-general.txt')
    )
    foreach ($rel in $required) {
        $full = Join-Path $srcRoot $rel
        if (-not (Test-Path -LiteralPath $full)) {
            Write-Log ("Release is incomplete, missing: {0}" -f $rel) 'ERROR'
            return $null
        }
    }

    # The VERSION inside the zip must match the release tag.
    try {
        $zipVersion = (Get-Content -LiteralPath (Join-Path $srcRoot 'VERSION') -Raw -ErrorAction Stop).Trim()
    } catch {
        Write-Log ("Cannot read VERSION from the release: {0}" -f $_.Exception.Message) 'ERROR'
        return $null
    }
    $expected = Normalize-Tag $Release.Tag
    if ($zipVersion -ne $expected) {
        Write-Log ("VERSION mismatch: release tag '{0}' vs zip VERSION '{1}'." -f $expected, $zipVersion) 'ERROR'
        return $null
    }

    Write-Log ("Release payload validated: {0} (tag {1})" -f $srcRoot, $Release.Tag)
    return @{ Root = $srcRoot; ZipPath = $zipPath }
}

# ---------------------------------------------------------------------------
# Settings snapshot (written before anything is changed)
# ---------------------------------------------------------------------------

function Read-RegistryValue {
    param([string]$Name)
    try {
        $props = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret' -ErrorAction Stop
        $value = $props.$Name
        if ($null -ne $value) { return [string]$value }
    } catch { }
    return $null
}

function Write-SettingsSnapshot {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $path  = Join-Path $DataDir ("settings-{0}.json" -f $stamp)

    $svcStatus = 'absent'
    $svcStart  = ''
    try {
        $svc = Get-Service -Name 'zapret' -ErrorAction Stop
        $svcStatus = [string]$svc.Status
        $svcStart  = [string]$svc.StartType
    } catch { }

    $flagState = {
        param([string]$RelPath)
        $full = Join-Path $Root $RelPath
        $info = @{ present = $false; content = $null }
        if (Test-Path -LiteralPath $full) {
            $info.present = $true
            try { $info.content = (Get-Content -LiteralPath $full -Raw -ErrorAction Stop) } catch { }
        }
        return $info
    }

    $userLists = @()
    $listsDir = Join-Path $Root 'lists'
    if (Test-Path -LiteralPath $listsDir) {
        $userLists = @(Get-ChildItem -LiteralPath $listsDir -Filter '*-user.txt' -File -ErrorAction SilentlyContinue |
            ForEach-Object { $_.Name })
    }

    $snap = [ordered]@{
        timestamp    = (Get-Date).ToString('o')
        service      = @{ status = $svcStatus; startType = $svcStart }
        registry     = @{
            imagePath          = (Read-RegistryValue -Name 'ImagePath')
            zapretDiscordYoutube = (Read-RegistryValue -Name 'zapret-discord-youtube')
        }
        aiState      = (Get-AiStateKey)
        gameFilter   = (& $flagState 'utils\game_filter.enabled')
        checkUpdates = (& $flagState 'utils\check_updates.enabled')
        targets      = (& $flagState 'utils\targets.txt')
        userListFiles = $userLists
        ipsetMode     = (Get-IpsetMode)
        ipsetBackup  = $false
    }
    $ipsetBackup = Join-Path $Root 'lists\ipset-all.txt.backup'
    $snap.ipsetBackup = (Test-Path -LiteralPath $ipsetBackup)

    try {
        if (-not (Test-Path -LiteralPath $DataDir)) {
            New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        }
        $json = $snap | ConvertTo-Json -Depth 6
        $enc  = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($path, $json, $enc)
        Write-Log ("Settings snapshot written: {0}" -f $path)
    } catch {
        Write-Log ("Settings snapshot failed: {0}" -f $_.Exception.Message) 'WARN'
    }
    return $path
}

# ---------------------------------------------------------------------------
# Service helpers
# ---------------------------------------------------------------------------

function Get-ZapretService {
    try {
        $svc = Get-Service -Name 'zapret' -ErrorAction Stop
        return $svc
    } catch {
        return $null
    }
}

function Get-WinwsProcesses {
    @(Get-Process -Name 'winws' -ErrorAction SilentlyContinue)
}

function Stop-ZapretService {
    # Returns @{ Present; WasRunning; Ok }
    $svc = Get-ZapretService
    if ($null -eq $svc) {
        Write-Log 'zapret service is not installed.'
        return @{ Present = $false; WasRunning = $false; Ok = $true }
    }
    $wasRunning = ($svc.Status -eq 'Running')
    if (-not $wasRunning) {
        Write-Log ("zapret service is {0}, nothing to stop." -f $svc.Status)
        return @{ Present = $true; WasRunning = $false; Ok = $true }
    }

    try {
        Stop-Service -Name 'zapret' -Force -ErrorAction Stop
        Write-Log 'Stop requested for the zapret service.'
    } catch {
        Write-Log ("Stop-Service failed: {0}" -f $_.Exception.Message) 'WARN'
    }

    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        $svc = Get-ZapretService
        if ($null -eq $svc -or $svc.Status -eq 'Stopped') { break }
        Start-Sleep -Milliseconds 500
    }

    $svc = Get-ZapretService
    if ($null -ne $svc -and $svc.Status -ne 'Stopped') {
        # winws.exe may keep the service alive: kill it and wait a little more.
        $procs = @(Get-WinwsProcesses)
        if ($procs.Count -gt 0) {
            Write-Log ("Service still {0}; killing {1} winws.exe process(es)." -f $svc.Status, $procs.Count) 'WARN'
            foreach ($p in $procs) {
                try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch {
                    Write-Log ("Kill winws failed: {0}" -f $_.Exception.Message) 'WARN'
                }
            }
            $deadline2 = (Get-Date).AddSeconds(10)
            while ((Get-Date) -lt $deadline2) {
                $svc = Get-ZapretService
                if ($null -eq $svc -or $svc.Status -eq 'Stopped') { break }
                Start-Sleep -Milliseconds 500
            }
        }
    }

    $svc = Get-ZapretService
    if ($null -eq $svc -or $svc.Status -eq 'Stopped') {
        Write-Log 'zapret service is stopped.'
        return @{ Present = $true; WasRunning = $true; Ok = $true }
    }

    Write-Log ("Could not stop the zapret service (status: {0})." -f $svc.Status) 'ERROR'
    return @{ Present = $true; WasRunning = $true; Ok = $false }
}

function Start-ZapretService {
    # Returns $true when the service reaches Running within 20 seconds.
    $svc = Get-ZapretService
    if ($null -eq $svc) {
        Write-Log 'zapret service is not installed, cannot start it.' 'ERROR'
        return $false
    }
    try {
        Start-Service -Name 'zapret' -ErrorAction Stop
        Write-Log 'Start requested for the zapret service.'
    } catch {
        Write-Log ("Start-Service failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $false
    }
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        $svc = Get-ZapretService
        if ($null -ne $svc -and $svc.Status -eq 'Running') {
            Write-Log 'zapret service is running.'
            return $true
        }
        Start-Sleep -Milliseconds 500
    }
    $svc = Get-ZapretService
    $state = 'unknown'
    if ($null -ne $svc) { $state = [string]$svc.Status }
    Write-Log ("zapret service did not reach Running in time (status: {0})." -f $state) 'ERROR'
    return $false
}

function Restore-ZapretService {
    # Recreates the service from a saved ImagePath when it is missing.
    # Returns $true when the service exists afterwards (or was not needed).
    param([string]$ImagePath, [string]$Strategy)
    $svc = Get-ZapretService
    if ($null -ne $svc) { return $true }
    if ([string]::IsNullOrWhiteSpace($ImagePath)) {
        Write-Log 'zapret service is missing and no saved ImagePath exists.' 'WARN'
        return $false
    }
    try {
        $oldEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'   # sc.exe writes to stderr
        try {
            $out = & sc.exe create zapret binPath= $ImagePath DisplayName= 'zapret' start= auto 2>&1
            $rc  = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $oldEap
        }
        Write-Log ("sc create zapret -> exit {0}: {1}" -f $rc, (($out | ForEach-Object { [string]$_ }) -join ' ').Trim())
        if ($rc -ne 0) { return $false }
    } catch {
        Write-Log ("sc create zapret failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $false
    }
    if (-not [string]::IsNullOrWhiteSpace($Strategy)) {
        try {
            New-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret' `
                -Name 'zapret-discord-youtube' -Value $Strategy -PropertyType String `
                -Force -ErrorAction Stop | Out-Null
            Write-Log 'Restored registry value zapret-discord-youtube.'
        } catch {
            Write-Log ("Could not restore zapret-discord-youtube value: {0}" -f $_.Exception.Message) 'WARN'
        }
    }
    return $true
}

# ---------------------------------------------------------------------------
# Backup (full copy of the install root, last 3 kept)
# ---------------------------------------------------------------------------

function Test-RobocopyResult {
    # Robocopy: 0-7 are success. Bit 3 (8) = failed copies; 16+ = serious error.
    param([int]$Code)
    $masked = $Code -band 0x1F
    if (($masked -band 8) -ne 0) { return $false }
    if ($masked -ge 16) { return $false }
    return $true
}

function Invoke-Robocopy {
    # Returns the robocopy exit code (0-7 = success, see Test-RobocopyResult).
    param(
        [string]$Source,
        [string]$Destination,
        [string[]]$ExtraArgs
    )
    $argList = @($Source, $Destination, '/E', '/R:1', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP')
    if ($ExtraArgs) { $argList += $ExtraArgs }
    & robocopy.exe @argList | Out-Null
    return $LASTEXITCODE
}

function New-InstallBackup {
    # Returns the backup zip path, or $null on failure.
    param([string]$LocalVersion)
    if (-not (Test-Path -LiteralPath $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $zip   = Join-Path $BackupDir ("backup-{0}-{1}.zip" -f $LocalVersion, $stamp)
    $stage = Join-Path $env:TEMP ("tropa-backup-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    try {
        $rc = Invoke-Robocopy -Source $Root -Destination $stage -ExtraArgs (@('/XD') + $ExcludeDirs)
        if (-not (Test-RobocopyResult -Code $rc)) {
            Write-Log ("Backup copy failed, robocopy exit {0}." -f $rc) 'ERROR'
            return $null
        }
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $zip)) {
            Write-Log 'Backup zip was not created.' 'ERROR'
            return $null
        }
    } catch {
        Write-Log ("Backup failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $null
    } finally {
        if (Test-Path -LiteralPath $stage) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # Keep only the last 3 backups.
    try {
        $all = @(Get-ChildItem -LiteralPath $BackupDir -Filter 'backup-*.zip' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending)
        if ($all.Count -gt 3) {
            foreach ($old in $all[3..($all.Count - 1)]) {
                Remove-Item -LiteralPath $old.FullName -Force -ErrorAction SilentlyContinue
                Write-Log ("Old backup removed: {0}" -f $old.Name)
            }
        }
    } catch { }

    Write-Log ("Backup created: {0}" -f $zip)
    return $zip
}

# ---------------------------------------------------------------------------
# AI region bypass helpers
# ---------------------------------------------------------------------------

function Invoke-AiScript {
    # Runs utils\ai-region-bypass.ps1 and returns its exit code (-1 on failure).
    param(
        [string]$AiAction,
        [string]$Key
    )
    if (-not (Test-Path -LiteralPath $AiScript)) {
        Write-Log ("AI script not found: {0}" -f $AiScript) 'ERROR'
        return -1
    }
    $argText = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action {1} -Quiet' -f $AiScript, $AiAction
    if (-not [string]::IsNullOrWhiteSpace($Key)) {
        $argText += (' -Key ' + $Key)
    }
    try {
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argText `
            -Wait -PassThru -NoNewWindow -ErrorAction Stop
        Write-Log ("ai-region-bypass.ps1 -Action {0} -> exit {1}" -f $AiAction, $p.ExitCode)
        return [int]$p.ExitCode
    } catch {
        Write-Log ("ai-region-bypass.ps1 -Action {0} failed: {1}" -f $AiAction, $_.Exception.Message) 'ERROR'
        return -1
    }
}

# ---------------------------------------------------------------------------
# Update state file (autoupdate.json)
# ---------------------------------------------------------------------------

function Write-UpdateState {
    param(
        [string]$Result,
        [string]$LocalV,
        [string]$LatestV,
        [string]$BackupPath,
        [string]$Message
    )
    try {
        if (-not (Test-Path -LiteralPath $DataDir)) {
            New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        }
        $obj = [ordered]@{
            lastCheck     = (Get-Date).ToString('o')
            lastResult    = $Result
            localVersion  = $LocalV
            latestVersion = $LatestV
            backupPath    = $BackupPath
            message       = $Message
        }
        $json = $obj | ConvertTo-Json -Depth 4
        $enc  = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($StateFile, $json, $enc)
    } catch {
        Write-Log ("Could not write autoupdate.json: {0}" -f $_.Exception.Message) 'WARN'
    }
}

function Read-UpdateState {
    if (-not (Test-Path -LiteralPath $StateFile)) { return $null }
    try {
        $raw = Get-Content -LiteralPath $StateFile -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        return ($raw | ConvertFrom-Json)
    } catch {
        return $null
    }
}

# ---------------------------------------------------------------------------
# File copy with retries (locked updater / parent batch)
# ---------------------------------------------------------------------------

function Copy-WithRetry {
    param(
        [string]$Source,
        [string]$Destination,
        [int]$Attempts = 20,
        [int]$DelayMs = 500
    )
    for ($i = 1; $i -le $Attempts; $i++) {
        try {
            Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
            Write-Log ("Copied: {0}" -f $Destination)
            return $true
        } catch {
            if ($i -eq $Attempts) {
                Write-Log ("Copy failed after {0} attempts: {1} ({2})" -f $Attempts, $Destination, $_.Exception.Message) 'ERROR'
                return $false
            }
            Start-Sleep -Milliseconds $DelayMs
        }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Rollback (restore the backup zip)
# ---------------------------------------------------------------------------

function Invoke-Rollback {
    param(
        [string]$BackupPath,
        [bool]$WasRunning,
        [bool]$ServiceWasMissing,
        [string]$SavedImagePath,
        [string]$SavedStrategy,
        [string]$AiKey
    )
    Write-Log 'Rollback started.' 'WARN'
    try {
        if (-not (Test-Path -LiteralPath $BackupPath)) {
            throw ("backup file not found: {0}" -f $BackupPath)
        }

        # 1. stop the service if it is running
        [void](Stop-ZapretService)

        # 2. expand the backup and copy it back
        $tmp = Join-Path $env:TEMP ("tropa-rollback-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tmp -Force | Out-Null
        try {
            Expand-Archive -LiteralPath $BackupPath -DestinationPath $tmp -Force -ErrorAction Stop
            $rc = Invoke-Robocopy -Source $tmp -Destination $Root -ExtraArgs @()
            if (-not (Test-RobocopyResult -Code $rc)) {
                throw ("robocopy restore failed, exit code {0}" -f $rc)
            }
        } finally {
            if (Test-Path -LiteralPath $tmp) {
                Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Log 'Files restored from the backup.'

        # 3. recreate the service if it was missing before the update
        if ($ServiceWasMissing) {
            [void](Restore-ZapretService -ImagePath $SavedImagePath -Strategy $SavedStrategy)
        }

        # 4. start the service if it was running before
        if ($WasRunning) {
            $started = Start-ZapretService
            if (-not $started) {
                Write-Log 'Rollback: WARNING - the zapret service is not running.' 'ERROR'
            }
        } else {
            Write-Log 'Rollback: the zapret service was not running before, left as is.'
        }

        # 5. reapply the AI region bypass (best effort)
        if (-not [string]::IsNullOrWhiteSpace($AiKey)) {
            [void](Invoke-AiScript -AiAction 'apply' -Key $AiKey)
        }

        Write-Log 'Rollback finished.' 'WARN'
        return $true
    } catch {
        Write-Log ("ROLLBACK FAILED: {0}" -f $_.Exception.Message) 'ERROR'
        return $false
    }
}

# ---------------------------------------------------------------------------
# Main update flow (shared by auto and install)
# ---------------------------------------------------------------------------

function Invoke-UpdateFlow {
    param([bool]$IsAuto)

    $localV = Get-LocalVersion
    Write-Log ("Local version: {0}" -f $localV)

    # --- version check (no modifications yet) ---
    $release = Get-LatestRelease
    if ($null -eq $release) {
        Write-Log 'Could not query the latest release (network/API failure).' 'WARN'
        Write-Report 'Check failed: cannot reach GitHub, nothing was changed.'
        if (-not $DryRun) { Write-UpdateState 'failed' $localV '' '' 'network error during update check' }
        if ($IsAuto) { return 0 }     # never break the boot
        return 1
    }
    $latestV = Normalize-Tag $release.Tag
    Write-Report ("Local version : {0}" -f $localV)
    Write-Report ("Latest version: {0}" -f $latestV)

    $cmp = Compare-SemVer -A $release.SemVer -B (ConvertTo-SemVer $localV)
    if ($cmp -le 0) {
        if (-not $DryRun -and -not $Force) {
            Write-Log 'Already up to date.'
            Write-Report 'Status        : up to date'
            Write-UpdateState 'up-to-date' $localV $latestV '' 'already up to date'
            return 0
        }
        if ($Force) {
            Write-Log 'Forced reinstall of the same/newer local version.' 'WARN'
        } else {
            Write-Log 'Local version is not older; dry run continues to validate the download.'
        }
    } else {
        Write-Log ("Update available: {0} -> {1}" -f $localV, $latestV)
    }

    # --- download, extract, validate (still no modifications) ---
    $workDir = Join-Path $env:TEMP ("tropa-update-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null
    $script:TempDir = $workDir

    $payload = Get-ReleasePayload -Release $release -WorkDir $workDir
    if ($null -eq $payload) {
        Write-Log 'The release payload could not be prepared.' 'ERROR'
        Write-Report 'Update failed: could not download or validate the release.'
        if (-not $DryRun) { Write-UpdateState 'failed' $localV $latestV '' 'download/validation failed' }
        if ($IsAuto) { return 0 }     # nothing was changed, do not fail the boot
        return 1
    }

    # IPSet mode decides whether the local lists\ipset-all.txt must survive
    # the update (see Get-IpsetMode / :ipset_switch_status in service.bat).
    $ipsetMode = Get-IpsetMode

    # --- DryRun: print the plan and stop here (no admin, no changes) ---
    if ($DryRun) {
        Write-Report 'DRY RUN - no files will be changed, no service will be touched.'
        Write-Report ("Source        : {0}" -f $payload.Root)
        Write-Report ("Target        : {0}" -f $Root)
        Write-Report 'Preserved     : utils\ai-region.state, utils\ai-region.hosts.backup,'
        Write-Report '                utils\game_filter.enabled, utils\check_updates.enabled,'
        Write-Report '                utils\targets.txt, lists\*-user.txt, lists\ipset-all.txt.backup'
        if ($ipsetMode -eq 'loaded') {
            Write-Report 'IPSet         : loaded - lists\ipset-all.txt will be replaced by the release list'
        } else {
            Write-Report ("IPSet         : {0} - local lists\ipset-all.txt will be preserved" -f $ipsetMode)
        }
        Write-Report ('Excluded dirs : ' + ($ExcludeDirs -join ', '))
        Write-Report 'Replaced last : service.bat, utils\tropa-autoupdate.ps1 (retry x20, 500 ms)'
        Write-Report 'Planned steps : snapshot -> stop zapret -> backup -> AI disable -> copy ->'
        Write-Report '                start zapret -> AI apply -> write autoupdate.json'
        Write-Log 'Dry run completed, nothing was changed.'
        return 0
    }

    $srcRoot = $payload.Root

    # --- from here on the installation is modified ---

    # 1. settings snapshot
    [void](Write-SettingsSnapshot)

    # 2. stop the service
    $stopInfo = Stop-ZapretService
    if (-not $stopInfo.Ok) {
        if ($stopInfo.WasRunning) {
            $restarted = Start-ZapretService
            if ($restarted) {
                Write-Log 'Service restarted after the failed stop attempt.'
            } else {
                Write-Log 'WARNING: the zapret service could not be restarted after the failed stop.' 'ERROR'
            }
        }
        Write-UpdateState 'failed' $localV $latestV '' 'could not stop the zapret service'
        Write-Report 'Update aborted: the zapret service could not be stopped.'
        return 1
    }

    # 2b. make sure no winws.exe is left running: a standalone instance (or a
    #     service that has not released its files yet) locks bin\winws.exe and
    #     bin\cygwin1.dll, which makes the robocopy below fail (exit code 8/11).
    $orphans = @(Get-WinwsProcesses)
    if ($orphans.Count -gt 0) {
        Write-Log ("Killing {0} leftover winws.exe process(es) before copy." -f $orphans.Count) 'WARN'
        foreach ($p in $orphans) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch {
                Write-Log ("Kill winws failed: {0}" -f $_.Exception.Message) 'WARN'
            }
        }
        Start-Sleep -Milliseconds 800
    }

    # 3. backup
    $backupPath = New-InstallBackup -LocalVersion $localV
    if ([string]::IsNullOrWhiteSpace($backupPath)) {
        if ($stopInfo.WasRunning) { [void](Start-ZapretService) }
        Write-UpdateState 'failed' $localV $latestV '' 'backup creation failed'
        Write-Report 'Update aborted: backup creation failed.'
        return 1
    }

    # 4. disable the AI region bypass while files are replaced
    $aiKey    = Get-AiStateKey
    $aiActive = Test-ValidAiKey $aiKey
    if ($aiActive) {
        Write-Log ("Active AI region bypass key: {0}" -f $aiKey)
        $rc = Invoke-AiScript -AiAction 'disable'
        if ($rc -ne 0) {
            if ($stopInfo.WasRunning) { [void](Start-ZapretService) }
            Write-UpdateState 'failed' $localV $latestV $backupPath 'AI region bypass could not be disabled'
            Write-Report 'Update aborted: AI region bypass could not be disabled.'
            return 1
        }
    }

    # 5. copy files (everything except the preserved list; service.bat and
    #    tropa-autoupdate.ps1 are copied last with retries)
    $copyExclude = @($ExcludeFiles)
    if ($ipsetMode -ne 'loaded') {
        # The user turned the IPSet filter off (any/none): keep the local
        # list instead of re-enabling the filter with the release default.
        # NOTE: robocopy /XF matches by file name or full path; a relative
        # path pattern like 'lists\ipset-all.txt' does NOT match, so the
        # bare file name is used (only lists\ipset-all.txt has this name).
        $copyExclude += 'ipset-all.txt'
        Write-Log ("IPSet mode is '{0}': preserving the local lists\ipset-all.txt." -f $ipsetMode)
    }
    $extra = @('/XD') + $ExcludeDirs + @('/XF') + $copyExclude
    $rc = Invoke-Robocopy -Source $srcRoot -Destination $Root -ExtraArgs $extra
    $copyAttempt = 1
    while (-not (Test-RobocopyResult -Code $rc) -and $copyAttempt -lt 3) {
        Write-Log ("File copy attempt {0} failed (robocopy exit {1}); retrying in 2 s." -f $copyAttempt, $rc) 'WARN'
        Start-Sleep -Seconds 2
        $rc = Invoke-Robocopy -Source $srcRoot -Destination $Root -ExtraArgs $extra
        $copyAttempt++
    }
    $copyOk = Test-RobocopyResult -Code $rc
    if (-not $copyOk) {
        Write-Log ("File copy failed, robocopy exit code {0}." -f $rc) 'ERROR'
    } else {
        foreach ($lastFile in $LastFiles) {
            $srcFile = Join-Path $srcRoot $lastFile.Source
            $dstFile = Join-Path $Root $lastFile.Target
            if (-not (Test-Path -LiteralPath $srcFile)) {
                Write-Log ("Not present in the release, keeping the local copy: {0}" -f $lastFile.Source) 'WARN'
                continue
            }
            if (-not (Copy-WithRetry -Source $srcFile -Destination $dstFile)) {
                $copyOk = $false
                break
            }
        }
    }

    if (-not $copyOk) {
        $savedImage    = Read-RegistryValue -Name 'ImagePath'
        $savedStrategy = Read-RegistryValue -Name 'zapret-discord-youtube'
        $rbKey = $null
        if ($aiActive) { $rbKey = $aiKey }
        $rbOk = Invoke-Rollback -BackupPath $backupPath -WasRunning ([bool]$stopInfo.WasRunning) `
            -ServiceWasMissing (-not [bool]$stopInfo.Present) -SavedImagePath $savedImage `
            -SavedStrategy $savedStrategy -AiKey $rbKey
        if ($rbOk) {
            Write-UpdateState 'rolled-back' $localV $latestV $backupPath 'file copy failed, rolled back'
        } else {
            Write-UpdateState 'failed' $localV $latestV $backupPath 'file copy failed and rollback failed'
        }
        Write-Report 'Update failed: file copy error (see log).'
        return 1
    }
    Write-Log 'Files copied.'

    # 6. start the service again (only if it was running before; recreate it
    #    when it was missing but a saved ImagePath exists)
    $startOk = $true
    if ($stopInfo.Present -and $stopInfo.WasRunning) {
        $startOk = Start-ZapretService
    } elseif (-not $stopInfo.Present) {
        $savedImage    = Read-RegistryValue -Name 'ImagePath'
        $savedStrategy = Read-RegistryValue -Name 'zapret-discord-youtube'
        if (-not [string]::IsNullOrWhiteSpace($savedImage)) {
            if (Restore-ZapretService -ImagePath $savedImage -Strategy $savedStrategy) {
                $startOk = Start-ZapretService
            } else {
                Write-Log 'The zapret service could not be recreated from the saved ImagePath.' 'ERROR'
                $startOk = $false
            }
        } else {
            Write-Log 'zapret was not installed before and no ImagePath is saved; not starting it.' 'WARN'
        }
    } else {
        Write-Log 'zapret was not running before the update; leaving it stopped.'
    }

    if (-not $startOk) {
        $savedImage    = Read-RegistryValue -Name 'ImagePath'
        $savedStrategy = Read-RegistryValue -Name 'zapret-discord-youtube'
        $rbKey = $null
        if ($aiActive) { $rbKey = $aiKey }
        $rbOk = Invoke-Rollback -BackupPath $backupPath -WasRunning ([bool]$stopInfo.WasRunning) `
            -ServiceWasMissing (-not [bool]$stopInfo.Present) -SavedImagePath $savedImage `
            -SavedStrategy $savedStrategy -AiKey $rbKey
        if ($rbOk) {
            Write-UpdateState 'rolled-back' $localV $latestV $backupPath 'service start failed, rolled back'
        } else {
            Write-UpdateState 'failed' $localV $latestV $backupPath 'service start failed and rollback failed'
        }
        Write-Report 'Update failed: the zapret service could not be started (see log).'
        return 1
    }

    # 7. reapply the AI region bypass with the NEW script
    if ($aiActive) {
        $rc = Invoke-AiScript -AiAction 'apply' -Key $aiKey
        if ($rc -ne 0) {
            Write-Log 'Reapplying the AI region bypass failed, rolling back.' 'ERROR'
            $savedImage    = Read-RegistryValue -Name 'ImagePath'
            $savedStrategy = Read-RegistryValue -Name 'zapret-discord-youtube'
            $rbOk = Invoke-Rollback -BackupPath $backupPath -WasRunning ([bool]$stopInfo.WasRunning) `
                -ServiceWasMissing (-not [bool]$stopInfo.Present) -SavedImagePath $savedImage `
                -SavedStrategy $savedStrategy -AiKey $aiKey
            if ($rbOk) {
                Write-UpdateState 'rolled-back' $localV $latestV $backupPath 'AI apply failed, rolled back'
            } else {
                Write-UpdateState 'failed' $localV $latestV $backupPath 'AI apply failed and rollback failed'
            }
            Write-Report 'Update failed: AI region bypass could not be reapplied (see log).'
            return 1
        }
    }

    # 8. record the result
    $message = ("updated {0} -> {1}" -f $localV, $latestV)
    Write-UpdateState 'updated' $localV $latestV $backupPath $message
    Write-Log 'Update completed successfully.'
    Write-Report ("Status        : updated ({0} -> {1})" -f $localV, $latestV)
    return 0
}

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

function Invoke-CheckAction {
    # Report only: never modifies anything, works without admin rights.
    $localV = Get-LocalVersion
    Write-Report ("Local version : {0}" -f $localV)
    $release = Get-LatestRelease
    if ($null -eq $release) {
        Write-Report 'Latest version: unavailable (network error)'
        Write-Report 'Status        : check failed'
        Write-Log 'Update check failed (network/API error).'
        return 0
    }
    $latestV = Normalize-Tag $release.Tag
    Write-Report ("Latest version: {0}" -f $latestV)
    $cmp = Compare-SemVer -A $release.SemVer -B (ConvertTo-SemVer $localV)
    if ($cmp -le 0) {
        Write-Report 'Status        : up to date'
        Write-Log ("Check: local {0}, latest {1} - up to date." -f $localV, $latestV)
    } else {
        Write-Report 'Status        : update available'
        Write-Log ("Check: update available ({0} -> {1})." -f $localV, $latestV)
    }
    return 0
}

function Invoke-StatusAction {
    # Local report, no admin, no writes; network is tried but optional.
    $localV = Get-LocalVersion
    Write-Report ("Local version : {0}" -f $localV)

    $release = $null
    try { $release = Get-LatestRelease } catch { $release = $null }
    if ($null -ne $release) {
        Write-Report ("Latest version: {0}" -f (Normalize-Tag $release.Tag))
    } else {
        Write-Report 'Latest version: unavailable (network error)'
    }

    $taskState = 'absent'
    try {
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        if ($null -ne $task) { $taskState = 'present' }
    } catch {
        $taskState = 'absent'
    }
    Write-Report ("Scheduled task: {0} ({1})" -f $taskState, $TaskName)

    $st = Read-UpdateState
    if ($null -eq $st) {
        Write-Report 'Last update   : no state recorded yet'
    } else {
        Write-Report ("Last update   : {0} at {1} - {2}" -f $st.lastResult, $st.lastCheck, $st.message)
    }
    Write-Log 'Status reported.'
    return 0
}

function Invoke-InstallAction {
    if (-not $DryRun) {
        if (-not (Test-Admin)) {
            Write-Log 'Administrator rights are required to install updates.' 'ERROR'
            Write-Report '[ERROR] Administrator rights are required. Run service.bat as administrator.'
            return 1
        }
    } else {
        Write-Log 'Dry run requested: admin rights are not required.'
    }
    return (Invoke-UpdateFlow -IsAuto $false)
}

function Invoke-AutoAction {
    if (-not (Test-Admin)) {
        Write-Log 'Administrator rights are required for the automatic update.' 'ERROR'
        return 1
    }
    return (Invoke-UpdateFlow -IsAuto $true)
}

function Invoke-InstallTaskAction {
    if (-not (Test-Admin)) {
        Write-Log 'Administrator rights are required to register the scheduled task.' 'ERROR'
        Write-Report '[ERROR] Administrator rights are required.'
        return 1
    }
    try {
        $argText = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action auto -Quiet' -f $ScriptPath
        $trigger   = New-ScheduledTaskTrigger -AtStartup
        $trigger.Delay = 'PT2M'
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -StartWhenAvailable -MultipleInstances IgnoreNew `
            -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
        $actionDef = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argText
        Register-ScheduledTask -TaskName $TaskName -Action $actionDef -Trigger $trigger `
            -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
        $check = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        if ($null -eq $check) { throw 'the task was not found after registration' }
        Write-Log ("Scheduled task registered: {0}" -f $TaskName)
        Write-Report ("Scheduled task registered: {0}" -f $TaskName)
        return 0
    } catch {
        Write-Log ("Failed to register the scheduled task: {0}" -f $_.Exception.Message) 'ERROR'
        Write-Report ("[ERROR] Failed to register the scheduled task: {0}" -f $_.Exception.Message)
        return 1
    }
}

function Invoke-RemoveTaskAction {
    if (-not (Test-Admin)) {
        Write-Log 'Administrator rights are required to remove the scheduled task.' 'ERROR'
        Write-Report '[ERROR] Administrator rights are required.'
        return 1
    }
    $existing = $null
    try { $existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop } catch { $existing = $null }
    if ($null -eq $existing) {
        Write-Log 'Scheduled task is not registered (nothing to remove).'
        Write-Report 'Scheduled task is not registered (nothing to remove).'
        return 0
    }
    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop | Out-Null
        Write-Log ("Scheduled task removed: {0}" -f $TaskName)
        Write-Report ("Scheduled task removed: {0}" -f $TaskName)
        return 0
    } catch {
        Write-Log ("Failed to remove the scheduled task: {0}" -f $_.Exception.Message) 'ERROR'
        Write-Report ("[ERROR] Failed to remove the scheduled task: {0}" -f $_.Exception.Message)
        return 1
    }
}

function Get-ExitCode {
    # Action functions return [int] as their last statement; tolerate any
    # stray pipeline output that may have been emitted before it.
    param($Value)
    if ($null -eq $Value) { return 0 }
    $code = $null
    if ($Value -is [int]) {
        $code = $Value
    } else {
        try {
            foreach ($item in @($Value)) {
                if ($item -is [int]) { $code = $item }
            }
        } catch { }
    }
    if ($null -eq $code) { return 0 }
    return $code
}

# ---------------------------------------------------------------------------
# Entry point: single instance mutex, dispatch, cleanup
# ---------------------------------------------------------------------------

$script:TempDir = $null
$mutex     = $null
$acquired  = $false
$exitCode  = 0

try {
    try {
        $mutex = New-Object System.Threading.Mutex($false, $MutexName)
        try {
            $acquired = $mutex.WaitOne(0)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true   # a previous instance died while holding it
        }
    } catch {
        $acquired = $false
    }

    if (-not $acquired) {
        Write-Log 'Another updater instance is already running, exiting.'
        exit 0
    }

    Write-Log ("=== tropa-autoupdate: action={0} force={1} dryRun={2} quiet={3} ===" -f `
        $Action, [bool]$Force, [bool]$DryRun, [bool]$Quiet)

    switch ($Action) {
        'check'        { $exitCode = Get-ExitCode (Invoke-CheckAction) }
        'status'       { $exitCode = Get-ExitCode (Invoke-StatusAction) }
        'install-task' { $exitCode = Get-ExitCode (Invoke-InstallTaskAction) }
        'remove-task'  { $exitCode = Get-ExitCode (Invoke-RemoveTaskAction) }
        'install'      { $exitCode = Get-ExitCode (Invoke-InstallAction) }
        'auto'         { $exitCode = Get-ExitCode (Invoke-AutoAction) }
        default        {
            Write-Log ("Unknown action: {0}" -f $Action) 'ERROR'
            $exitCode = 1
        }
    }
} catch {
    Write-Log ("Unexpected error: {0}" -f $_.Exception.Message) 'ERROR'
    $exitCode = 1
} finally {
    if ($null -ne $script:TempDir -and (Test-Path -LiteralPath $script:TempDir)) {
        Remove-Item -LiteralPath $script:TempDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log 'Temporary update directory removed.'
    }
    if ($null -ne $mutex) {
        if ($acquired) {
            try { $mutex.ReleaseMutex() } catch { }
        }
        try { $mutex.Dispose() } catch { }
    }
}

exit $exitCode
