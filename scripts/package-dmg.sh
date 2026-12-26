#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="build/SimplePhotoViewer-${VERSION}-arm64.dmg"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/photo-viewer-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
ditto "build/SimplePhotoViewer.app" "$STAGE/SimplePhotoViewer.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "SimplePhotoViewer" -srcfolder "$STAGE" \
    -format UDZO -ov "$DMG"
echo "Created $DMG"
