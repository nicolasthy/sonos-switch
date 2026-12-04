#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

version="0.1.0"
app="build/SonosSwitch.app"

swift build -c release --product SonosSwitch
bin="$(swift build -c release --show-bin-path)/SonosSwitch"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/SonosSwitch"

cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.nicolasthiry.sonos-switch</string>
    <key>CFBundleName</key>
    <string>SonosSwitch</string>
    <key>CFBundleExecutable</key>
    <string>SonosSwitch</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Sonos Switch discovers and controls Sonos speakers on your local network.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_sonos._tcp</string>
    </array>
</dict>
</plist>
EOF

codesign --force --options runtime --entitlements SonosSwitch.entitlements -s - "$app"
echo "Built $app"
