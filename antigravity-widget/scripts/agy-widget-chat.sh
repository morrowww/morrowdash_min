#!/usr/bin/env bash
# Launch the minimal dual-model AgyAssistant tmux layout inside the macOS desktop widget.
# Uses a dedicated tmux socket (agy-widget) so it never disturbs standalone terminal sessions.
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"

TMUX_SOCK="agy-widget"
TMUX_CONF="$HOME/.config/agy-assistant/tmux.conf"
SESSION="chat"
ASCII_SCRIPT="$HOME/.local/bin/agy-ascii-girl.py"
TMUX_BIN="$(command -v tmux)"
PYTHON_BIN="$(command -v python3)"
AGY_BIN="$(command -v agy)"

if [ -z "$TMUX_BIN" ] || [ -z "$PYTHON_BIN" ] || [ -z "$AGY_BIN" ]; then
    echo "Missing required binary: tmux=$TMUX_BIN python3=$PYTHON_BIN agy=$AGY_BIN" >&2
    exit 1
fi

AGY_ARGS=""
ATTACH_EXISTING=0
for arg in "$@"; do
    case "$arg" in
        --continue)
            AGY_ARGS="--continue"
            ;;
        --attach-existing)
            ATTACH_EXISTING=1
            ;;
    esac
done

COLS="${COLUMNS:-106}"
ROWS="${LINES:-54}"

# If requested and a live session already exists on this socket, reload tmux.conf and reattach cleanly
if [ "$ATTACH_EXISTING" -eq 1 ] && "$TMUX_BIN" -L "$TMUX_SOCK" has-session -t "$SESSION" 2>/dev/null; then
    "$TMUX_BIN" -L "$TMUX_SOCK" source-file "$TMUX_CONF" 2>/dev/null || true
    "$TMUX_BIN" -L "$TMUX_SOCK" select-pane -t "$SESSION":0.1 2>/dev/null || true
    exec "$TMUX_BIN" -L "$TMUX_SOCK" attach-session -t "$SESSION"
fi

# Reset header mode to agy on fresh launch
mkdir -p "$HOME/.config/agy-assistant"
printf 'agy\n' > "$HOME/.config/agy-assistant/mode"
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" kill-session -t "$SESSION" 2>/dev/null || true

# Create session with top animated ASCII portrait pane (18 rows)
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" new-session -d -x "$COLS" -y "$ROWS" -s "$SESSION" -c "$HOME" "$PYTHON_BIN $ASCII_SCRIPT"

# Split bottom pane for interactive agy chat (leave top pane 18 rows tall)
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" split-window -v -t "$SESSION":0.0 -c "$HOME" "bash -lc 'export PATH=/opt/homebrew/bin:/usr/local/bin:\$HOME/.local/bin:\$HOME/.npm-global/bin:\$PATH; clear; $AGY_BIN $AGY_ARGS; $TMUX_BIN -L $TMUX_SOCK kill-session -t $SESSION'"
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" resize-pane -t "$SESSION":0.0 -y 18

# Focus the agy chat pane so typing works immediately
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" select-pane -t "$SESSION":0.1

# Attach inside the desktop widget PTY
exec "$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" attach-session -t "$SESSION"
