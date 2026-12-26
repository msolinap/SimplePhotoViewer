# Build plan

The initial implementation and ARM64 DMG packaging scripts are now available. See the README for build and usage instructions.

## Scope

- Native macOS application for Apple silicon (ARM64 only).
- Open JPEG, PNG, HEIC, TIFF, GIF and WebP files from Finder.
- Left and right arrow keys navigate images in the same folder, sorted by natural filename order. Navigation wraps in both directions.
- Opening each image resets zoom to fit the window.
- Command-+ and Command-- zoom in and out. Support the keyboard layout's shifted plus key as appropriate.
- Dragging the image pans it. Use a grab cursor for the default interaction.
- Resizing or maximizing the window automatically fits the image.
- Include a floating vertical toolbar with basic viewing controls and room for future actions.

## Implementation

1. Create a native Swift/AppKit application with an image view and a floating toolbar.
2. Register supported image types in the app bundle so Finder can open files with it.
3. Enumerate supported files in the opened file's directory, sort by filename, and track the current image.
4. Use system image decoding where available. Load on demand and keep a bounded cache of adjacent images.
5. Implement zoom, pan, fit-on-resize, keyboard shortcuts and cursor feedback.
6. Test navigation, wrapping, format support, large images and Finder launch behavior on Apple silicon.

## Repository and distribution

- Keep source, build scripts, tests and documentation in Git. Exclude generated builds and local settings.
- Prepare a reproducible ARM64 release build and a DMG containing the app and an Applications shortcut.
- Document installation and GitHub release steps. Publishing to GitHub is a separate action.

## Considerations

- Finder's current sort order can differ from filename order. The app will use its own natural filename ordering.
- Directory access must work when opening an individual file from Finder. Evaluate sandbox and permission behavior before distribution.
- Animated GIF behavior and toolbar appearance remain implementation choices. Start with a compact toolbar and support animation where system decoding permits.
- A DMG alone does not establish Developer ID signing or notarization. Public distribution may require an Apple Developer account and release credentials.
