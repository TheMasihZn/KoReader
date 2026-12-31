# Q transport for Windows: lossless upload of Q + append-only ledger & update scripts
# to Google Drive folder Q, and asynchronous local download of new/updated files.
# Excludes *.sdr/**, *.qpart and secret files (*.key, *.token, .env, secrets/ ...); never deletes on conflict.
#
#   .\q-sync.ps1 -Setup       once: install rclone, Google sign-in, first sync, 15-min scheduled task
#   .\q-sync.ps1 -Push        upload local Q files + ledger + update scripts to Google Drive Q
#   .\q-sync.ps1 -Check       compare local last_seq against Drive Q/.q/ledger.tsv (exit 0 or 10)
#   .\q-sync.ps1 -Pull        download missing/updated files locally (foreground)
#   .\q-sync.ps1 -PullAsync   download asynchronously in background
#   .\q-sync.ps1              push + pull (foreground)
#   .\q-sync.ps1 -Async       push + pull asynchronously in background
param(
    [switch]$Setup,
    [switch]$Push,
    [switch]$Check,
    [switch]$Pull,
    [switch]$PullAsync,
    [switch]$Async,
    [switch]$Watch,
    [int]$WatchSeconds = 20,
    [string]$Q = (Join-Path $env:USERPROFILE "Q"),
    [string]$Remote = "",
    [string]$StateDir = (Join-Path $env:LOCALAPPDATA "Q"),
    [string]$Log = (Join-Path $env:LOCALAPPDATA "Q\q-sync.log")
)
$ErrorActionPreference = "Stop"
# Central Q (doc/qFractal.md): $Q\.q\central.conf with root_folder_id=... makes every device
# sync against that one Drive folder (the main account's Q, shared with this account).
if (-not $Remote) {
    $Remote = "gdrive:Q"
    $conf = Join-Path $Q ".q\central.conf"
    if (Test-Path $conf) {
        $kv = @{}
        foreach ($line in Get-Content $conf) { if ($line -match '^\s*([\w]+)\s*=\s*([\w-]+)') { $kv[$Matches[1]] = $Matches[2] } }
        if ($kv["root_folder_id"]) {
            $rn = if ($kv["remote"]) { $kv["remote"] } else { "gdrive" }
            $Remote = "${rn},root_folder_id=$($kv["root_folder_id"]):"
        }
    }
}
$script:CentralFull = ""
$fullConf = Join-Path $Q ".q\central.conf"
if (Test-Path $fullConf) {
    foreach ($line in Get-Content $fullConf) { if ($line -match '^\s*full\s*=\s*(\w+)') { $script:CentralFull = $Matches[1] } }
}
New-Item -ItemType Directory -Force -Path (Split-Path $Log), $StateDir, (Join-Path $Q ".q\sessions"), (Join-Path $Q ".q\updates") | Out-Null

