#!/usr/bin/env bash
# Hides the native macOS Dock and starts MatrixDock.
set -euo pipefail

PLIST="$HOME/Library/LaunchAgents/com.local.matrixdock.plist"

# Stop SketchyBar if running
brew services stop sketchybar >/dev/null 2>&1 || true

defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock autohide-delay -float 1000
defaults write com.apple.dock no-bouncing -bool true
killall Dock 2>/dev/null || true

launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Native macOS Dock hidden and MatrixDock started."
