#!/bin/bash
# Builds Scanman.app into ./build. Needs Xcode or the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)"

APP="build/Scanman.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Scanman" "$APP/Contents/MacOS/Scanman"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon (regenerate it from design/icon-source-v7-1.jpg with scripts/make-icon.sh).
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Interface translations (Localizable.strings per language).
for lproj in Resources/*.lproj; do
    cp -R "$lproj" "$APP/Contents/Resources/"
done

# Ad-hoc signature so macOS will run it locally.
codesign --force --sign - "$APP"

echo "Built $APP"
echo "Run it with: open $APP   (or copy it to /Applications)"
