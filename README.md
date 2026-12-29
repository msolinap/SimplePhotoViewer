# SimplePhotoViewer

A lightweight, native Apple silicon image viewer inspired by IrfanView. Built with Swift, AppKit, ImageIO and a statically linked libwebp codec.

![SimplePhotoViewer app screenshot](App%20Screenshot.png)

## Use

Open a JPEG, PNG, HEIC, TIFF, GIF or WebP image with the app from Finder using **Open With**. To make it the default for a format, use Finder’s **Get Info** → **Open with** → **Change All**.

| Control | Action |
| --- | --- |
| Left / Right arrow | Previous / next image in natural filename order, with wrapping |
| Command-+ / Command-- | Zoom in / out |
| Click and drag | Pan the image |
| Command-0 | Fit to window |
| Command-O | Open an image |
| Control-Command-F | Toggle full screen |
| Crop toolbar button | Drag a rectangle, resize its corners or move it |
| Return / Esc | Apply / cancel the crop |
| Rotate Left / Right toolbar buttons | Rotate by 90° |
| Command-Z / Command-Shift-Z | Undo / redo |
| Command-S / Command-Shift-S | Save / Save As |

Each new image and window resize resets the view to fit. The floating toolbar offers open, navigation, zoom, fit, crop and rotation controls. Animated GIFs and WebP images play with their frame timing and loop settings.

Crop dimensions appear in pixels in the bottom bar. Leaving an edited image prompts for Save, Save As, Discard or Cancel. Saving replaces the original. Save As makes the new file the active image. Animation frames, timing and looping are retained for GIF and WebP exports.

JPEG saves automatically match the source’s quantization tables to the closest macOS encoder setting. The match is approximate for JPEGs from other encoders. Images without a JPEG source use a quality setting of 0.9. JPEG saves still recompress the image and can lose quality. WebP export uses lossless 8-bit sRGB pixels and omits EXIF, XMP and color-profile metadata. The app warns before these exports. Multi-page files other than animated GIF and WebP cannot be exported safely.

## Build

Requirements are an Apple silicon Mac, macOS 13 or later, Apple’s command-line developer tools, and CMake. Install the tools with `xcode-select --install` and CMake with `brew install cmake` if needed.

```sh
./scripts/test.sh
./scripts/build.sh
./scripts/package-dmg.sh
```

The app is written to `build/SimplePhotoViewer.app` and the disk image to `build/SimplePhotoViewer-<version>-arm64.dmg`. Open the DMG and drag the app to Applications.

The app icon is a framed mountain photograph on a blue tile. Its vector artwork is drawn at each icon size by `scripts/make-icon.swift` during the build.

## Distribution

Builds are ARM64-only and ad hoc signed. For public distribution, configure Developer ID signing and Apple notarization before uploading the DMG to a GitHub release. Gatekeeper may warn about an unnotarized download. Release artifacts and local build caches are excluded from Git.

The pinned libwebp 1.6.0 source archive in `ThirdParty` is verified by SHA-256 and built statically for macOS 13. Its BSD license and patent grant are included in the app bundle. No Homebrew libraries are required at runtime.

See [BUILD_PLAN.md](BUILD_PLAN.md) for the original scope and design considerations.
