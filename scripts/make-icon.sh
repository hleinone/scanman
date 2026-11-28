#!/bin/bash
# Regenerates Resources/AppIcon-1024.png and Resources/AppIcon.icns from the
# Gemini master design/icon-source-v7-1.jpg (via scripts/make_icon_master.py).
# Uses a throwaway venv outside the repo for Pillow + numpy; needs sips and iconutil.
set -euo pipefail
cd "$(dirname "$0")/.."

VENV="$HOME/.cache/scanman-icon-venv"
if [ ! -x "$VENV/bin/python" ]; then
    /usr/bin/python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet pillow numpy
fi

"$VENV/bin/python" scripts/make_icon_master.py design/icon-source-v7-1.jpg Resources/AppIcon-1024.png

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon-1024.png --out "$SET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) Resources/AppIcon-1024.png --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon-1024.png and Resources/AppIcon.icns"
