#!/usr/bin/env bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Q transport for Android (Termux) and Linux/macOS:
#   * Lossless upload of local <storage>/Q + append-only ledger & update scripts to Google Drive Q
#   * Async local download of new/updated files from Google Drive Q using parallel transfers + .qpart
#   * Never deletes remote or local files on conflict; excludes *.sdr/** and *.qpart
#
#   q-sync.sh setup       once per device: packages, Google sign-in, first sync, 15-min background job
#   q-sync.sh push        upload local Q files + Q/.q/ledger.tsv + Q/.q/updates/ to Google Drive Q
#   q-sync.sh check       compare local last_seq with Drive Q/.q/ledger.tsv (0 = up to date, 10 = behind)
#   q-sync.sh pull        download missing/updated files locally (via q-update.sh + rclone copy)
#   q-sync.sh pull-async  same as pull, detached asynchronously in the background
#   q-sync.sh sync        push then pull (foreground)
#   q-sync.sh sync-async  push then pull asynchronously in the background (used by KOReader Sync button)
#
# Environment overrides: Q (local folder), Q_REMOTE (default gdrive:Q),
# Q_STATE_DIR (default ~/.q-sync), Q_LOG (default ~/q-sync.log)
set -euo pipefail

# Sync Q wherever it sits: when this script runs from <Q>/.q/bin, that <Q> is the default
# (e.g. /sdcard/koreader/Q or /mnt/us/koreader/Q, see doc/qFractal.md).
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
if [ -n "$SELF_DIR" ] && [ "$(basename "$SELF_DIR")" = bin ] && [ "$(basename "$(dirname "$SELF_DIR")")" = .q ]; then
    DEFAULT_Q="$(dirname "$(dirname "$SELF_DIR")")"
elif [ -d /storage/emulated/0 ]; then
    DEFAULT_Q=/storage/emulated/0/Q
else
    DEFAULT_Q="$HOME/Q"
fi
Q="${Q:-$DEFAULT_Q}"
# Central Q (doc/qFractal.md): when $Q/.q/central.conf names root_folder_id, every device
# syncs against that one Drive folder (the main account's Q, shared with this account).
CENTRAL_ID=""
if [ -f "$Q/.q/central.conf" ]; then
    CENTRAL_ID="$(sed -n 's/^[[:space:]]*root_folder_id[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]*\).*/\1/p' "$Q/.q/central.conf" | head -n1)"
    CENTRAL_FULL="$(sed -n 's/^[[:space:]]*full[[:space:]]*=[[:space:]]*\([A-Za-z]*\).*/\1/p' "$Q/.q/central.conf" | head -n1)"
    CENTRAL_REMOTE="$(sed -n 's/^[[:space:]]*remote[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]*\).*/\1/p' "$Q/.q/central.conf" | head -n1)"
fi
if [ -z "${Q_REMOTE:-}" ] && [ -n "$CENTRAL_ID" ]; then
    Q_REMOTE="${CENTRAL_REMOTE:-gdrive},root_folder_id=${CENTRAL_ID}:"
fi
Q_REMOTE="${Q_REMOTE:-gdrive:Q}"
Q_STATE_DIR="${Q_STATE_DIR:-$HOME/.q-sync}"
Q_LOG="${Q_LOG:-$HOME/q-sync.log}"
REMOTE_NAME="${Q_REMOTE%%:*}"
REMOTE_NAME="${REMOTE_NAME%%,*}"
JOB_ID=7101
LOCK_FILE="$Q_STATE_DIR/sync.lock"

mkdir -p "$Q/.q/sessions" "$Q/.q/updates" "$Q_STATE_DIR"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$Q_LOG"; }

