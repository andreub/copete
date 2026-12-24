#!/bin/bash
# Regenerates Resources/Copete.icns and docs/logo.png from Sources/Copete/BirdShape.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Copete.iconset"
swiftc Sources/Copete/BirdShape.swift scripts/icon/main.swift -o "$work/render"
"$work/render" "$work/Copete.iconset"
iconutil -c icns "$work/Copete.iconset" -o Resources/Copete.icns
cp "$work/Copete.iconset/icon_128x128@2x.png" docs/logo.png
echo "Wrote Resources/Copete.icns and docs/logo.png"
