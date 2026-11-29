#!/bin/bash
# Сборка spike Pack 0a: .app, подпись Apple Development + entitlements песочницы. В сборку продукта не входит.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/OKSpike.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 6 -target arm64-apple-macos14.0 main.swift -o "$APP/Contents/MacOS/OKSpike"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.dikairos.offlinekit.spike</string>
<key>CFBundleExecutable</key><string>OKSpike</string>
<key>CFBundleName</key><string>OKSpike</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PL
IDENT=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
codesign --force --options runtime --sign "${IDENT:--}" --entitlements spike.entitlements "$APP"
codesign -d --entitlements - "$APP" 2>/dev/null | grep -o 'com.apple.security[a-z.-]*' | sort -u
