#!/bin/zsh
# Builds Personal Notch.app into ./build
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Personal Notch.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/PersonalNotch"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PersonalNotch"
strip -x "$APP/Contents/MacOS/PersonalNotch"

# App icon (regenerate with: swift Tools/make_icon.swift)
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Now Playing helper (loaded into /usr/bin/perl at runtime; see the .m file).
clang -dynamiclib -O2 -fobjc-arc -mmacosx-version-min=26.0 -framework Foundation \
    Helper/NowPlayingHelper.m -o "$APP/Contents/Resources/libNowPlaying.dylib"
strip -x "$APP/Contents/Resources/libNowPlaying.dylib"
codesign --force --sign - "$APP/Contents/Resources/libNowPlaying.dylib"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Personal Notch</string>
    <key>CFBundleDisplayName</key><string>Personal Notch</string>
    <key>CFBundleIdentifier</key><string>com.personal.notch</string>
    <key>CFBundleExecutable</key><string>PersonalNotch</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.6.1</string>
    <key>CFBundleVersion</key><string>13</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key><string>Personal Notch shows your upcoming events in the notch.</string>
    <key>NSDesktopFolderUsageDescription</key><string>Personal Notch adds your new screenshots to the Shelf.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>Personal Notch adds your new screenshots to the Shelf.</string>
    <key>NSDownloadsFolderUsageDescription</key><string>Personal Notch adds your new screenshots to the Shelf.</string>
    <key>NSCalendarsUsageDescription</key><string>Personal Notch shows your upcoming events in the notch.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built: $APP"
