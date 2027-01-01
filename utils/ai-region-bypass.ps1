<#
    AI Region Bypass for zapret-discord-youtube (service.bat menu option 13)

    Problem: AI services deny access from Russian IPs:
        - Google: 400 User location is not supported / UNSUPPORTED_LOCATION
          (Antigravity, Gemini, AI Studio backend hosts)
        - OpenAI/ChatGPT: HTTP 403 on chatgpt.com / auth.openai.com / api.openai.com
        - Anthropic/Claude: claude.ai redirects to app-unavailable-in-region
        - xAI/Grok: HTTP 403 on grok.com / x.ai
        - Microsoft Copilot: HTTP 403 on copilot.microsoft.com

    Solution: route ONLY the AI domains listed below through a Smart DNS
    SNI relay (TLS is passed through untouched, certificate stays genuine).
    Everything else (other sign-ins, banking, etc.) keeps going direct.

    Variants:
      - NRPT + DoH: per-domain Name Resolution Policy rules point to a DoH
        server; the provider returns a relay IP. Dynamic, no hosts changes,
        but browsers with built-in Secure DNS (DoH) may bypass NRPT.
      - Hosts: static mapping of the domains to a known relay IP. Works for
        every app and browser, but the relay IP is fixed.

    Tested with Windows PowerShell 5.1. Requires administrator rights.

    Non-interactive actions (used by utils/tropa-autoupdate.ps1 and service.bat):
      -Action status       print the current state key (no admin required)
      -Action disable      remove the active bypass (admin required)
      -Action apply -Key <provider>  reapply a variant (admin required)
      -Action diagnostics  print diagnostics without the interactive menu
      -Action menu         the interactive menu below (default)
#>

