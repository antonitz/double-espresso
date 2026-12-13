#!/bin/bash
# Runs tests, then builds build/Double Espresso.app
set -euo pipefail
cd "$(dirname "$0")"

T=$(mktemp -d)/tests
swiftc -o "$T" Sources/Core.swift Tests/main.swift
"$T"
bash Tests/scripts.sh

APP="build/Double Espresso.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/DoubleEspresso" Sources/Core.swift Sources/Icon.swift Sources/Panel.swift Sources/Server.swift Sources/main.swift
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>DoubleEspresso</string>
  <key>CFBundleIdentifier</key><string>io.github.antonitz.double-espresso</string>
  <key>CFBundleName</key><string>Double Espresso</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3.0</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
mkdir -p "$APP/Contents/Resources"
cp Sources/hook.sh Sources/watchdog.sh "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built $APP"
