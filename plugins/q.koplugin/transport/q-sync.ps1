# Q transport for Windows: two-way sync of %USERPROFILE%\Q with Google Drive folder Q
# through rclone bisync (same flags as q-sync.sh, so every device behaves the same).
#
#   .\q-sync.ps1 -Setup   once: install rclone (winget), Google sign-in, first sync,
#                         scheduled task every 15 minutes
#   .\q-sync.ps1          one sync now (what the scheduled task runs)
param(
    [switch]$Setup,
    [string]$Q = (Join-Path $env:USERPROFILE "Q"),
    [string]$Remote = "gdrive:Q",
    [string]$Log = (Join-Path $env:LOCALAPPDATA "Q\q-sync.log")
)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force (Split-Path $Log) | Out-Null
New-Item -ItemType Directory -Force (Join-Path $Q ".q\sessions") | Out-Null

function Write-QLog([string]$Text) {
    $line = "{0} {1}" -f (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"), $Text
    Add-Content -Path $Log -Value $line -Encoding utf8
    Write-Output $line
}

function Invoke-QBisync([string[]]$Extra) {
    $flags = @("bisync", $Q, $Remote, "--create-empty-src-dirs", "--compare", "size,modtime",
        "--resilient", "--recover", "--conflict-resolve", "newer", "--conflict-loser", "num",
        "--max-lock", "5m", "--log-file", $Log, "--log-level", "INFO") + $Extra
    & rclone @flags
    if ($LASTEXITCODE -ne 0) { throw "rclone bisync failed with exit code $LASTEXITCODE (see $Log)" }
}

if ($Setup) {
    if (-not (Get-Command rclone -ErrorAction SilentlyContinue)) {
        winget install --id Rclone.Rclone -e --accept-source-agreements
        $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
    }
    $remoteName = $Remote.Split(":")[0]
    if (-not ((rclone listremotes) -contains "${remoteName}:")) {
        Write-Output "Google sign-in: a browser opens once; rclone keeps the refresh token."
        rclone config create $remoteName drive scope drive
    }
    rclone mkdir $Remote
    Write-QLog "first sync (resync) $Q <-> $Remote"
    Invoke-QBisync @("--resync")
    $action = New-ScheduledTaskAction -Execute "powershell.exe" `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15)
    Register-ScheduledTask -TaskName "Q sync" -Action $action -Trigger $trigger -Force | Out-Null
    Write-QLog "scheduled task 'Q sync' every 15 minutes"
} else {
    Write-QLog "sync $Q <-> $Remote"
    Invoke-QBisync @()
}
