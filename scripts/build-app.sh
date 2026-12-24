#!/bin/bash
# Builds dist/Copete.app. Set COPETE_SIGN_IDENTITY to choose the certificate.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Copete
swift build -c release --product copete-cli
app=dist/Copete.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
bin=$(swift build -c release --show-bin-path)
cp "$bin/Copete" "$app/Contents/MacOS/"
cp "$bin/copete-cli" "$app/Contents/Helpers/copete"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Copete.icns "$app/Contents/Resources/"

# With a stable certificate macOS remembers the permissions after each build.
identity="${COPETE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
if [[ -z "$identity" ]]; then
    echo "No certificate found: signing ad hoc (macOS will ask for permissions after each build)"
    identity=-
fi
codesign --force --options runtime --identifier es.0xf1.copete.cli --sign "$identity" "$app/Contents/Helpers/copete"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"
