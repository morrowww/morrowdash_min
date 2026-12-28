#!/usr/bin/env bash
set -euo pipefail
UID_NUM="$(id -u)"
LA="$HOME/Library/LaunchAgents"

for label in com.antigravity.desktop-widget com.antigravity.nowplaying-widget com.antigravity.calendar-widget com.antigravity.battery-widget com.antigravity.weather-widget com.local.matrixdock; do
    launchctl bootout "gui/${UID_NUM}/${label}" 2>/dev/null || true
    rm -f "$LA/${label}.plist"
done

rm -rf "$HOME/Applications/AntigravityWidget.app" "$HOME/Applications/NowPlayingWidget.app" "$HOME/Applications/CalendarWidget.app" "$HOME/Applications/BatteryWidget.app" "$HOME/Applications/WeatherWidget.app" "$HOME/.config/matrix-dock/MatrixDock.app"
[ -x "$HOME/.config/matrix-dock/restore-macos-dock.sh" ] && bash "$HOME/.config/matrix-dock/restore-macos-dock.sh" || true
echo "morrowdash_min uninstalled."
