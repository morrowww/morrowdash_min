#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${APP_DIR:-$HOME/Applications/CalendarWidget.app}"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
WEB_RES_DIR="$RESOURCES_DIR/web"

echo "Preparing bundle at $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$WEB_RES_DIR"

echo "Compiling CalendarWidget Swift sources..."
mkdir -p /tmp/swift-module-cache
CLANG_MODULE_CACHE_PATH=/tmp/swift-module-cache swiftc -O \
  -module-cache-path /tmp/swift-module-cache \
  -framework AppKit \
  -framework WebKit \
  -framework CoreGraphics \
  -framework QuartzCore \
  -framework Foundation \
  "$PROJECT_DIR/src/Settings.swift" \
  "$PROJECT_DIR/src/CalendarService.swift" \
  "$PROJECT_DIR/src/WidgetFlipAnimator.swift" \
  "$PROJECT_DIR/src/DesktopCalendarWindow.swift" \
  "$PROJECT_DIR/src/CalendarViewController.swift" \
  "$PROJECT_DIR/src/AppDelegate.swift" \
  "$PROJECT_DIR/src/main.swift" \
  -o "$MACOS_DIR/CalendarWidget"

echo "Copying web assets..."
cp "$PROJECT_DIR/web/index.html" "$WEB_RES_DIR/"

echo "Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>CalendarWidget</string>
    <key>CFBundleIdentifier</key>
    <string>com.antigravity.calendar-widget</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Calendar Widget</string>
    <key>CFBundleDisplayName</key>
    <string>Calendar Widget</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_DIR"

echo "Build complete: $APP_DIR"
