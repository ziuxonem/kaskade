#!/bin/bash
# Builds Kaskade, installs it to /Applications (quitting the running copy) and launches it.
set -euo pipefail
cd "$(dirname "$0")"
CACHE="$HOME/may/app/swift-module-cache"
mkdir -p "$CACHE"
swift build -c release -Xswiftc -module-cache-path -Xswiftc "$CACHE"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Kaskade.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Kaskade "$APP/Contents/MacOS/Kaskade"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable identity keeps the Keychain from asking again after each rebuild (ad hoc signatures
# change every build). Uses a local signing certificate named "Kaskade Local Signing" if the
# login keychain has one; otherwise signs ad hoc.
if security find-identity -p codesigning | grep -q '"Kaskade Local Signing"'; then
    codesign --force --sign "Kaskade Local Signing" "$APP"
else
    codesign --force --sign - "$APP"
fi

pkill -x Kaskade 2>/dev/null || true
pkill -x QB 2>/dev/null || true # the app's earlier name
sleep 0.5
rm -rf /Applications/Kaskade.app /Applications/QB.app
cp -R "$APP" /Applications/Kaskade.app
echo "Installed /Applications/Kaskade.app"
open /Applications/Kaskade.app
