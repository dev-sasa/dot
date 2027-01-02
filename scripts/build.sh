#!/bin/bash
# Baut Dot.app (universal: Apple Silicon + Intel) nach build/Dot.app
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-1.1.1}"
BUNDLE_ID="dev.bysasa.dot"
OUT="build"; APP="$OUT/Dot.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources" "$OUT/tmp"

compile() {  # compile <Quelle> <Ziel>
  for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos13.0" "$1" -o "$OUT/tmp/$(basename "$2")-$arch"
  done
  lipo -create "$OUT"/tmp/"$(basename "$2")"-arm64 "$OUT"/tmp/"$(basename "$2")"-x86_64 -output "$2"
}
echo "› Menüleisten-App"; compile Sources/Dot/Dot.swift "$APP/Contents/MacOS/Dot"
echo "› Hilfsprogramm";   compile Sources/CLI/dot-answer.swift "$APP/Contents/Helpers/dot-answer"

echo "› Symbol"
swiftc -O Tools/makeicon.swift -o "$OUT/tmp/makeicon"
mkdir -p "$OUT/tmp/Dot.iconset"; "$OUT/tmp/makeicon" "$OUT/tmp/Dot.iconset"
iconutil -c icns "$OUT/tmp/Dot.iconset" -o "$APP/Contents/Resources/Dot.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Dot</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>Dot</string>
<key>CFBundleDisplayName</key><string>Dot</string>
<key>CFBundleIconFile</key><string>Dot</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST

echo "› Signieren (ad hoc)"
codesign --force --sign - "$APP/Contents/Helpers/dot-answer"
codesign --force --sign - "$APP"
rm -rf "$OUT/tmp"
echo "Fertig: $APP"
