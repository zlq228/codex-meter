#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-.}"
app="$out/Codex Meter.app"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/AppIcon.iconset" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Tools/Icon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    archs=(arm64 x86_64)
else
    archs=("$(uname -m)")
fi
parts=()
for arch in "${archs[@]}"; do
    swiftc -O -target "$arch-apple-macosx13.0" -module-name CodexMeter Sources/*.swift -o "$tmp/$arch"
    strip -S "$tmp/$arch"
    parts+=("$tmp/$arch")
done
lipo -create "${parts[@]}" -output "$app/Contents/MacOS/CodexMeter"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.codexmeter.app</string>
<key>CFBundleName</key><string>Codex Meter</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleExecutable</key><string>CodexMeter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.4.8</string>
<key>CFBundleVersion</key><string>13</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
