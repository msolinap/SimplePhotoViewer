#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Build on an Apple silicon Mac using a native ARM64 shell." >&2
    exit 1
fi

APP="build/SimplePhotoViewer.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
source scripts/webp-env.sh
SDK="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -O -module-cache-path "$PWD/build/module-cache" -target arm64-apple-macosx13.0 -sdk "$SDK" \
    -framework AppKit -framework ImageIO -framework UniformTypeIdentifiers \
    "${WEBP_LINK[@]}" Sources/*.swift -o "$APP/Contents/MacOS/SimplePhotoViewer"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p build/icon
xcrun swiftc -module-cache-path "$PWD/build/module-cache" -framework AppKit \
    scripts/make-icon.swift -o build/icon/make-icon
build/icon/make-icon build/icon/SimplePhotoViewer.iconset
iconutil -c icns build/icon/SimplePhotoViewer.iconset -o "$APP/Contents/Resources/SimplePhotoViewer.icns"
cp ThirdParty/libwebp-COPYING.txt "$APP/Contents/Resources/"
cp ThirdParty/libwebp-PATENTS.txt "$APP/Contents/Resources/"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
