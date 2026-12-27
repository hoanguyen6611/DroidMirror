#!/bin/sh
# Build bản release, đóng gói thành DroidMirror.app và cài vào Applications.
set -eu
cd "$(dirname "$0")/.."
ROOT=$PWD
NAME=DroidMirror
SCRCPY_VERSION=5.2

[ -f Vendor/scrcpy-server ] || sh scripts/setup.sh

swift build -c release --product "$NAME"
BIN=$(swift build -c release --product "$NAME" --show-bin-path)

APP="$ROOT/.build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/$NAME" "$APP/Contents/MacOS/$NAME"
cp Vendor/scrcpy-server "$APP/Contents/Resources/scrcpy-server"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Resources/NOTICE.txt" <<TXT
scrcpy-server $SCRCPY_VERSION
Copyright (C) 2018 Genymobile
Copyright (C) 2018-2026 Romain Vimont
Apache License 2.0: https://www.apache.org/licenses/LICENSE-2.0
TXT
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>DroidMirror</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundleIdentifier</key><string>local.droidmirror.app</string>
	<key>CFBundleName</key><string>DroidMirror</string>
	<key>CFBundleDisplayName</key><string>DroidMirror</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleShortVersionString</key><string>0.1</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSPrincipalClass</key><string>NSApplication</string>
	<key>NSDesktopFolderUsageDescription</key><string>To save phone screenshots to the Desktop.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
# Chữ ký ad-hoc: đủ để chạy trên chính máy này, không dùng để phân phối.
codesign --force --sign - "$APP"

DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
if pgrep -x "$NAME" >/dev/null; then
  echo "DroidMirror is running. Quit it and run this script again." >&2
  exit 1
fi
rm -rf "$DEST/$NAME.app"
ditto "$APP" "$DEST/$NAME.app"
touch "$DEST/$NAME.app" # để Finder và Dock nạp lại icon
echo "Installed: $DEST/$NAME.app"
open "$DEST/$NAME.app"
