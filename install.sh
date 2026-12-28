#!/usr/bin/env bash
# Modular installer for morrowdash_min (macOS 14+).
# Installs all 6 components by default, or individual components via flags.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
UID_NUM="$(id -u)"

INSTALL_AGY=0
INSTALL_MUSIC=0
INSTALL_CALENDAR=0
INSTALL_BATTERY=0
INSTALL_WEATHER=0
INSTALL_DOCK=0
HIDE_NATIVE_DOCK=1
START_APPS=1

usage() {
    cat << 'EOF'
Usage: ./install.sh [OPTIONS]

Install all components (default when no flag is passed), or pick individual ones:

  --all                   Install all six components (default)
  --antigravity-widget    Install Antigravity Widget (dual-model AI client + glitch morph + scripts)
  --youtube-music-widget  Install YouTube Music + Rolling Notepad Widget (Option+A flip, audio-only)
  --calendar-widget       Install Minimal Proton Calendar Widget (ICS feed, 7-day condensed, travel TZ)
  --battery-widget        Install Minimal Battery Widget (bottom-right strip, IOKit + Bluetooth + iOS)
  --weather-widget        Install Minimal Weather Widget (7-day forecast + daily max UV, zero GPS)
  --matrix-dock           Install Matrix Dock (Spotlight launcher, AX badges, CoreAudio volume)
  --no-hide-dock          Do not auto-hide the native macOS Dock when installing Matrix Dock
  --no-start              Build and write LaunchAgents without starting immediately
  -h, --help              Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --all)
            INSTALL_AGY=1; INSTALL_MUSIC=1; INSTALL_CALENDAR=1; INSTALL_BATTERY=1; INSTALL_WEATHER=1; INSTALL_DOCK=1 ;;
        --antigravity-widget|--agy|--only-antigravity) INSTALL_AGY=1 ;;
        --youtube-music-widget|--music|--ytm)          INSTALL_MUSIC=1 ;;
        --calendar-widget|--calendar|--only-calendar)  INSTALL_CALENDAR=1 ;;
        --battery-widget|--battery|--only-battery)     INSTALL_BATTERY=1 ;;
        --weather-widget|--weather|--only-weather)     INSTALL_WEATHER=1 ;;
        --matrix-dock|--dock|--only-dock)              INSTALL_DOCK=1 ;;
        --no-hide-dock) HIDE_NATIVE_DOCK=0 ;;
        --no-start)     START_APPS=0 ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
    shift
done

if [ "$INSTALL_AGY" -eq 0 ] && [ "$INSTALL_MUSIC" -eq 0 ] && [ "$INSTALL_CALENDAR" -eq 0 ] && [ "$INSTALL_BATTERY" -eq 0 ] && [ "$INSTALL_WEATHER" -eq 0 ] && [ "$INSTALL_DOCK" -eq 0 ]; then
    INSTALL_AGY=1; INSTALL_MUSIC=1; INSTALL_CALENDAR=1; INSTALL_BATTERY=1; INSTALL_WEATHER=1; INSTALL_DOCK=1
fi

if ! command -v swiftc >/dev/null 2>&1; then
    echo "Error: swiftc not found. Run: xcode-select --install" >&2
    exit 1
fi

mkdir -p "$HOME/Applications" "$LAUNCH_AGENTS_DIR"

write_launch_agent() {
    local label="$1" binary="$2" keep_alive="$3" log_prefix="$4"
    local plist="$LAUNCH_AGENTS_DIR/${label}.plist"
    local keep_alive_xml="    <${keep_alive}/>"
    if [ "$keep_alive" = "crash" ]; then
        keep_alive_xml=$'    <dict>\n        <key>SuccessfulExit</key>\n        <false/>\n    </dict>'
    fi
    cat > "$plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>${label}</string>
    <key>ProgramArguments</key><array><string>${binary}</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key>
${keep_alive_xml}
    <key>ProcessType</key><string>Interactive</string>
    <key>StandardOutPath</key><string>/tmp/${log_prefix}.out.log</string>
    <key>StandardErrorPath</key><string>/tmp/${log_prefix}.err.log</string>
</dict>
</plist>
EOF
}

restart_launch_agent() {
    local label="$1" plist="$LAUNCH_AGENTS_DIR/${1}.plist"
    launchctl bootout "gui/${UID_NUM}/${label}" 2>/dev/null || true
    launchctl bootstrap "gui/${UID_NUM}" "$plist" 2>/dev/null || true
    launchctl kickstart -k "gui/${UID_NUM}/${label}" 2>/dev/null || true
}

