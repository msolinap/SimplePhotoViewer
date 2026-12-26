import AppKit

final class ImageCanvas: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var imageRect = NSRect.zero
    var pixelSize = NSSize.zero
    var cropMode = false {
        didSet {
            if !cropMode { selection = nil }
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }
    private(set) var selection: CGRect? {
        didSet { onSelectionChange?(selection); needsDisplay = true }
    }
    var onSelectionChange: ((CGRect?) -> Void)?
    private var dragStart: NSPoint?
    private var scrollStart = NSPoint.zero
    private enum CropDrag {
        case resize(CGPoint)
        case move(CGPoint, CGRect)
    }
    private var cropDrag: CropDrag?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cropMode ? .crosshair : .openHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: nil)
        if cropMode, let selection {
            let rect = viewRect(selection)
            let shade = NSBezierPath(rect: imageRect)
            shade.appendRect(rect)
            shade.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.45).setFill()
            shade.fill()
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 1.5
            border.stroke()
            NSColor.white.setFill()
            for corner in corners(rect) {
                NSBezierPath(rect: NSRect(x: corner.x - 4, y: corner.y - 4, width: 8, height: 8)).fill()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if cropMode {
            let point = convert(event.locationInWindow, from: nil)
            guard imageRect.contains(point) else { return }
            let pixel = pixelPoint(point)
            if let selection {
                let rect = viewRect(selection)
                let handles = corners(rect)
                if let handle = handles.firstIndex(where: { hypot($0.x - point.x, $0.y - point.y) <= 10 }) {
                    let opposite = handles[(handle + 2) % 4]
                    cropDrag = .resize(pixelPoint(opposite))
                    return
                }
                if rect.contains(point) {
                    cropDrag = .move(pixel, selection)
                    return
                }
            }
            cropDrag = .resize(pixel)
            selection = nil
            return
        }
        guard image != nil, let clip = enclosingScrollView?.contentView else { return }
        dragStart = NSEvent.mouseLocation
        scrollStart = clip.bounds.origin
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        if cropMode, let cropDrag {
            let point = pixelPoint(convert(event.locationInWindow, from: nil))
            switch cropDrag {
            case .resize(let anchor):
                let x = floor(min(anchor.x, point.x)), y = floor(min(anchor.y, point.y))
                let width = ceil(max(anchor.x, point.x)) - x
                let height = ceil(max(anchor.y, point.y)) - y
                selection = width > 0 && height > 0 ? CGRect(x: x, y: y, width: width, height: height) : nil
            case .move(let start, let rect):
                let x = min(max(0, rect.minX + round(point.x - start.x)), pixelSize.width - rect.width)
                let y = min(max(0, rect.minY + round(point.y - start.y)), pixelSize.height - rect.height)
                selection = CGRect(x: x, y: y, width: rect.width, height: rect.height)
            }
            return
        }
        guard let dragStart, let scroll = enclosingScrollView else { return }
        let point = NSEvent.mouseLocation
        let origin = NSPoint(x: scrollStart.x + dragStart.x - point.x,
                             y: scrollStart.y + point.y - dragStart.y)
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func mouseUp(with event: NSEvent) {
        cropDrag = nil
        if dragStart != nil {
            dragStart = nil
            NSCursor.pop()
        }
    }

    private func pixelPoint(_ point: CGPoint) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0 else { return .zero }
        return CGPoint(x: min(pixelSize.width, max(0, (point.x - imageRect.minX) / imageRect.width * pixelSize.width)),
                       y: min(pixelSize.height, max(0, (point.y - imageRect.minY) / imageRect.height * pixelSize.height)))
    }

    private func viewRect(_ rect: CGRect) -> CGRect {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return .zero }
        return CGRect(x: imageRect.minX + rect.minX / pixelSize.width * imageRect.width,
                      y: imageRect.minY + rect.minY / pixelSize.height * imageRect.height,
                      width: rect.width / pixelSize.width * imageRect.width,
                      height: rect.height / pixelSize.height * imageRect.height)
    }

    private func corners(_ rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }
}

final class ViewerRoot: NSView {
    let scroll = NSScrollView()
    let toolbar = NSVisualEffectView()
    let status = NSTextField(labelWithString: "")
    let applyButton = NSButton(title: "Apply", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    var cropControlsVisible = false {
        didSet {
            applyButton.isHidden = !cropControlsVisible
            cancelButton.isHidden = !cropControlsVisible
            needsLayout = true
        }
    }
    var onViewportChange: (() -> Void)?
    private var lastSize = NSSize.zero

    override func layout() {
        super.layout()
        let statusHeight: CGFloat = 26
        scroll.frame = NSRect(x: 0, y: statusHeight, width: bounds.width, height: max(0, bounds.height - statusHeight))
        status.frame = NSRect(x: 12, y: 4, width: max(0, bounds.width - (cropControlsVisible ? 170 : 24)), height: 18)
        applyButton.frame = NSRect(x: bounds.width - 150, y: 2, width: 65, height: 22)
        cancelButton.frame = NSRect(x: bounds.width - 80, y: 2, width: 70, height: 22)
        let size = scroll.contentSize
        if size != lastSize {
            lastSize = size
            onViewportChange?()
        }
        let toolbarSize = toolbar.fittingSize
        toolbar.frame = NSRect(x: bounds.maxX - toolbarSize.width - 12,
                               y: bounds.maxY - toolbarSize.height - 12,
                               width: toolbarSize.width, height: toolbarSize.height)
    }
}