function Write-QLog([string]$Text) {
    $line = "{0} {1}" -f (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"), $Text
    Add-Content -Path $Log -Value $line -Encoding utf8
    Write-Output $line
}

$CommonFlags = @(
    "--update",
    "--transfers=8", "--checkers=16",
    "--partial-suffix=.qpart",
    "--exclude", "*.sdr/**",
    "--exclude", "*.qpart",
    # settings travel key by key through Q/.q/settings/*.qset (apps/kos/qsettings.lua), never as whole files
    "--exclude", "apps/*/settings.reader.lua*", "--exclude", "apps/*/settings/**",
    # KOReader inside Q (Q/koreader): this device's settings, cache, history and logs stay here (QTree.DEVICE_LOCAL)
    "--exclude", "/koreader/settings.reader.lua*", "--exclude", "/koreader/settings/**", "--exclude", "/koreader/cache/**",
    "--exclude", "/koreader/history/**", "--exclude", "/koreader/history.lua*", "--exclude", "/koreader/docsettings/**",
    "--exclude", "/koreader/ota/**", "--exclude", "/koreader/clipboard/**", "--exclude", "/koreader/crash*.log",
    "--exclude", "/koreader/unified.lua", "--exclude", "/koreader/corridors/**", "--exclude", "/koreader/source/**",
    # UniOS Connect's layout and run log, packages (apps/kos/pieces.lua) and half files stay out
    "--exclude", "/.q/state/layout/**", "--exclude", "/.q/state/run/**",
    "--exclude", "/packages/**", "--exclude", "/.q/settings/*.new", "--exclude", "/masterRecord/*.new",
    # secrets never leave the device (same list as QSecrets.kt)
    "--ignore-case",
    "--exclude", "*.key", "--exclude", "*.token", "--exclude", "*.secret", "--exclude", "*.pem",
    "--exclude", "*.p12", "--exclude", "*.pfx", "--exclude", "*.jks", "--exclude", "*.keystore",
    "--exclude", ".env", "--exclude", ".env.*", "--exclude", "credentials.json", "--exclude", "google.json", "--exclude", "client_secret*",
    "--exclude", "id_rsa*", "--exclude", "id_ed25519*", "--exclude", "id_ecdsa*",
    "--exclude", "secrets/**", "--exclude", ".secrets/**",
    "--log-file", $Log, "--log-level", "INFO"
)
# local-only paths (Q/.q/policy.tsv: builds, APKs, models) never go to Drive; the Q plugin writes this list
$DriveExcludes = Join-Path $Q ".q\drive-excludes.txt"
if (Test-Path $DriveExcludes) { $CommonFlags += @("--exclude-from", $DriveExcludes) }

function Get-LedgerMaxSeq([string]$Path) {
    if (-not (Test-Path $Path)) { return 0 }
    $max = 0
    foreach ($line in Get-Content $Path) {
        if ($line -and -not $line.StartsWith("#")) {
            $parts = $line.Split("`t")
            $n = 0
            if ($parts.Length -ge 1 -and [int]::TryParse($parts[0], [ref]$n) -and $n -gt $max) { $max = $n }
        }
    }
    return $max
}

function Invoke-QPush {
    Write-QLog "push $Q -> $Remote"
    & rclone copy $Q $Remote @CommonFlags
    if ($LASTEXITCODE -ne 0) { throw "rclone push failed (exit $LASTEXITCODE, see $Log)" }
}

function Invoke-QCheck {
    $tmpLedger = Join-Path $StateDir "remote_ledger.tsv"
    & rclone copyto "$Remote/.q/ledger.tsv" $tmpLedger 2>$null | Out-Null
    $seqFile = Join-Path $StateDir "last_seq"
    $localSeq = if (Test-Path $seqFile) { [int](Get-Content $seqFile -Raw).Trim() } else { 0 }
    $remoteSeq = Get-LedgerMaxSeq $tmpLedger
    if ($remoteSeq -gt $localSeq) {
        Write-QLog "BEHIND: local seq=$localSeq < drive seq=$remoteSeq"
        exit 10
    }
    Write-QLog "UP TO DATE: local seq=$localSeq, drive seq=$remoteSeq"
    exit 0
}

function Invoke-QPull {
    Write-QLog "pull $Remote -> $Q"
    & rclone copy "$Remote/.q/ledger.tsv" (Join-Path $Q ".q") --transfers=2 2>$null | Out-Null
    & rclone copy "$Remote/.q/updates" (Join-Path $Q ".q\updates") --transfers=4 2>$null | Out-Null
    $upd = Join-Path $Q ".q\updates\q-update.ps1"
    if (Test-Path $upd) {
        try { & $upd -Sync -Worker -Refreshed -Q $Q -Remote $Remote -StateDir $StateDir } catch { Write-QLog "delta step note: $_" }
    }
    # Offline devices keep only φ0 (with .integral); "full = yes" in central.conf keeps every level.
    $pullFlags = @()
    if (-not ($script:CentralFull -match '^(yes|true|1)$')) { $pullFlags = @("--exclude", "/Q/**") }
    & rclone copy $Remote $Q @CommonFlags @pullFlags
    if ($LASTEXITCODE -ne 0) { throw "rclone pull failed (exit $LASTEXITCODE, see $Log)" }
    $latest = Get-LedgerMaxSeq (Join-Path $Q ".q\ledger.tsv")
    if ($latest -gt 0) {
        Set-Content -Path (Join-Path $StateDir "last_seq") -Value $latest -NoNewline -Encoding ascii
    }
}

if ($Async -or $PullAsync) {
    $flag = if ($PullAsync) { "-Pull" } else { "" }
    $argList = @("-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath, "-Q", $Q, "-Remote", $Remote, "-StateDir", $StateDir, "-Log", $Log)
    if ($flag) { $argList += $flag }
    $p = Start-Process -FilePath "powershell.exe" -WindowStyle Hidden -PassThru -ArgumentList $argList
    Write-QLog "started async sync (pid=$($p.Id))"
    exit 0
}

if ($Setup) {
    if (-not (Get-Command rclone -ErrorAction SilentlyContinue)) {
        winget install --id Rclone.Rclone -e --accept-source-agreements
        $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
    }
    $remoteName = $Remote.Split(":")[0].Split(",")[0]
    if (-not ((rclone listremotes) -contains "${remoteName}:")) {
        Write-Output "Google sign-in: a browser opens once; rclone keeps the refresh token."
        rclone config create $remoteName drive scope drive
    }
    rclone mkdir $Remote
    Invoke-QPush
    Invoke-QPull
    $action = New-ScheduledTaskAction -Execute "powershell.exe" `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Async"
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15)
    Register-ScheduledTask -TaskName "Q sync" -Action $action -Trigger $trigger -Force | Out-Null
    Write-QLog "scheduled task 'Q sync' every 15 minutes (async)"
} elseif ($Push) {
    Invoke-QPush
} elseif ($Check) {
    Invoke-QCheck
} elseif ($Pull) {
    Invoke-QPull
} elseif ($Watch) {
    Write-QLog "watch ASAP started (every ${WatchSeconds}s) $Q <-> $Remote"
    $lastSig = ""
    while ($true) {
        $sig = (Get-ChildItem -Path $Q -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '[\\/]\.q[\\/]' -and $_.FullName -notmatch '\.sdr([\\/]|$)' -and -not $_.Name.EndsWith('.qpart') } |
            Sort-Object FullName | ForEach-Object { "$($_.FullName):$($_.Length):$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
        if ($sig -ne $lastSig) {
            $lastSig = $sig
            try { Invoke-QPush } catch { Write-QLog "watch push error: $_" }
        }
        $tmpLedger = Join-Path $StateDir "remote_ledger.tsv"
        & rclone copyto "$Remote/.q/ledger.tsv" $tmpLedger 2>$null | Out-Null
        $seqFile = Join-Path $StateDir "last_seq"
        $localSeq = if (Test-Path $seqFile) { [int](Get-Content $seqFile -Raw).Trim() } else { 0 }
        if ((Get-LedgerMaxSeq $tmpLedger) -gt $localSeq) {
            try { Invoke-QPull } catch { Write-QLog "watch pull error: $_" }
        }
        Start-Sleep -Seconds $WatchSeconds
    }
} else {
    Invoke-QPush
    Invoke-QPull
}
