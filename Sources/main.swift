import AppKit
import UniformTypeIdentifiers

final class ViewerController: NSObject, NSWindowDelegate, NSMenuItemValidation {
    let window: NSWindow
    private let root = ViewerRoot()
    private let canvas = ImageCanvas()
    private var loader = ImageLoader()
    private var files: [URL] = []
    private var index = 0
    private var imageSize = NSSize.zero
    private var zoom: CGFloat = 1
    private var fitting = true
    private var animation: Timer?
    private var frameIndex = 0
    private var completedRepeats = 0
    private var keyMonitor: Any?
    private let emptyLabel = NSTextField(labelWithString: "Open an image to begin")
    private var history: [[ImageEdit]] = [[]]
    private var historyIndex = 0
    private let rendered = NSCache<NSNumber, NSImage>()
    private var currentURL: URL? { files.indices.contains(index) ? files[index] : nil }
    private var edits: [ImageEdit] { history[historyIndex] }
    private var isDirty: Bool { !edits.isEmpty }

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 650),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "SimplePhotoViewer"
        window.minSize = NSSize(width: 440, height: 440)
        window.delegate = self
        window.contentView = root
        window.center()
        root.addSubview(root.scroll)
        root.status.textColor = .secondaryLabelColor
        root.addSubview(root.status)
        root.applyButton.target = self
        root.applyButton.action = #selector(applyCrop)
        root.cancelButton.target = self
        root.cancelButton.action = #selector(cancelCrop)
        for button in [root.applyButton, root.cancelButton] {
            button.bezelStyle = .rounded
            button.isHidden = true
            root.addSubview(button)
        }
        rendered.countLimit = 8
        canvas.onSelectionChange = { [weak self] selection in self?.updateStatus(selection) }
        root.scroll.hasHorizontalScroller = true
        root.scroll.hasVerticalScroller = true
        root.scroll.scrollerStyle = .overlay
        root.scroll.autohidesScrollers = true
        root.scroll.borderType = .noBorder
        root.scroll.documentView = canvas
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor)
        ])
        configureToolbar()
        root.onViewportChange = { [weak self] in self?.fit() }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window.isKeyWindow else { return event }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if self.canvas.cropMode && modifiers.intersection([.command, .option, .control]).isEmpty {
                if event.keyCode == 36 || event.keyCode == 76 { self.applyCrop(); return nil }
                if event.keyCode == 53 { self.cancelCrop(); return nil }
            }
            if modifiers.contains(.command), !modifiers.contains(.option), !modifiers.contains(.control) {
                switch event.charactersIgnoringModifiers {
                case "+", "=": self.zoomIn(); return nil
                case "-": self.zoomOut(); return nil
                default: break
                }
            }
            if modifiers.intersection([.command, .option, .control, .shift]).isEmpty {
                if event.keyCode == 123 { self.previous(); return nil }
                if event.keyCode == 124 { self.next(); return nil }
            }
            return event
        }
    }

    private func configureToolbar() {
        let effect = root.toolbar
        effect.material = .popover
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
        effect.layer?.masksToBounds = true
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        let actions: [(String, String, Selector)] = [
            ("folder", "Open image", #selector(openPanel)),
            ("chevron.left", "Previous image", #selector(previous)),
            ("chevron.right", "Next image", #selector(next)),
            ("plus.magnifyingglass", "Zoom in", #selector(zoomIn)),
            ("minus.magnifyingglass", "Zoom out", #selector(zoomOut)),
            ("arrow.up.left.and.arrow.down.right", "Fit to window", #selector(fit)),
            ("rotate.left", "Rotate left", #selector(rotateLeft)),
            ("rotate.right", "Rotate right", #selector(rotateRight)),
            ("crop", "Crop", #selector(startCrop))
        ]
        for (symbol, label, action) in actions {
            let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!,
                                  target: self, action: action)
            button.bezelStyle = .texturedRounded
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 32),
                                         button.heightAnchor.constraint(equalToConstant: 28)])
            stack.addArrangedSubview(button)
        }
        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 7),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -7),
            stack.topAnchor.constraint(equalTo: effect.topAnchor, constant: 7),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -7)
        ])
        root.addSubview(effect)
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func open(_ url: URL) {
        guard ImageNavigation.isSupported(url) else { return }
        // Finder can deliver an open request while a save prompt is showing. Wait for
        // the prompt to finish so the image it refers to is not swapped underneath it.
        // Modal dialogs do not run the default mode, so this fires once they are done.
        if NSApp.modalWindow != nil {
            RunLoop.main.perform(inModes: [.default]) { [weak self] in self?.open(url) }
            return
        }
        let selected = url.standardizedFileURL
        if selected == currentURL { show(); return }
        guard confirmLeave() else { return }
        openDocument(selected)
    }

    private func openDocument(_ selected: URL) {
        let siblings: [URL]
        do {
            siblings = try ImageNavigation.images(in: selected.deletingLastPathComponent())
        } catch {
            siblings = [selected]
        }
        let normalized = siblings.map { $0.standardizedFileURL }
        let position = normalized.firstIndex(of: selected)
        if load(selected) {
            files = position == nil ? [selected] : normalized
            index = position ?? 0
            updateTitle()
            show()
        }
    }

    @discardableResult private func load(_ url: URL) -> Bool {
        let candidate = ImageLoader()
        guard let image = candidate.open(url) else {
            let alert = NSAlert()
            alert.messageText = "Unable to open image"
            alert.informativeText = url.lastPathComponent
            alert.alertStyle = .warning
            alert.runModal()
            return false
        }
        animation?.invalidate()
        animation = nil
        loader = candidate
        history = [[]]
        historyIndex = 0
        rendered.removeAllObjects()
        cancelCrop()
        frameIndex = 0
        completedRepeats = 0
        canvas.image = image
        imageSize = image.size
        emptyLabel.isHidden = true
        fit()
        scheduleFrame()
        return true
    }

    private func scheduleFrame() {
        guard loader.frameCount > 1 else { return }
        animation = Timer.scheduledTimer(withTimeInterval: loader.duration(at: frameIndex), repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.frameIndex == self.loader.frameCount - 1 {
                guard let loops = self.loader.loopCount, loops == 0 || self.completedRepeats < loops else { return }
                self.completedRepeats += 1
            }
            self.frameIndex = (self.frameIndex + 1) % self.loader.frameCount
            if let image = self.renderFrame(at: self.frameIndex) { self.canvas.image = image }
            self.scheduleFrame()
        }
    }

    private func updateTitle() {
        guard files.indices.contains(index) else { return }
        window.title = "\(files[index].lastPathComponent) — \(index + 1) of \(files.count)"
        window.isDocumentEdited = isDirty
        updateStatus(canvas.selection)
    }

    private func move(_ step: Int) {
        guard let target = ImageNavigation.nextIndex(index, step: step, count: files.count), target != index else { return }
        let url = files[target]
        guard confirmLeave() else { return }
        openDocument(url)
    }

    @objc func previous() { move(-1) }
    @objc func next() { move(1) }

    private func renderFrame(at index: Int) -> NSImage? {
        if edits.isEmpty { return loader.frame(at: index) }
        let key = NSNumber(value: index)
        if let cached = rendered.object(forKey: key) { return cached }
        guard let source = loader.cgFrame(at: index), let result = ImageEdits.render(source, edits: edits) else { return nil }
        let image = ImageEdits.nsImage(result)
        rendered.setObject(image, forKey: key)
        return image
    }

    private func refreshEdits() {
        rendered.removeAllObjects()
        if let image = renderFrame(at: frameIndex) {
            canvas.image = image
            imageSize = image.size
            fit()
        }
        updateTitle()
    }

    private func addEdit(_ edit: ImageEdit) {
        guard currentURL != nil else { return }
        var next = edits
        next.append(edit)
        // Verify the operation before committing it to history.
        guard let source = loader.cgFrame(at: frameIndex), ImageEdits.render(source, edits: next) != nil else {
            NSSound.beep()
            return
        }
        history = Array(history.prefix(historyIndex + 1))
        history.append(next)
        historyIndex += 1
        refreshEdits()
    }

    @objc func rotateLeft() {
        cancelCrop()
        addEdit(.counterclockwise)
    }

    @objc func rotateRight() {
        cancelCrop()
        addEdit(.clockwise)
    }

    @objc func startCrop() {
        guard currentURL != nil else { return }
        if canvas.cropMode { cancelCrop(); return }
        canvas.pixelSize = imageSize
        canvas.cropMode = true
        updateStatus(nil)
    }

    @objc func applyCrop() {
        guard canvas.cropMode, let selection = canvas.selection else { return }
        cancelCrop()
        let full = CGRect(origin: .zero, size: imageSize)
        if selection != full { addEdit(.crop(selection)) }
    }

    @objc func cancelCrop() {
        canvas.cropMode = false
        updateStatus(nil)
    }

    private func updateStatus(_ selection: CGRect?) {
        root.cropControlsVisible = canvas.cropMode
        root.applyButton.isEnabled = selection != nil
        if canvas.cropMode {
            if let selection {
                root.status.stringValue = "Crop  \(Int(selection.width)) × \(Int(selection.height)) px"
            } else {
                root.status.stringValue = "Drag to select a crop area"
            }
        } else if imageSize.width > 0 {
            root.status.stringValue = "\(Int(imageSize.width)) × \(Int(imageSize.height)) px" + (isDirty ? "   ·   Edited" : "")
        } else {
            root.status.stringValue = ""
        }
    }

    @objc func undoEdit() {
        cancelCrop()
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        refreshEdits()
    }

    @objc func redoEdit() {
        cancelCrop()
        guard historyIndex + 1 < history.count else { return }
        historyIndex += 1
        refreshEdits()
    }

    // The image and edits are passed in, captured before any dialog was shown, so a
    // save always writes the image the user was asked about.
    @discardableResult private func save(_ loader: ImageLoader, edits: [ImageEdit], to url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "webp" || ext == "jpg" || ext == "jpeg" {
            let warning = NSAlert()
            if ext == "webp" {
                warning.messageText = "Save WebP without metadata?"
                warning.informativeText = "WebP export preserves animation but removes EXIF, XMP and color-profile metadata. Pixels are converted to 8-bit sRGB."
            } else {
                warning.messageText = "Save as JPEG?"
                warning.informativeText = "The app will match the source JPEG’s estimated quality when possible. Recompression may still reduce image quality."
            }
            warning.addButton(withTitle: "Save")
            warning.addButton(withTitle: "Cancel")
            guard warning.runModal() == .alertFirstButtonReturn else { return false }
        }
        do {
            try ImageExporter.write(loader: loader, edits: edits, to: url)
            openDocument(url.standardizedFileURL)
            return true
        } catch {
            let alert = NSAlert()
            alert.messageText = "Unable to save image"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
            return false
        }
    }

    @objc func saveOriginal() {
        guard isDirty, let currentURL else { return }
        save(loader, edits: edits, to: currentURL)
    }

    @objc func saveAs() {
        guard let currentURL else { return }
        _ = saveAsInteractively(loader, edits: edits, from: currentURL)
    }

    private func saveAsInteractively(_ loader: ImageLoader, edits: [ImageEdit], from currentURL: URL) -> Bool {
        let panel = NSSavePanel()
        let accessory = ExportFormatAccessory(panel: panel, animated: loader.frameCount > 1,
                                               preferredExtension: currentURL.pathExtension)
        panel.nameFieldStringValue = currentURL.deletingPathExtension().lastPathComponent
            + "." + accessory.selectedExtension
        panel.accessoryView = accessory.view
        guard withExtendedLifetime(accessory, { panel.runModal() }) == .OK, let url = panel.url else { return false }
        return save(loader, edits: edits, to: url)
    }

    func confirmLeave() -> Bool {
        guard isDirty, let currentURL else { return true }
        let loader = self.loader, edits = self.edits
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(currentURL.lastPathComponent)”?"
        alert.informativeText = "Your edits will be lost if you discard them. Saving replaces the original file."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Save As…")
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save(loader, edits: edits, to: currentURL)
        case .alertSecondButtonReturn: return saveAsInteractively(loader, edits: edits, from: currentURL)
        case .alertThirdButtonReturn:
            history = [[]]
            historyIndex = 0
            refreshEdits()
            return true
        default: return false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmLeave() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(saveOriginal): return isDirty
        case #selector(saveAs), #selector(startCrop), #selector(rotateLeft), #selector(rotateRight):
            return currentURL != nil
        case #selector(undoEdit): return historyIndex > 0
        case #selector(redoEdit): return historyIndex + 1 < history.count
        default: return true
        }
    }

    @objc func fit() {
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        fitting = true
        let size = root.scroll.contentSize
        guard size.width > 0, size.height > 0 else { return }
        zoom = min(size.width / imageSize.width, size.height / imageSize.height)
        layoutImage()
    }

    @objc func zoomIn() { changeZoom(by: 1.25) }
    @objc func zoomOut() { changeZoom(by: 0.8) }

    private func changeZoom(by factor: CGFloat) {
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let rect = canvas.imageRect
        let visible = root.scroll.contentView.bounds
        let center = NSPoint(x: (visible.midX - rect.minX) / max(rect.width, 1),
                             y: (visible.midY - rect.minY) / max(rect.height, 1))
        fitting = false
        zoom = min(32, max(0.001, zoom * factor))
        layoutImage(center: center)
    }

    private func layoutImage(center: NSPoint? = nil) {
        let viewport = root.scroll.contentSize
        let scaled = NSSize(width: imageSize.width * zoom, height: imageSize.height * zoom)
        let size = NSSize(width: max(viewport.width, scaled.width), height: max(viewport.height, scaled.height))
        canvas.frame = NSRect(origin: .zero, size: size)
        canvas.imageRect = NSRect(x: (size.width - scaled.width) / 2, y: (size.height - scaled.height) / 2,
                                  width: scaled.width, height: scaled.height)
        canvas.needsDisplay = true
        let point = center ?? NSPoint(x: 0.5, y: 0.5)
        let desired = NSPoint(x: canvas.imageRect.minX + point.x * scaled.width - viewport.width / 2,
                              y: canvas.imageRect.minY + point.y * scaled.height - viewport.height / 2)
        let clip = root.scroll.contentView
        var bounds = clip.bounds
        bounds.origin = desired
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        root.scroll.reflectScrolledClipView(clip)
    }

    @objc func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ImageNavigation.extensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let viewer = ViewerController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        viewer.show()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first(where: ImageNavigation.isSupported) { viewer.open(url) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        viewer.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        viewer.confirmLeave() ? .terminateNow : .terminateCancel
    }

    private func installMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func item(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, target: AnyObject?) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = target
            menu.addItem(entry)
        }
        let app = submenu("SimplePhotoViewer")
        item(app, "About SimplePhotoViewer", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", target: NSApp)
        app.addItem(.separator())
        item(app, "Quit SimplePhotoViewer", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let file = submenu("File")
        item(file, "Open…", #selector(ViewerController.openPanel), "o", target: viewer)
        item(file, "Save", #selector(ViewerController.saveOriginal), "s", target: viewer)
        item(file, "Save As…", #selector(ViewerController.saveAs), "s", target: viewer)
        file.items.last?.keyEquivalentModifierMask = [.command, .shift]
        item(file, "Close", #selector(NSWindow.performClose(_:)), "w", target: viewer.window)
        let edit = submenu("Edit")
        item(edit, "Undo", #selector(ViewerController.undoEdit), "z", target: viewer)
        item(edit, "Redo", #selector(ViewerController.redoEdit), "z", target: viewer)
        edit.items.last?.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        item(edit, "Crop", #selector(ViewerController.startCrop), "", target: viewer)
        item(edit, "Rotate Left", #selector(ViewerController.rotateLeft), "", target: viewer)
        item(edit, "Rotate Right", #selector(ViewerController.rotateRight), "", target: viewer)
        let view = submenu("View")
        item(view, "Previous Image", #selector(ViewerController.previous), "", target: viewer)
        item(view, "Next Image", #selector(ViewerController.next), "", target: viewer)
        view.addItem(.separator())
        item(view, "Zoom In", #selector(ViewerController.zoomIn), "", target: viewer)
        item(view, "Zoom Out", #selector(ViewerController.zoomOut), "", target: viewer)
        item(view, "Fit to Window", #selector(ViewerController.fit), "0", target: viewer)
        item(view, "Toggle Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", target: viewer.window)
        view.items.last?.keyEquivalentModifierMask = [.command, .control]
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