param(
  [ValidateSet('menu','status','apply','disable','diagnostics')]
  [string]$Action = 'menu',
  [string]$Key,
  [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

$ScriptDir         = Split-Path -Parent $MyInvocation.MyCommand.Path
$StateFile         = Join-Path $ScriptDir 'ai-region.state'
$HostsFile         = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$HostsBackup       = Join-Path $ScriptDir 'ai-region.hosts.backup'
$HostsBegin        = '# >>> zapret-ai-region-begin >>>'
$HostsEnd          = '# <<< zapret-ai-region-end <<<'
$NrptCommentPrefix = 'zapret-ai-region'

# Core domains: Google AI endpoints (Antigravity gate hosts, Gemini web/RPC, AI Studio, Labs).
# All of them were verified against both DoH providers and/or the relays by SNI.
$Domains = @(
    # Gate hosts: server-side location check (HTTP 400)
    'cloudcode-pa.googleapis.com'
    'daily-cloudcode-pa.googleapis.com'
    'generativelanguage.googleapis.com'
    'aicode.googleapis.com'
    # Gemini web / RPC backends (missing geminiweb-pa.* keeps Gemini web broken)
    'gemini.google.com'
    'gemini.google'
    'gemini.gstatic.com'
    'geminiweb-pa.clients6.google.com'
    'geminiweb-pa.clients.google.com'
    'geminiweb-pa.googleapis.com'
    'bard.google.com'
    'proactivebackend-pa.googleapis.com'
    'robinfrontend-pa.googleapis.com'
    'waa-pa.clients6.google.com'
    'geller-pa.googleapis.com'
    'geller-pa.clients6.google.com'
    'speechs3proto2-pa.googleapis.com'
    'assistant-s3-pa.googleapis.com'
    # AI Studio / makersuite
    'aistudio.google.com'
    'ai.google.dev'
    'ai.studio'
    'makersuite.google.com'
    'alkalimakersuite-pa.googleapis.com'
    'alkalicore-pa.clients6.google.com'
    'alkalicore-pa.googleapis.com'
    'alkalimakersuite-pa.clients6.google.com'
    'webchannel-alkalimakersuite-pa.clients6.google.com'
    'aisandbox-pa.googleapis.com'
    # Google Labs and related AI services
    'notebooklm.google.com'
    'notebooklm.google'
    'jules.google.com'
    'labs.google'
    'flow.google.com'
    'stitch.withgoogle.com'
    'aitestkitchen.withgoogle.com'
    'generativeai.google'
    'deepmind.google'
    'deepmind.com'
    'aiplatform.googleapis.com'
)

# Google sign-in / session / supporting API hosts for Gemini web.
# Google ties the signed-in session to the region it sees on the auth hosts: if
# accounts.google.com goes direct from a Russian IP while gemini.google.com goes via
# the relay, Gemini web still answers "Gemini is not available in your region (1060)".
# MagicDNS substitutes all of these, so MagicDNS variants (NRPT + Hosts) route them
# together with Gemini. They are NOT added to the Pereval variants: Pereval does not
# substitute them in DoH mode, and its relay is not meant for Google sign-in.
$GeminiSessionDomains = @(
    'accounts.google.com'
    'oauth2.googleapis.com'
    'www.googleapis.com'
    'firebaseinstallations.googleapis.com'
    'apis.google.com'
    'ogs.google.com'
    'people-pa.clients6.google.com'
    'peoplestack-pa.clients6.google.com'
    'notifications-pa.googleapis.com'
    'assistantfrontend-pa.googleapis.com'
    'lamssettings-pa.googleapis.com'
    'taskassist-pa.googleapis.com'
    'play.google.com'
    's-aiplatform.googleapis.com'
)

# OpenAI / ChatGPT hosts. chatgpt.com, auth.openai.com, api.openai.com, platform.openai.com
# and cdn.platform.openai.com answer HTTP 403 from Russian IPs; through the relay they work.
# NOT routed (verified working direct): openai.com, oaistatic.com, oaiusercontent.com,
# auth0.com, auth0.openai.com, ab.chatgpt.com, challenges.cloudflare.com,
# files.oaiusercontent.com, persistent.oaistatic.com.
$OpenAiDomains = @(
    'chatgpt.com'
    'auth.openai.com'
    'api.openai.com'
    'platform.openai.com'
    'cdn.platform.openai.com'
)

# Anthropic / Claude hosts. From RU IPs claude.ai redirects to
# claude.com/app-unavailable-in-region. claude.com and anthropic.com also work
# direct, but are routed too so the whole service stays on one side of the relay.
# s-cdn.anthropic.com (images) answers 403 direct; via the relay it serves them.
# Note: claude.ai may show a Cloudflare challenge on first load; browsers pass
# it automatically. NOT routed (verified): assets-proxy.anthropic.com and
# claudeusercontent.com (work direct), sentry.io, statsig.anthropic.com (no DNS).
$ClaudeDomains = @(
    'claude.ai'
    'claude.com'
    'anthropic.com'
    'api.anthropic.com'
    's-cdn.anthropic.com'
)

# xAI / Grok hosts. grok.com and x.ai answer HTTP 403 from Russian IPs.
# NOT routed (verified working direct): x.com, grok.x.ai, www.grok.com.
$GrokDomains = @(
    'grok.com'
    'x.ai'
    'api.x.ai'
)

# Other AI services blocked from RU. copilot.microsoft.com answers 403 direct;
# via the relay it redirects to copilot.com, which works direct.
# NOT routed (verified): deepseek.com, chat.deepseek.com, mistral.ai (work direct);
# meta.ai (relay does not forward it); perplexity.ai (Cloudflare challenge,
# undecided - works direct in some browsers).
$OtherAiDomains = @(
    'copilot.microsoft.com'
)

# Membership set for Google domains (used to classify resolved IPs in diagnostics).
$GoogleDomainSet = @{}
foreach ($d in (@($Domains) + @($GeminiSessionDomains))) { $GoogleDomainSet[$d] = $true }

$Providers = [ordered]@{
    'nrpt-pereval' = @{
        Label       = 'NRPT + DoH: Pereval'
        Mode        = 'nrpt'
        DohIp       = '153.80.200.170'
        DohTemplate = 'https://free.pereval.top/dns-query'
        Relay       = '144.31.159.229'
    }
    'nrpt-magicdns' = @{
        Label        = 'NRPT + DoH: MagicDNS'
        Mode         = 'nrpt'
        DohIp        = '217.144.190.216'
        DohTemplate  = 'https://dns.magicdns.ru/dns-query'
        Relay        = '217.144.190.216'
        ExtraDomains = $GeminiSessionDomains
    }
    'hosts-pereval' = @{
        Label = 'Hosts: Pereval relay'
        Mode  = 'hosts'
        Relay = '144.31.159.229'
    }
    'hosts-magicdns-se' = @{
        Label        = 'Hosts: MagicDNS SE'
        Mode         = 'hosts'
        Relay        = '217.144.190.216'
        ExtraDomains = $GeminiSessionDomains
    }
    'hosts-magicdns-fi' = @{
        Label        = 'Hosts: MagicDNS FI'
        Mode         = 'hosts'
        Relay        = '109.120.187.249'
        ExtraDomains = $GeminiSessionDomains
    }
}

$OurDohAddresses = @('153.80.200.170', '217.144.190.216', '109.120.187.249')
$OurDohTemplates = @('https://free.pereval.top/dns-query', 'https://dns.magicdns.ru/dns-query')
$KnownRelays     = @('144.31.159.229', '217.144.190.216', '109.120.187.249')
$GoogleCidrs     = @(
    '64.233.160.0/19', '66.102.0.0/20', '66.249.64.0/19', '72.14.192.0/18', '74.125.0.0/16',
    '108.177.0.0/17', '142.250.0.0/15', '172.217.0.0/16', '172.253.0.0/16', '173.194.0.0/16',
    '209.85.128.0/17', '216.58.192.0/19', '216.239.32.0/19'
)

# ---------------------------------------------------------------------------
# Basic helpers
# ---------------------------------------------------------------------------

function Write-Green  { param([string]$Text) Write-Host $Text -ForegroundColor Green }
function Write-Red    { param([string]$Text) Write-Host $Text -ForegroundColor Red }
function Write-Yellow { param([string]$Text) Write-Host $Text -ForegroundColor Yellow }
function Write-Cyan   { param([string]$Text) Write-Host $Text -ForegroundColor Cyan }

function Test-Admin {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Wait-Key {
    Write-Host ''
    [void](Read-Host '  Press Enter to continue')
}

function Clear-DnsCache {
    try {
        Clear-DnsClientCache -Confirm:$false -ErrorAction Stop | Out-Null
    } catch {
        try { & ipconfig /flushdns | Out-Null } catch { }
    }
}

function Read-StateKey {
    if (Test-Path -LiteralPath $StateFile) {
        $line = Get-Content -LiteralPath $StateFile -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($line) { return $line.Trim() }
    }
    return 'disabled'
}

function Write-StateKey {
    param([string]$Key)
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($StateFile, ($Key + "`r`n"), $enc)
}

# ---------------------------------------------------------------------------
# Network / IP helpers
# ---------------------------------------------------------------------------

function Resolve-A {
    param([string]$Name)
    $ips = @()
    try {
        $ips = @([System.Net.Dns]::GetHostAddresses($Name) |
            Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
            ForEach-Object { $_.IPAddressToString })
    } catch { }
    return @($ips | Where-Object { $_ } | Select-Object -Unique)
}

function Test-IpInCidr {
    param([string]$Ip, [string]$Cidr)
    try {
        $parts = $Cidr.Split('/')
        $ipB   = [System.Net.IPAddress]::Parse($Ip).GetAddressBytes()
        $netB  = [System.Net.IPAddress]::Parse($parts[0]).GetAddressBytes()
        $bits  = [int]$parts[1]
        $full  = [math]::Floor($bits / 8)
        $rem   = $bits % 8
        for ($i = 0; $i -lt $full; $i++) {
            if ($ipB[$i] -ne $netB[$i]) { return $false }
        }
        if ($rem -gt 0) {
            $mask = [byte](256 - [int][math]::Pow(2, 8 - $rem))
            if (($ipB[$full] -band $mask) -ne ($netB[$full] -band $mask)) { return $false }
        }
        return $true
    } catch {
        return $false
    }
}

function Test-GoogleIp {
    param([string]$Ip)
    foreach ($cidr in $GoogleCidrs) {
        if (Test-IpInCidr -Ip $Ip -Cidr $cidr) { return $true }
    }
    return $false
}

# True when $Ip counts as a relay address for $Domain:
#  - any known relay IP always counts;
#  - for Google domains the DoH provider may return a relay IP outside
#    $KnownRelays, so any non-Google IP counts as a relay for them.
function Test-RelayIpFor {
    param([string]$Ip, [string]$Domain)
    if ($KnownRelays -contains $Ip) { return $true }
    if ($GoogleDomainSet.ContainsKey($Domain) -and -not (Test-GoogleIp -Ip $Ip)) { return $true }
    return $false
}

function Test-TcpPort {
    param([string]$Ip, [int]$Port = 443, [int]$TimeoutMs = 4000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $addr = [System.Net.IPAddress]::Parse($Ip)
        $iar  = $client.BeginConnect($addr, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        try { $client.Close() } catch { }
    }
}

function Invoke-CurlProbe {
    param([string]$Domain, [string]$Ip)
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    if (-not $curl) { return 'curl.exe not found' }
    try {
        $out  = & $curl.Source --silent --show-error --max-time 8 --output NUL --write-out 'HTTP %{http_code} ssl=%{ssl_verify_result} connect=%{time_connect}s' --resolve "$($Domain):443:$Ip" "https://$Domain/" 2>&1
        $code = $LASTEXITCODE
        return ("{0} (exit {1})" -f (($out | Out-String).Trim()), $code)
    } catch {
        return "curl failed: $($_.Exception.Message)"
    }
}

# ---------------------------------------------------------------------------
# Provider domain lists
# ---------------------------------------------------------------------------

function Get-ProviderDomains {
    param([hashtable]$Provider)
    $list = @($Domains)
    if ($Provider.ContainsKey('ExtraDomains')) { $list += @($Provider.ExtraDomains) }
    $list += @($OpenAiDomains)
    $list += @($ClaudeDomains)
    $list += @($GrokDomains)
    $list += @($OtherAiDomains)
    return @($list | Select-Object -Unique)
}

function Test-ConfigOutdated {
    param([string]$StateKey)
    if (-not $Providers.Contains($StateKey)) { return $false }
    $provider = $Providers[$StateKey]
    $expected = @(Get-ProviderDomains -Provider $provider)

    if ($provider.Mode -eq 'hosts') {
        if (-not (Test-Path -LiteralPath $HostsFile)) { return $false }
        $content = [System.IO.File]::ReadAllText($HostsFile)
        if (-not ($content.Contains($HostsBegin) -and $content.Contains($HostsEnd))) { return $false }
        foreach ($d in $expected) {
            if ($content -notmatch ("(?m)^\S+\s+" + [regex]::Escape($d) + "\s*$")) { return $true }
        }
        return $false
    }

    $rules = @(Get-AiNrptRules | Where-Object { $_.Comment -eq "$NrptCommentPrefix/$StateKey" })
    $names = @($rules | ForEach-Object { $_.Namespace })
    foreach ($d in $expected) {
        if ($names -notcontains $d) { return $true }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Hosts file block
# ---------------------------------------------------------------------------

function Test-HostsBlock {
    if (-not (Test-Path -LiteralPath $HostsFile)) { return $false }
    $content = [System.IO.File]::ReadAllText($HostsFile)
    return ($content.Contains($HostsBegin) -and $content.Contains($HostsEnd))
}

function Remove-HostsBlock {
    if (-not (Test-Path -LiteralPath $HostsFile)) { return $false }
    $content = [System.IO.File]::ReadAllText($HostsFile)
    $pattern = '(?ms)^' + [regex]::Escape($HostsBegin) + '\r?\n.*?^' + [regex]::Escape($HostsEnd) + '\r?\n?'
    if ($content -notmatch $pattern) { return $false }
    $newContent = [regex]::Replace($content, $pattern, '')
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($HostsFile, $newContent, $enc)
    return $true
}

function Add-HostsBlock {
    param([string]$Relay, [string[]]$HostDomains)
    $content = ''
    if (Test-Path -LiteralPath $HostsFile) {
        if (-not (Test-Path -LiteralPath $HostsBackup)) {
            Copy-Item -LiteralPath $HostsFile -Destination $HostsBackup -Force
        }
        $content = [System.IO.File]::ReadAllText($HostsFile)
    }
    if ($content.Length -gt 0 -and -not $content.EndsWith("`n")) { $content += "`r`n" }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($content)
    [void]$sb.Append($HostsBegin + "`r`n")
    [void]$sb.Append("# Managed by service.bat (AI Region Bypass). Do not edit lines inside this block.`r`n")
    [void]$sb.Append("# Relay: $Relay`r`n")
    foreach ($d in $HostDomains) {
        [void]$sb.Append("$Relay $d`r`n")
    }
    [void]$sb.Append($HostsEnd + "`r`n")

    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($HostsFile, $sb.ToString(), $enc)
}

# ---------------------------------------------------------------------------
# NRPT rules and DoH templates
# ---------------------------------------------------------------------------

function Get-AiNrptRules {
    $rules = @()
    try {
        $rules = @(Get-DnsClientNrptRule -ErrorAction SilentlyContinue |
            Where-Object { $_.Comment -like "$NrptCommentPrefix*" })
    } catch { }
    return $rules
}

function Get-DohEntry {
    param([string]$Ip)
    try {
        return (Get-DnsClientDohServerAddress -ServerAddress $Ip -ErrorAction SilentlyContinue | Select-Object -First 1)
    } catch {
        return $null
    }
}

function Ensure-DohEntry {
    param([string]$Ip, [string]$Template)
    $existing = Get-DohEntry -Ip $Ip
    if ($existing) {
        $same = ($existing.DohTemplate -eq $Template) -and [bool]$existing.AutoUpgrade -and (-not [bool]$existing.AllowFallbackToUdp)
        if ($same) { return }
        try {
            Set-DnsClientDohServerAddress -ServerAddress $Ip -DohTemplate $Template -AllowFallbackToUdp $false -AutoUpgrade $true -Confirm:$false -ErrorAction Stop | Out-Null
            return
        } catch {
            try { Remove-DnsClientDohServerAddress -ServerAddress $Ip -Confirm:$false -ErrorAction SilentlyContinue | Out-Null } catch { }
            Add-DnsClientDohServerAddress -ServerAddress $Ip -DohTemplate $Template -AllowFallbackToUdp $false -AutoUpgrade $true -Confirm:$false -ErrorAction Stop | Out-Null
            return
        }
    }
    Add-DnsClientDohServerAddress -ServerAddress $Ip -DohTemplate $Template -AllowFallbackToUdp $false -AutoUpgrade $true -Confirm:$false -ErrorAction Stop | Out-Null
}

function Add-NrptRules {
    param([string]$Key, [string]$DnsIp, [string[]]$RuleDomains)
    foreach ($d in $RuleDomains) {
        Add-DnsClientNrptRule -Namespace $d -NameServers @($DnsIp) -Comment "$NrptCommentPrefix/$Key" -DisplayName "zapret AI region ($Key)" -Confirm:$false -ErrorAction Stop | Out-Null
    }
}

function Remove-OurDohEntries {
    $removed = $false
    foreach ($ip in $OurDohAddresses) {
        $entry = Get-DohEntry -Ip $ip
        if ($entry -and ($OurDohTemplates -contains $entry.DohTemplate)) {
            try {
                Remove-DnsClientDohServerAddress -ServerAddress $ip -Confirm:$false -ErrorAction Stop | Out-Null
                $removed = $true
            } catch { }
        }
    }
    return $removed
}

# ---------------------------------------------------------------------------
# Apply / cleanup
# ---------------------------------------------------------------------------

function Clear-AiRegion {
    $changed = $false
    if (Remove-HostsBlock) { $changed = $true }

    $rules = @(Get-AiNrptRules)
    foreach ($rule in $rules) {
        try {
            Remove-DnsClientNrptRule -Name $rule.Name -Force -Confirm:$false -ErrorAction Stop | Out-Null
            $changed = $true
        } catch { }
    }

    if (Remove-OurDohEntries) { $changed = $true }
    if ($changed) { Clear-DnsCache }
    return $changed
}

function Test-Applied {
    param([hashtable]$Provider)
    Clear-DnsCache
    Start-Sleep -Milliseconds 400

    # Validate one Google AI domain and one OpenAI domain: both must go via the relay.
    $checkDomains = @('cloudcode-pa.googleapis.com', 'chatgpt.com')

    foreach ($checkDomain in $checkDomains) {
        $ips = @(Resolve-A -Name $checkDomain)
        if ($ips.Count -eq 0) {
            return @{ Ok = $false; Message = "System resolver returned no IPv4 address for $checkDomain" }
        }

        if ($Provider.Mode -eq 'hosts') {
            if ($ips -notcontains $Provider.Relay) {
                return @{ Ok = $false; Message = "$checkDomain resolves to $($ips -join ', ') instead of relay $($Provider.Relay)" }
            }
            if (-not (Test-TcpPort -Ip $Provider.Relay)) {
                return @{ Ok = $false; Message = "Relay $($Provider.Relay) is not reachable on TCP 443" }
            }
            continue
        }

        $relayIps = @($ips | Where-Object { Test-RelayIpFor -Ip $_ -Domain $checkDomain })
        if ($relayIps.Count -eq 0) {
            return @{ Ok = $false; Message = "$checkDomain resolves to $($ips -join ', '); NRPT + DoH is not active" }
        }
        $tcpOk = $false
        foreach ($rip in $relayIps) {
            if (Test-TcpPort -Ip $rip) { $tcpOk = $true; break }
        }
        if (-not $tcpOk) {
            return @{ Ok = $false; Message = "$checkDomain -> $($relayIps -join ', '), but TCP 443 is not reachable on the relay" }
        }
    }

    return @{ Ok = $true; Message = "$($checkDomains -join ' and ') -> relay, TCP 443 OK" }
}

function Write-ApplyNotes {
    param([hashtable]$Provider)
    if ($Provider.Mode -eq 'nrpt') {
        Write-Host '  Note: Chrome / Edge / Yandex Browser with built-in "Secure DNS" (DoH) may ignore'
        Write-Host '        NRPT rules. If the error remains, switch to one of the Hosts variants.'
    } else {
        Write-Host '  Note: the hosts variant uses a fixed relay IP. If it stops working later,'
        Write-Host '        try another Hosts variant or an NRPT + DoH variant from this menu.'
    }
}

function Invoke-Apply {
    param([string]$Key)
    $p = $Providers[$Key]
    $domains = @(Get-ProviderDomains -Provider $p)

    Write-Host ''
    Write-Cyan "Applying: $($p.Label) ($($domains.Count) domains)"
    try {
        [void](Clear-AiRegion)

        if ($p.Mode -eq 'hosts') {
            Add-HostsBlock -Relay $p.Relay -HostDomains $domains
        } else {
            Ensure-DohEntry -Ip $p.DohIp -Template $p.DohTemplate
            Add-NrptRules -Key $Key -DnsIp $p.DohIp -RuleDomains $domains
        }

        $result = Test-Applied -Provider $p
        if ($result.Ok) {
            Write-StateKey -Key $Key
            Write-Host ''
            Write-Green "Applied: $($p.Label)"
            Write-Host "  Check: $($result.Message)"
            Write-Host ''
            Write-Host '  Restart your browser (gemini.google.com, chatgpt.com, claude.ai, grok.com)'
            Write-Host '  and Antigravity / agy CLI.'
            Write-ApplyNotes -Provider $p
            if ($p.ContainsKey('ExtraDomains')) {
                Write-Host '  Google sign-in/session hosts (accounts.google.com, oauth2, www.googleapis.com, ...)'
                Write-Host '  are routed via the same relay, so Google does not pin the Gemini session to RU (1060).'
                Write-Host '  If error 1060 remains: fully restart the browser, sign out and sign in again'
                Write-Host '  (now via the relay), or test in a clean browser profile / another Google account.'
            } else {
                Write-Host '  Note: Google sign-in hosts (accounts.google.com) stay direct in this variant.'
                Write-Host '  For Gemini web in a browser prefer a MagicDNS variant: it also routes the'
                Write-Host '  sign-in/session hosts, otherwise Google may keep answering 1060.'
            }
            Write-Host '  Claude may show a Cloudflare challenge on first load; browsers pass it automatically.'
            Write-Host '  Account-level limits (402 / ineligible / quota / account country) are not fixed by this.'
            return $true
        } else {
            Write-Red "Validation failed: $($result.Message)"
            [void](Clear-AiRegion)
            Write-StateKey -Key 'disabled'
            Write-Yellow 'Changes were reverted. Try another variant (another provider or a Hosts variant).'
            return $false
        }
    } catch {
        Write-Red "Failed to apply $($p.Label): $($_.Exception.Message)"
        try { [void](Clear-AiRegion) } catch { }
        try { Write-StateKey -Key 'disabled' } catch { }
        Write-Yellow 'Changes were reverted. Try another variant.'
        return $false
    }
}

function Invoke-Disable {
    Write-Host ''
    try {
        $changed = Clear-AiRegion
        Write-StateKey -Key 'disabled'
        if ($changed) {
            Write-Green 'AI region bypass disabled. Hosts block, NRPT rules and DoH entries were removed.'
        } else {
            Write-Yellow 'No active AI region bypass artifacts were found. State is set to disabled.'
        }
        Write-Host '  Restart the browser to clear cached connections.'
        return $true
    } catch {
        Write-Red "Failed to disable: $($_.Exception.Message)"
        return $false
    }
}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------

function Show-Diagnostics {
    Write-Host ''
    Write-Cyan '=== AI Region Bypass diagnostics ==='

    $stateKey   = Read-StateKey
    $stateLabel = 'disabled'
    if ($Providers.Contains($stateKey)) { $stateLabel = $Providers[$stateKey].Label }
    $hostsState = 'absent'
    if (Test-HostsBlock) { $hostsState = 'present' }
    $rules   = @(Get-AiNrptRules)
    $dohList = @()
    foreach ($ip in $OurDohAddresses) {
        $entry = Get-DohEntry -Ip $ip
        if ($entry -and ($OurDohTemplates -contains $entry.DohTemplate)) {
            $dohList += "$ip ($($entry.DohTemplate))"
        }
    }
    $dohState = 'none'
    if ($dohList.Count -gt 0) { $dohState = $dohList -join '; ' }

    Write-Host ("  State file      : {0}" -f $stateLabel)
    Write-Host ("  Hosts block     : {0}" -f $hostsState)
    Write-Host ("  NRPT rules      : {0}" -f $rules.Count)
    Write-Host ("  Our DoH entries : {0}" -f $dohState)
    Write-Host ''
    Write-Host '  Name resolution for key domains (system resolver):'

    $probeDomains = @(
        'cloudcode-pa.googleapis.com',
        'daily-cloudcode-pa.googleapis.com',
        'generativelanguage.googleapis.com',
        'aicode.googleapis.com',
        'gemini.google.com',
        'geminiweb-pa.clients6.google.com',
        'accounts.google.com',
        'oauth2.googleapis.com',
        'www.googleapis.com',
        'aistudio.google.com',
        'chatgpt.com',
        'auth.openai.com',
        'api.openai.com',
        'claude.ai',
        'api.anthropic.com',
        'grok.com',
        'x.ai',
        'api.x.ai',
        'copilot.microsoft.com'
    )
    foreach ($d in $probeDomains) {
        $ips = @(Resolve-A -Name $d)
        if ($ips.Count -eq 0) {
            Write-Red ("    {0,-40} -> no IPv4 answer" -f $d)
            continue
        }
        $relayIps = @($ips | Where-Object { Test-RelayIpFor -Ip $_ -Domain $d })
        if ($relayIps.Count -gt 0) {
            $tcpOk = $false
            foreach ($rip in $relayIps) {
                if (Test-TcpPort -Ip $rip) { $tcpOk = $true }
            }
            if ($tcpOk) {
                Write-Green ("    {0,-40} -> {1} (relay, TCP 443 OK)" -f $d, ($ips -join ', '))
            } else {
                Write-Red ("    {0,-40} -> {1} (relay, TCP 443 FAILED)" -f $d, ($ips -join ', '))
            }
        } else {
            Write-Yellow ("    {0,-40} -> {1} (direct)" -f $d, ($ips -join ', '))
        }
    }

    Write-Host ''
    Write-Host '  Relay probes (TCP 443 + TLS/HTTP):'
    foreach ($relay in $KnownRelays) {
        if (Test-TcpPort -Ip $relay) {
            $probeGoogle = Invoke-CurlProbe -Domain 'cloudcode-pa.googleapis.com' -Ip $relay
            $probeChat   = Invoke-CurlProbe -Domain 'chatgpt.com' -Ip $relay
            $probeClaude = Invoke-CurlProbe -Domain 'claude.ai' -Ip $relay
            Write-Host ("    {0,-16} TCP 443 OK" -f $relay)
            Write-Host ("      google : {0}" -f $probeGoogle)
            Write-Host ("      chatgpt: {0}" -f $probeChat)
            Write-Host ("      claude : {0}  (HTTP 403 is normal: Cloudflare challenge)" -f $probeClaude)
        } else {
            Write-Red ("    {0,-16} TCP 443 FAILED" -f $relay)
        }
    }

    Write-Host ''
    Write-Host '  DoH servers (TCP 443):'
    foreach ($ip in $OurDohAddresses) {
        if (Test-TcpPort -Ip $ip) {
            Write-Host ("    {0,-16} TCP 443 OK" -f $ip)
        } else {
            Write-Red ("    {0,-16} TCP 443 FAILED" -f $ip)
        }
    }

    Write-Host ''
    Write-Host '  How to read this:'
    Write-Host '    - "direct" means the traffic is NOT going through a relay and the service'
    Write-Host '      will still answer 400/403 or a region page.'
    Write-Host '    - If domains resolve to relay IPs but TCP 443 fails, the relay is down here:'
    Write-Host '      switch to another variant.'
    Write-Host '    - Always restart the browser / Antigravity after changing variants.'
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------

function Show-Menu {
    Clear-Host
    $stateKey   = Read-StateKey
    $stateLabel = 'disabled'
    if ($Providers.Contains($stateKey)) { $stateLabel = $Providers[$stateKey].Label }

    Write-Host '=============================================================='
    Write-Host '  AI REGION BYPASS  (Google AI, ChatGPT, Claude, Grok, Copilot)'
    Write-Host '=============================================================='
    Write-Host ("  Current: {0}" -f $stateLabel)
    if (Test-ConfigOutdated -StateKey $stateKey) {
        Write-Yellow '  NOTE: active configuration was created by an older version and is missing new domains.'
        Write-Yellow '        Re-apply the same option from this menu to update it.'
    }
    Write-Host ''
    Write-Host '  Routed via relay: Google AI (Gemini/AI Studio), ChatGPT, Claude, Grok, Copilot.'
    Write-Host '  MagicDNS variants also route Google sign-in/session hosts (needed for Gemini web).'
    Write-Host ''
    Write-Host '  Dynamic relay: Smart DNS over DoH + NRPT rules'
    foreach ($k in @('nrpt-pereval', 'nrpt-magicdns')) {
        $n = 1; if ($k -eq 'nrpt-magicdns') { $n = 2 }
        $m = ' '; if ($stateKey -eq $k) { $m = '*' }
        $p = $Providers[$k]
        Write-Host ("    {0}. [{1}] {2,-29} {3} -> relay {4}" -f $n, $m, $p.Label, $p.DohTemplate, $p.Relay)
    }
    Write-Host ''
    Write-Host '  Static relay: hosts file mapping (works in any browser/app)'
    $hostsKeys = @('hosts-pereval', 'hosts-magicdns-se', 'hosts-magicdns-fi')
    for ($i = 0; $i -lt $hostsKeys.Count; $i++) {
        $k = $hostsKeys[$i]
        $m = ' '; if ($stateKey -eq $k) { $m = '*' }
        $p = $Providers[$k]
        Write-Host ("    {0}. [{1}] {2,-29} relay {3}" -f ($i + 3), $m, $p.Label, $p.Relay)
    }
    Write-Host ''
    Write-Host '    6. Diagnostics / test'
    Write-Host '    7. Disable AI region bypass (remove hosts / NRPT / DoH changes)'
    Write-Host '    0. Back'
    Write-Host ''
}

function Start-Main {
    if (-not (Test-Admin)) {
        Write-Host '[ERROR] Administrator rights are required.' -ForegroundColor Red
        Write-Host '        Run service.bat as administrator (it elevates itself), then choose option 13.'
        exit 1
    }
    if (-not (Get-Command Add-DnsClientNrptRule -ErrorAction SilentlyContinue)) {
        Write-Yellow 'Warning: DnsClient PowerShell module not found. NRPT variants will not work, Hosts variants still can be used.'
    }
    if (-not (Get-Command Add-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
        Write-Yellow 'Warning: DoH cmdlets not found (Windows 10 1903+ / Windows 11 required). Use Hosts variants.'
    }

    while ($true) {
        Show-Menu
        $choice = Read-Host '  Select option (0-7)'
        switch ($choice) {
            '1' { [void](Invoke-Apply -Key 'nrpt-pereval');     Wait-Key }
            '2' { [void](Invoke-Apply -Key 'nrpt-magicdns');    Wait-Key }
            '3' { [void](Invoke-Apply -Key 'hosts-pereval');    Wait-Key }
            '4' { [void](Invoke-Apply -Key 'hosts-magicdns-se'); Wait-Key }
            '5' { [void](Invoke-Apply -Key 'hosts-magicdns-fi'); Wait-Key }
            '6' { Show-Diagnostics; Wait-Key }
            '7' { [void](Invoke-Disable); Wait-Key }
            '0' { return }
            default { }
        }
    }
}

# ---------------------------------------------------------------------------
# Non-interactive entry point (used by the auto-updater and service.bat)
# ---------------------------------------------------------------------------

switch ($Action) {
    'status' {
        $line = 'disabled'
        if (Test-Path -LiteralPath $StateFile) {
            $first = Get-Content -LiteralPath $StateFile -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -ne $first) { $line = [string]$first }
        }
        Write-Host $line.Trim()
        exit 0
    }
    'disable' {
        if (-not (Test-Admin)) {
            Write-Host '[ERROR] Administrator rights are required.' -ForegroundColor Red
            exit 1
        }
        if (Invoke-Disable) { exit 0 }
        exit 1
    }
    'apply' {
        if (-not (Test-Admin)) {
            Write-Host '[ERROR] Administrator rights are required.' -ForegroundColor Red
            exit 1
        }
        if ([string]::IsNullOrWhiteSpace($Key) -or (-not $Providers.Contains($Key))) {
            Write-Host "[ERROR] Unknown AI region key: $Key" -ForegroundColor Red
            Write-Host '        Valid keys: ' -NoNewline
            Write-Host (($Providers.Keys) -join ', ') -ForegroundColor Yellow
            exit 2
        }
        if (Invoke-Apply -Key $Key) { exit 0 }
        exit 1
    }
    'diagnostics' {
        Show-Diagnostics
        exit 0
    }
    default {
        Start-Main
    }
}
