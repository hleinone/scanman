#!/bin/bash
# Regenerates design/AppIcon-1024.png from the Gemini master design/icon-source-v7-1.jpg (via
# scripts/make_icon_master.py), and from it the application's icons in app/src-tauri/icons
# (with `tauri icon`, keeping the files tauri.conf.json lists).
# Uses a throwaway venv outside the repo for Pillow + numpy.
set -euo pipefail
cd "$(dirname "$0")/.."

VENV="$HOME/.cache/scanman-icon-venv"
if [ ! -x "$VENV/bin/python" ]; then
    /usr/bin/python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet pillow numpy
fi

"$VENV/bin/python" scripts/make_icon_master.py design/icon-source-v7-1.jpg design/AppIcon-1024.png

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
(cd app && { [ -d node_modules ] || npm ci; } && node_modules/.bin/tauri icon ../design/AppIcon-1024.png -o "$WORK")
for icon in 32x32.png 128x128.png 128x128@2x.png icon.icns icon.ico; do
    cp "$WORK/$icon" "app/src-tauri/icons/$icon"
done
echo "Wrote design/AppIcon-1024.png and app/src-tauri/icons"
