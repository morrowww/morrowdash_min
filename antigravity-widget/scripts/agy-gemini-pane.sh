#!/usr/bin/env bash
# Launch Gemini CLI inside the AgyAssistant toggle pane using a locally stored
# API key (~/.config/agy-assistant/gemini.key, mode 600).
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"

GEMINI_BIN="$(command -v gemini)"
GEMINI_MODEL="${GEMINI_MODEL:-gemini-3.5-flash-lite}"
CONF_DIR="$HOME/.config/agy-assistant"
KEY_FILE="$CONF_DIR/gemini.key"

if [ -z "$GEMINI_BIN" ]; then
    echo "Gemini CLI not found. Install with: npm install -g @google/gemini-cli" >&2
    read -r -p "[Press Enter after installing, or F2 for agy] " _
    exit 1
fi

mkdir -p "$CONF_DIR"
chmod 700 "$CONF_DIR" 2>/dev/null || true

prompt_for_key() {
    clear
    printf '\033[38;2;0;238;255mGEMINI CLI // API KEY SETUP\033[0m\n'
    printf '\033[38;2;0;108;130m──────────────────────────────────────────────────────────\033[0m\n'
    printf 'Paste your Google AI Studio API key below (input is hidden)\n'
    printf 'and press Enter. It will be saved privately to:\n'
    printf '  \033[38;2;145;248;255m%s\033[0m (chmod 600)\n\n' "$KEY_FILE"
    printf 'Press F2 (or Ctrl+b g) anytime to toggle back to Antigravity.\n\n'
    local key=""
    read -r -s -p "GEMINI_API_KEY: " key
    printf '\n'
    key="$(printf '%s' "$key" | tr -d '\r\n[:space:]')"
    if [ -z "$key" ]; then
        printf '\nNo key entered.\n'
        return 1
    fi
    umask 077
    printf '%s\n' "$key" > "$KEY_FILE"
    chmod 600 "$KEY_FILE"
    printf '\033[38;2;0;255;130mSaved!\033[0m Starting Gemini CLI...\n'
    sleep 0.6
    return 0
}

load_key() {
    if [ -n "${GEMINI_API_KEY:-}" ]; then
        return 0
    fi
    if [ -s "$KEY_FILE" ]; then
        GEMINI_API_KEY="$(tr -d '\r\n[:space:]' < "$KEY_FILE")"
        export GEMINI_API_KEY
        [ -n "$GEMINI_API_KEY" ] && return 0
    fi
    return 1
}

while true; do
    if ! load_key; then
        prompt_for_key || {
            echo
            read -r -p "[Enter to retry, F2 for agy] " _
            continue
        }
        load_key || continue
    fi

    clear
    "$GEMINI_BIN" -m "$GEMINI_MODEL"
    echo
    read -r -p "[gemini exited — Enter to restart, r to update key, F2 for agy] " choice
    case "${choice:-}" in
        r|R)
            rm -f "$KEY_FILE"
            unset GEMINI_API_KEY
            ;;
    esac
done
