#!/bin/bash
# Regenerates Resources/AppIcon.icns from Resources/AppIcon.svg (the master).
# Needs Xcode or the Command Line Tools (swiftc, iconutil).
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

swiftc -O -o "$WORK/render-icon" scripts/render-icon.swift
mkdir -p "$WORK/png"
"$WORK/render-icon" Resources/AppIcon.svg "$WORK/png"

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    cp "$WORK/png/icon_${size}.png" "$SET/icon_${size}x${size}.png"
    cp "$WORK/png/icon_$((size * 2)).png" "$SET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
