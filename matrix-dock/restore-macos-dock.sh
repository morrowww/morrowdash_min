#!/usr/bin/env bash
# Stops MatrixDock (and SketchyBar) and restores the native macOS Dock.
set -euo pipefail

PLIST="$HOME/Library/LaunchAgents/com.local.matrixdock.plist"

launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
pkill -x MatrixDock 2>/dev/null || true
brew services stop sketchybar >/dev/null 2>&1 || true

defaults write com.apple.dock autohide -bool false
defaults delete com.apple.dock autohide-delay 2>/dev/null || true
defaults delete com.apple.dock no-bouncing 2>/dev/null || true
killall Dock 2>/dev/null || true

echo "Native macOS Dock restored and MatrixDock stopped."
