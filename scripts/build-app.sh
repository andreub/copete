#!/bin/bash
# Builds dist/Copete.app. Set COPETE_SIGN_IDENTITY to choose the certificate.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Copete
app=dist/Copete.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Copete" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Copete.icns "$app/Contents/Resources/"

# With a stable certificate macOS remembers the permissions after each build.
identity="${COPETE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
if [[ -z "$identity" ]]; then
    echo "No certificate found: signing ad hoc (macOS will ask for permissions after each build)"
    identity=-
fi
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"