RCLONE_COMMON=(
    --transfers=8
    --checkers=16
    --partial-suffix=.qpart
    --exclude "*.sdr/**"
    --exclude "*.qpart"
    # settings travel key by key through Q/.q/settings/*.qset (apps/kos/qsettings.lua), never as whole files,
    # so one device never overwrites another device's own values (screen, window, Q id, caches)
    --exclude "apps/*/settings.reader.lua*" --exclude "apps/*/settings/**"
    # KOReader inside Q (Q/koreader): this device's settings, cache, history and logs stay here (QTree.DEVICE_LOCAL)
    --exclude "/koreader/settings.reader.lua*" --exclude "/koreader/settings/**" --exclude "/koreader/cache/**"
    --exclude "/koreader/history/**" --exclude "/koreader/history.lua*" --exclude "/koreader/docsettings/**"
    --exclude "/koreader/ota/**" --exclude "/koreader/clipboard/**" --exclude "/koreader/crash*.log"
    --exclude "/koreader/unified.lua" --exclude "/koreader/corridors/**" --exclude "/koreader/source/**"
    # UniOS Connect: the layout needs its owner's permission, the run log holds whole commands
    --exclude "/.q/state/layout/**" --exclude "/.q/state/run/**"
    # packages come piece by piece, as the user decides (apps/kos/pieces.lua); *.new are half files
    --exclude "/packages/**" --exclude "/.q/settings/*.new" --exclude "/masterRecord/*.new"
    # secrets never leave the device (same list as QSecrets.kt)
    --ignore-case
    --exclude "*.key" --exclude "*.token" --exclude "*.secret" --exclude "*.pem"
    --exclude "*.p12" --exclude "*.pfx" --exclude "*.jks" --exclude "*.keystore"
    --exclude ".env" --exclude ".env.*" --exclude "credentials.json" --exclude "google.json" --exclude "client_secret*"
    --exclude "id_rsa*" --exclude "id_ed25519*" --exclude "id_ecdsa*"
    --exclude "secrets/**" --exclude ".secrets/**"
)
# local-only paths (Q/.q/policy.tsv: builds, APKs, models) never go to Drive; the Q plugin writes this list
if [ -f "$Q/.q/drive-excludes.txt" ]; then
    RCLONE_COMMON+=(--exclude-from "$Q/.q/drive-excludes.txt")
fi

push_drive() {
    log "push $Q -> $Q_REMOTE"
    # Lossless copy: uploads all new/updated files in Q plus .q/ledger.tsv, .q/updates, .q/sessions
    rclone copy "$Q" "$Q_REMOTE" \
        --update \
        "${RCLONE_COMMON[@]}" \
        --log-file "$Q_LOG" --log-level INFO
}

check_updates() {
    local tmp_ledger="$Q_STATE_DIR/remote_ledger.tsv"
    rclone copyto "$Q_REMOTE/.q/ledger.tsv" "$tmp_ledger" >/dev/null 2>&1 || true
    local local_seq remote_seq
    local_seq="$(cat "$Q_STATE_DIR/last_seq" 2>/dev/null || echo 0)"
    remote_seq="$(awk -F'\t' '!/^#/ && NF>=1 { if ($1+0 > m) m=$1+0 } END { print m+0 }' "$tmp_ledger" 2>/dev/null || echo 0)"
    if [ "$remote_seq" -gt "$local_seq" ]; then
        log "BEHIND: local seq=$local_seq < drive seq=$remote_seq"
        return 10
    fi
    log "UP TO DATE: local seq=$local_seq, drive seq=$remote_seq"
    return 0
}

# Offline devices keep only the current operating system (φ0, with .integral holding the
# levels below); the full snapshot lives on the online node (central Drive, or a device with
# "full = yes" in Q/.q/central.conf). Pushing still uploads everything: devices only add.
PULL_FILTER=()
case "${CENTRAL_FULL:-}" in
    yes|true|1) ;;
    *) PULL_FILTER=(--exclude "/Q/**") ;;
esac

