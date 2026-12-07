#!/usr/bin/env bash
# build.sh — build or repackage the Orora player bundle.
#
# Usage:  ./build.sh [debug|release]
#   debug (default): builds with the Swift debug toolchain settings.
#   release:         optimised build.
set -euo pipefail

cd "$(dirname "$0")"

CONFIG="${1:-debug}"
swift build -c "$CONFIG"

APP="build/Orora Player.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

# Copy the executable into the bundle.
cp ".build/$CONFIG/Orora" "build/Orora Player.app/Contents/MacOS/Orora"

# Bundle property list (includes CFBundleIconFile = AppIcon).
cp Resources/Info.plist "build/Orora Player.app/Contents/Info.plist"

# Optional icon (ignore the failure when no icon is present yet).
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "build/Orora Player.app/Contents/Resources/AppIcon.icns"
fi

# Code-sign the bundle (self-sign for local use).
codesign --force --deep --sign - "build/Orora Player.app"

echo "Built build/Orora Player.app (config=$CONFIG)"
