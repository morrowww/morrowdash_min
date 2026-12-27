#!/usr/bin/env bash
# Cycle Antigravity ASCII portrait animation:
#   fast (RUNNING) -> on (WALKING) -> still (STILL) -> fast (RUNNING)
set -euo pipefail

CFG="$HOME/.config/agy-assistant"
STATE_FILE="$CFG/anim_state"
ACT_FILE="$CFG/last_activity"
PID_FILE="$CFG/anim.pid"

mkdir -p "$CFG"
CUR="$(cat "$STATE_FILE" 2>/dev/null | tr -d '[:space:]' || echo "on")"

case "$CUR" in
    fast)
        printf 'on\n' > "$STATE_FILE"
        date +%s > "$ACT_FILE"
        ;;
    on)
        printf 'still\n' > "$STATE_FILE"
        ;;
    *)
        printf 'fast\n' > "$STATE_FILE"
        date +%s > "$ACT_FILE"
        ;;
esac

if [ -f "$PID_FILE" ]; then
    PID="$(cat "$PID_FILE" 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$PID" ]; then
        kill -USR1 "$PID" 2>/dev/null || true
    fi
fi
