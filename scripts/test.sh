#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
source scripts/webp-env.sh
xcrun swiftc -module-cache-path "$PWD/build/module-cache" Sources/Navigation.swift Tests/main.swift -o build/navigation-tests
./build/navigation-tests
xcrun swiftc -module-cache-path "$PWD/build/module-cache" -framework AppKit -framework ImageIO \
    -framework UniformTypeIdentifiers "${WEBP_LINK[@]}" Sources/ImageLoader.swift Sources/ImageEdits.swift Sources/JPEGQuality.swift Tests/Images/main.swift -o build/image-tests
./build/image-tests
