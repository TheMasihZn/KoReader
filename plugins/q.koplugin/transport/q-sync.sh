#!/usr/bin/env bash
# Q transport for Android (Termux) and Linux: two-way sync of <storage>/Q with
# Google Drive folder Q, through rclone bisync. Nothing is deleted on conflict:
# the older copy is kept next to the newer one with a number suffix.
#
#   q-sync.sh setup     once per device: packages, storage access, Google sign-in,
#                       first sync, and a 15-minute background job (Termux)
#   q-sync.sh           one sync now (what the background job runs)
#
# Environment overrides: Q (local folder), Q_REMOTE (default gdrive:Q),
# Q_LOG (default ~/q-sync.log)
set -euo pipefail

if [ -d /storage/emulated/0 ]; then
    DEFAULT_Q=/storage/emulated/0/Q
else
    DEFAULT_Q="$HOME/Q"
fi
Q="${Q:-$DEFAULT_Q}"
Q_REMOTE="${Q_REMOTE:-gdrive:Q}"
Q_LOG="${Q_LOG:-$HOME/q-sync.log}"
REMOTE_NAME="${Q_REMOTE%%:*}"
JOB_ID=7101

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$Q_LOG"; }

bisync() {
    rclone bisync "$Q" "$Q_REMOTE" \
        --create-empty-src-dirs \
        --compare size,modtime \
        --resilient --recover \
        --conflict-resolve newer --conflict-loser num \
        --max-lock 5m \
        --log-file "$Q_LOG" --log-level INFO \
        "$@"
}

setup() {
    if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ] && command -v pkg >/dev/null; then
        # Termux
        pkg install -y rclone termux-api
        [ -d "$HOME/storage/shared" ] || termux-setup-storage
    fi
    command -v rclone >/dev/null || { echo "install rclone first: https://rclone.org/install/"; exit 1; }
    mkdir -p "$Q/.q/sessions"
    if ! rclone listremotes | grep -qx "$REMOTE_NAME:"; then
        echo "Google sign-in: a browser opens once; rclone keeps the refresh token,"
        echo "so every later sync logs in by itself."
        rclone config create "$REMOTE_NAME" drive scope drive
    fi
    rclone mkdir "$Q_REMOTE"
    log "first sync (resync) $Q <-> $Q_REMOTE"
    bisync --resync
    if command -v termux-job-scheduler >/dev/null; then
        mkdir -p "$HOME/bin"
        cp "$0" "$HOME/bin/q-sync.sh" && chmod +x "$HOME/bin/q-sync.sh"
        termux-job-scheduler --job-id "$JOB_ID" --period-ms 900000 --persisted true \
            --network any --script "$HOME/bin/q-sync.sh"
        log "background sync every 15 minutes (termux-job-scheduler job $JOB_ID)"
    else
        echo "Add to crontab for a sync every 15 minutes:"
        echo "*/15 * * * * $(readlink -f "$0")"
    fi
}

case "${1:-sync}" in
    setup) setup ;;
    sync)
        mkdir -p "$Q"
        log "sync $Q <-> $Q_REMOTE"
        bisync || { log "sync failed (exit $?), see $Q_LOG"; exit 1; }
        ;;
    *) echo "usage: $0 [setup|sync]"; exit 2 ;;
esac
