#!/usr/bin/env bash
# Launch the clean borderless Antigravity assistant chat with animated ASCII portrait.
# Works on Linux, macOS (Apple Silicon & Intel), and Windows WSL2.
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"

TMUX_SOCK="agy-assistant"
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

# Reset header mode to agy on every fresh launch
mkdir -p "$HOME/.config/agy-assistant"
printf 'agy\n' > "$HOME/.config/agy-assistant/mode"
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" kill-session -t "$SESSION" 2>/dev/null || true

# Create session with top animated portrait pane
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" new-session -d -x 106 -y 54 -s "$SESSION" -c "$HOME" "$PYTHON_BIN $ASCII_SCRIPT"

# Split bottom pane for interactive agy chat (leave top pane 18 rows tall)
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" split-window -v -t "$SESSION":0.0 -c "$HOME" "bash -lc 'export PATH=/opt/homebrew/bin:/usr/local/bin:\$HOME/.local/bin:\$HOME/.npm-global/bin:\$PATH; clear; $AGY_BIN; $TMUX_BIN -L $TMUX_SOCK kill-session -t $SESSION'"
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" resize-pane -t "$SESSION":0.0 -y 18

# Focus the agy chat pane so typing works immediately
"$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" select-pane -t "$SESSION":0.1

# Attach inside this terminal window
exec "$TMUX_BIN" -L "$TMUX_SOCK" -f "$TMUX_CONF" attach-session -t "$SESSION"