if [ "$INSTALL_AGY" -eq 1 ]; then
    echo "==> Installing Antigravity Widget..."
    mkdir -p "$HOME/.local/bin" "$HOME/.config/agy-assistant"
    cp "$REPO_DIR/antigravity-widget/scripts/"* "$HOME/.local/bin/"
    chmod +x "$HOME/.local/bin/agy-"*
    cp "$REPO_DIR/antigravity-widget/config/"* "$HOME/.config/agy-assistant/"
    (cd "$REPO_DIR/antigravity-widget/web" && npm install --no-audit --no-fund)
    bash "$REPO_DIR/antigravity-widget/build.sh"
    write_launch_agent "com.antigravity.desktop-widget" "$HOME/Applications/AntigravityWidget.app/Contents/MacOS/AntigravityWidget" "crash" "antigravity-widget"
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.antigravity.desktop-widget"
fi

if [ "$INSTALL_CALENDAR" -eq 1 ]; then
    echo "==> Installing Minimal Calendar Widget..."
    bash "$REPO_DIR/calendar-widget/build.sh"
    write_launch_agent "com.antigravity.calendar-widget" "$HOME/Applications/CalendarWidget.app/Contents/MacOS/CalendarWidget" "crash" "calendar-widget"
    mkdir -p "$HOME/.config/calendar-widget"
    if [ ! -f "$HOME/.config/calendar-widget/feeds.json" ] && [ -t 0 ]; then
        echo ""
        read -r -p "Paste your private Proton Calendar .ics URL (or press Enter to configure later via right-click): " ICS_URL || true
        if [ -n "${ICS_URL:-}" ]; then
            python3 -c 'import json,os,sys; p=os.path.expanduser("~/.config/calendar-widget/feeds.json"); json.dump([{"id":"proton-main","name":"Proton","url":sys.argv[1].strip(),"color":"#8f72ff","enabled":True}], open(p,"w"), indent=2); os.chmod(p,0o600)' "$ICS_URL"
            echo "Saved private ICS feed locally to ~/.config/calendar-widget/feeds.json (chmod 600)."
        fi
    fi
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.antigravity.calendar-widget"
fi

if [ "$INSTALL_BATTERY" -eq 1 ]; then
    echo "==> Installing Minimal Battery Widget..."
    bash "$REPO_DIR/battery-widget/build.sh"
    write_launch_agent "com.antigravity.battery-widget" "$HOME/Applications/BatteryWidget.app/Contents/MacOS/BatteryWidget" "crash" "battery-widget"
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.antigravity.battery-widget"
fi

if [ "$INSTALL_WEATHER" -eq 1 ]; then
    echo "==> Installing Minimal Weather Widget..."
    bash "$REPO_DIR/weather-widget/build.sh"
    write_launch_agent "com.antigravity.weather-widget" "$HOME/Applications/WeatherWidget.app/Contents/MacOS/WeatherWidget" "crash" "weather-widget"
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.antigravity.weather-widget"
fi

if [ "$INSTALL_MUSIC" -eq 1 ]; then
    echo "==> Installing YouTube Music + Rolling Notepad Widget..."
    bash "$REPO_DIR/youtube-music-widget/build.sh"
    write_launch_agent "com.antigravity.nowplaying-widget" "$HOME/Applications/NowPlayingWidget.app/Contents/MacOS/NowPlayingWidget" "crash" "nowplaying-widget"
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.antigravity.nowplaying-widget"
    echo "    Note: Click 'Sign in' inside the YouTube Music widget to link your own YouTube account."
fi

if [ "$INSTALL_DOCK" -eq 1 ]; then
    echo "==> Installing Matrix Dock..."
    mkdir -p "$HOME/.config/matrix-dock/src"
    cp "$REPO_DIR/matrix-dock/src/MatrixDock.swift" "$HOME/.config/matrix-dock/src/"
    cp "$REPO_DIR/matrix-dock/cacodemon-avatar.png" "$HOME/.config/matrix-dock/"
    cp "$REPO_DIR/matrix-dock/hide-macos-dock.sh" "$REPO_DIR/matrix-dock/restore-macos-dock.sh" "$HOME/.config/matrix-dock/"
    chmod +x "$HOME/.config/matrix-dock/hide-macos-dock.sh" "$HOME/.config/matrix-dock/restore-macos-dock.sh"
    [ ! -f "$HOME/.config/matrix-dock/config.json" ] && cp "$REPO_DIR/matrix-dock/config.example.json" "$HOME/.config/matrix-dock/config.json"
    bash "$REPO_DIR/matrix-dock/build.sh"
    write_launch_agent "com.local.matrixdock" "$HOME/.config/matrix-dock/MatrixDock.app/Contents/MacOS/MatrixDock" "true" "matrix-dock"
    [ "$HIDE_NATIVE_DOCK" -eq 1 ] && bash "$HOME/.config/matrix-dock/hide-macos-dock.sh" || true
    [ "$START_APPS" -eq 1 ] && restart_launch_agent "com.local.matrixdock"
fi

echo ""
echo "morrowdash_min installation complete."
