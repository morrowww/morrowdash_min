#!/usr/bin/env bash
# Toggle the bottom pane of the AgyAssistant tmux session between `agy` and
# `gemini` CLI without disturbing the top animated header pane (chat:0.0).
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"

SOCK_ARG="${1:-agy-assistant}"
SESSION="chat"
BG_WIN="gemini-bg"
GEMINI_LAUNCHER="$HOME/.local/bin/agy-gemini-pane.sh"
HEADER_ROWS=20
TMUX_BIN="$(command -v tmux)"

tmux_cmd() {
    if [[ "$SOCK_ARG" == /* ]]; then
        "$TMUX_BIN" -S "$SOCK_ARG" "$@"
    else
        "$TMUX_BIN" -L "$SOCK_ARG" "$@"
    fi
}

tmux_cmd has-session -t "$SESSION" 2>/dev/null || exit 0

if ! tmux_cmd list-windows -t "$SESSION" -F '#{window_name}' | grep -qx "$BG_WIN"; then
    tmux_cmd set-option -p -t "$SESSION:0.1" @chat_role "agy"
    tmux_cmd new-window -d -t "$SESSION:" -n "$BG_WIN" -c "$HOME" "$GEMINI_LAUNCHER"
    tmux_cmd set-option -p -t "$SESSION:$BG_WIN.0" @chat_role "gemini"
fi

tmux_cmd swap-pane -d -s "$SESSION:0.1" -t "$SESSION:$BG_WIN.0"
tmux_cmd resize-pane -t "$SESSION:0.0" -y "$HEADER_ROWS"
tmux_cmd select-pane -t "$SESSION:0.1"

ROLE="$(tmux_cmd show-option -pqv -t "$SESSION:0.1" @chat_role 2>/dev/null || true)"
MODE_FILE="$HOME/.config/agy-assistant/mode"
mkdir -p "$HOME/.config/agy-assistant"
PREV_MODE="$(cat "$MODE_FILE" 2>/dev/null | tr -d '[:space:]' || true)"
TARGET_MODE=""
case "$ROLE" in
    gemini) TARGET_MODE="gemini" ;;
    agy)    TARGET_MODE="agy" ;;
esac

# Only write mode + send SIGUSR1 if not already pre-triggered by AntigravityWidget (avoids double-glitch!)
if [ -n "$TARGET_MODE" ] && [ "$PREV_MODE" != "$TARGET_MODE" ]; then
    printf '%s\n' "$TARGET_MODE" > "$MODE_FILE"
    PID_FILE="$HOME/.config/agy-assistant/anim.pid"
    if [ -f "$PID_FILE" ]; then
        PID="$(cat "$PID_FILE" 2>/dev/null | tr -d '[:space:]' || true)"
        if [ -n "$PID" ]; then
            kill -USR1 "$PID" 2>/dev/null || true
        fi
    fi
fi
