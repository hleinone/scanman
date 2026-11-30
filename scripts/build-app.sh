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

# Sign with a stable identity, so macOS privacy grants (such as access to the Documents
# folder) are kept across rebuilds. An ad-hoc signature changes with every build, and macOS
# then asks again. CODESIGN_IDENTITY picks the identity ("-" for ad-hoc); without it, the
# only "Apple Development" or "Developer ID Application" identity in the keychain is used.
identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    found="$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(\(Apple Development\|Developer ID Application\): .*\)"$/\1/p' || true)"
    count="$(printf '%s' "$found" | grep -c . || true)"
    if [[ "$count" == 1 ]]; then
        identity="$found"
    else
        if [[ "$count" == 0 ]]; then
            echo "warning: no code signing identity found; signing ad-hoc." >&2
        else
            echo "warning: several code signing identities found; set CODESIGN_IDENTITY to pick one. Signing ad-hoc." >&2
        fi
        echo "warning: macOS will ask again for access to the Documents folder after each build." >&2
        identity="-"
    fi
fi
if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    echo "Signing with $identity"
    codesign --force --sign "$identity" "$APP"
fi

echo "Built $APP"
echo "Run it with: open $APP   (or copy it to /Applications)"
