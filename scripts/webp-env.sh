#!/bin/bash
# Sourced by build and test scripts. Build the pinned codec for the app's deployment target.
command -v cmake >/dev/null || { echo "Install CMake with: brew install cmake" >&2; exit 1; }
WEBP_ARCHIVE="$PWD/ThirdParty/libwebp-1.6.0.tar.gz"
WEBP_HASH="e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"
echo "$WEBP_HASH  $WEBP_ARCHIVE" | shasum -a 256 -c - >/dev/null
WEBP_SOURCE="$PWD/build/libwebp-1.6.0"
WEBP_BUILD="$PWD/build/webp-static"
if [[ ! -f "$WEBP_SOURCE/CMakeLists.txt" ]]; then
    tar -xzf "$WEBP_ARCHIVE" -C build
fi
cmake -S "$WEBP_SOURCE" -B "$WEBP_BUILD" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
    -DBUILD_SHARED_LIBS=OFF -DWEBP_BUILD_LIBWEBPMUX=ON \
    -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF \
    -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_VWEBP=OFF \
    -DWEBP_BUILD_WEBPINFO=OFF -DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF >/dev/null
cmake --build "$WEBP_BUILD" --target webp webpdemux libwebpmux sharpyuv --parallel 4 >/dev/null
xcrun clang -O2 -arch arm64 -mmacosx-version-min=13.0 -I "$WEBP_SOURCE/src" \
    -c Sources/WebPBridge.c -o build/WebPBridge.o
WEBP_LINK=(-import-objc-header Sources/WebPBridge.h build/WebPBridge.o
    -Xlinker "$WEBP_BUILD/libwebpdemux.a"
    -Xlinker "$WEBP_BUILD/libwebpmux.a"
    -Xlinker "$WEBP_BUILD/libwebp.a"
    -Xlinker "$WEBP_BUILD/libsharpyuv.a")
