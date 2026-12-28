#!/bin/bash
# Builds dist/Bnet Permission Fix.app for Apple silicon and Intel, and a zip of it.
# Usage: tools/build.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:-0.1.0}
swift build -c release --arch arm64 --arch x86_64 --product bnet-mac-permfix
bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
stage=$(mktemp -d); app="$stage/Bnet Permission Fix.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/icon.iconset" dist
cp "$bin/bnet-mac-permfix" "$app/Contents/MacOS/"
cp Resources/rules.json LICENSE "$app/Contents/Resources/"
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon.png --out "$stage/icon.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) assets/icon.png --out "$stage/icon.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$stage/icon.iconset" -o "$app/Contents/Resources/icon.icns"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.aseniah.bnet-mac-permfix</string>
<key>CFBundleName</key><string>Bnet Permission Fix</string>
<key>CFBundleExecutable</key><string>bnet-mac-permfix</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>UpdateAPI</key><string>https://api.github.com/repos/aseniah/bnet-mac-permfix/releases/latest</string>
<key>UpdatePage</key><string>https://github.com/aseniah/bnet-mac-permfix/releases</string>
</dict></plist>
P
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --sign - "$app"                                  # not a paid certificate, but Apple silicon needs a signature
codesign --verify --strict "$app"
rsync -a --delete "$app/" "dist/Bnet Permission Fix.app/"
ditto -c -k --keepParent "$app" "dist/bnet-mac-permfix-$version.zip"
echo "dist/Bnet Permission Fix.app and dist/bnet-mac-permfix-$version.zip"
