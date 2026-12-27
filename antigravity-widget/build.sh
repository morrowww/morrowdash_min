#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Applications/AntigravityWidget.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
WEB_RES_DIR="$RESOURCES_DIR/web"

echo "Preparing bundle at $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$WEB_RES_DIR"

echo "Compiling Swift sources..."
mkdir -p /tmp/swift-module-cache
CLANG_MODULE_CACHE_PATH=/tmp/swift-module-cache swiftc -O \
  -module-cache-path /tmp/swift-module-cache \
  -framework AppKit \
  -framework WebKit \
  -framework Carbon \
  -framework QuartzCore \
  -framework Foundation \
  "$PROJECT_DIR/src/Settings.swift" \
  "$PROJECT_DIR/src/PTYProcess.swift" \
  "$PROJECT_DIR/src/HotKeyManager.swift" \
  "$PROJECT_DIR/src/WidgetFlipAnimator.swift" \
  "$PROJECT_DIR/src/DesktopWidgetWindow.swift" \
  "$PROJECT_DIR/src/LaunchAgentManager.swift" \
  "$PROJECT_DIR/src/TerminalViewController.swift" \
  "$PROJECT_DIR/src/AppDelegate.swift" \
  "$PROJECT_DIR/src/main.swift" \
  -o "$MACOS_DIR/AntigravityWidget"

echo "Copying terminal assets..."
cp "$PROJECT_DIR/web/index.html" "$WEB_RES_DIR/"
cp "$PROJECT_DIR/web/node_modules/@xterm/xterm/css/xterm.css" "$WEB_RES_DIR/"
cp "$PROJECT_DIR/web/node_modules/@xterm/xterm/lib/xterm.js" "$WEB_RES_DIR/"
cp "$PROJECT_DIR/web/node_modules/@xterm/addon-fit/lib/addon-fit.js" "$WEB_RES_DIR/"
cp "$PROJECT_DIR/web/node_modules/@xterm/addon-web-links/lib/addon-web-links.js" "$WEB_RES_DIR/"
cp "$PROJECT_DIR/web/node_modules/@xterm/addon-unicode11/lib/addon-unicode11.js" "$WEB_RES_DIR/"

echo "Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>AntigravityWidget</string>
    <key>CFBundleIdentifier</key>
    <string>com.antigravity.desktop-widget</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Antigravity Widget</string>
    <key>CFBundleDisplayName</key>
    <string>Antigravity Widget</string>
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