pull_drive() {
    log "pull $Q_REMOTE -> $Q (${PULL_FILTER[*]:-full})"
    # 1. Fetch latest ledger and append-only catch-up scripts first
    rclone copy "$Q_REMOTE/.q/ledger.tsv" "$Q/.q" --transfers=2 >/dev/null 2>&1 || true
    rclone copy "$Q_REMOTE/.q/updates" "$Q/.q/updates" --transfers=4 >/dev/null 2>&1 || true
    # 2. Apply any appended delta steps newer than local cursor
    if [ -f "$Q/.q/updates/q-update.sh" ]; then
        Q="$Q" Q_REMOTE="$Q_REMOTE" Q_STATE_DIR="$Q_STATE_DIR" Q_LOG="$Q_LOG" \
            Q_REFRESHED=1 bash "$Q/.q/updates/q-update.sh" sync || true
    fi
    # 3. Full lossless catch-up copy for any files added directly in Drive or before ledger existed
    rclone copy "$Q_REMOTE" "$Q" \
        --update \
        "${RCLONE_COMMON[@]}" \
        "${PULL_FILTER[@]}" \
        --log-file "$Q_LOG" --log-level INFO
    # Advance local_seq to latest seq in ledger after full convergence
    if [ -f "$Q/.q/ledger.tsv" ]; then
        local latest_seq
        latest_seq="$(awk -F'\t' '!/^#/ && NF>=1 { if ($1+0 > m) m=$1+0 } END { print m+0 }' "$Q/.q/ledger.tsv" 2>/dev/null || echo 0)"
        if [ "$latest_seq" -gt 0 ]; then
            printf '%s\n' "$latest_seq" > "$Q_STATE_DIR/last_seq"
        fi
    fi
}

run_locked() {
    if [ -f "$LOCK_FILE" ]; then
        local old_pid
        old_pid="$(cat "$LOCK_FILE" 2>/dev/null || true)"
        if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
            log "sync already running (pid=$old_pid), skipping duplicate"
            return 0
        fi
    fi
    printf '%s\n' "$$" > "$LOCK_FILE"
    trap 'rm -f "$LOCK_FILE"' EXIT
    "$@"
}

spawn_async() {
    local subcmd="$1"
    nohup bash "$0" "$subcmd" >> "$Q_LOG" 2>&1 </dev/null &
    log "started async $subcmd (pid=$!)"
}

setup() {
    if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ] && command -v pkg >/dev/null; then
        pkg install -y rclone termux-api
        [ -d "$HOME/storage/shared" ] || termux-setup-storage
    fi
    command -v rclone >/dev/null || { echo "install rclone first: https://rclone.org/install/"; exit 1; }
    if ! rclone listremotes | grep -qx "$REMOTE_NAME:"; then
        echo "Google sign-in: a browser opens once; rclone keeps the refresh token,"
        echo "so every later sync logs in by itself."
        rclone config create "$REMOTE_NAME" drive scope drive
    fi
    rclone mkdir "$Q_REMOTE"
    log "first sync $Q <-> $Q_REMOTE"
    run_locked push_drive
    run_locked pull_drive
    if command -v termux-job-scheduler >/dev/null; then
        mkdir -p "$HOME/bin"
        cp "$0" "$HOME/bin/q-sync.sh" && chmod +x "$HOME/bin/q-sync.sh"
        termux-job-scheduler --job-id "$JOB_ID" --period-ms 900000 --persisted true \
            --network any --script "$HOME/bin/q-sync.sh"
        log "background sync every 15 minutes (termux-job-scheduler job $JOB_ID)"
    else
        echo "Add to crontab for a sync every 15 minutes:"
        echo "*/15 * * * * $(readlink -f "$0") sync-async"
    fi
}

do_sync() {
    push_drive && pull_drive
}

watch_asap() {
    local interval="${Q_WATCH_SEC:-20}"
    log "watch ASAP started (every ${interval}s) $Q <-> $Q_REMOTE"
    local last_sig=""
    while true; do
        local cur_sig
        cur_sig="$(find "$Q" -maxdepth 4 -not -path '*/.q/*' -not -name '*.sdr' -not -path '*.sdr/*' -not -name '*.qpart' -printf '%P:%s:%T@\n' 2>/dev/null | sort | md5sum | awk '{print $1}' || date +%s)"
        if [ "$cur_sig" != "$last_sig" ]; then
            last_sig="$cur_sig"
            run_locked push_drive || true
        fi
        if ! check_updates >/dev/null 2>&1; then
            run_locked pull_drive || true
        fi
        sleep "$interval"
    done
}

case "${1:-sync}" in
    setup)      setup ;;
    push)       run_locked push_drive ;;
    check)      check_updates ;;
    pull)       run_locked pull_drive ;;
    pull-async) spawn_async pull ;;
    sync)       run_locked do_sync ;;
    sync-async) spawn_async sync ;;
    watch)      watch_asap ;;
    *)          echo "usage: $0 [setup|push|check|pull|pull-async|sync|sync-async|watch]"; exit 2 ;;
esac
