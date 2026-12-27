#!/bin/sh
# Makes dist/Tare.app and dist/Tare.dmg, for Intel and Apple silicon Macs.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Tare"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/disk/Tare.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist
cp "$BIN" "$APP/Contents/MacOS/Tare"
cp LICENSE LICENSE-grampad.txt "$APP/Contents/Resources/"
swift tools/icon.swift "$STAGE/Tare.iconset"
iconutil -c icns "$STAGE/Tare.iconset" -o "$APP/Contents/Resources/Tare.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Tare</string>
<key>CFBundleExecutable</key><string>Tare</string>
<key>CFBundleIdentifier</key><string>io.github.mae1an.tare</string>
<key>CFBundleIconFile</key><string>Tare</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Maelan Dinam</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
xattr -cr "$APP"
codesign --force --sign - "$APP"
rm -rf dist/Tare.app dist/Tare.dmg
ditto "$APP" dist/Tare.app
ln -s /Applications "$STAGE/disk/Applications"
hdiutil create -quiet -volname Tare -srcfolder "$STAGE/disk" -format UDZO dist/Tare.dmg
echo "Ready: dist/Tare.app and dist/Tare.dmg"
