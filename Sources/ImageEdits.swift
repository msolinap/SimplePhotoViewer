import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageEdit: Equatable {
    case crop(CGRect)
    case clockwise
    case counterclockwise
}

enum ImageEdits {
    static func render(_ image: CGImage, edits: [ImageEdit]) -> CGImage? {
        var result = image
        for edit in edits {
            switch edit {
            case .crop(let rect):
                let bounds = CGRect(x: 0, y: 0, width: result.width, height: result.height)
                let clipped = rect.integral.intersection(bounds)
                guard !clipped.isNull, !clipped.isEmpty, let cropped = result.cropping(to: clipped) else { return nil }
                result = cropped
            case .clockwise, .counterclockwise:
                let width = result.width
                let height = result.height
                guard let context = rotationContext(for: result, width: height, height: width) else { return nil }
                context.interpolationQuality = .none
                if edit == .clockwise {
                    context.translateBy(x: 0, y: CGFloat(width))
                    context.rotate(by: -.pi / 2)
                } else {
                    context.translateBy(x: CGFloat(height), y: 0)
                    context.rotate(by: .pi / 2)
                }
                context.draw(result, in: CGRect(x: 0, y: 0, width: width, height: height))
                guard let rotated = context.makeImage() else { return nil }
                result = rotated
            }
        }
        return result
    }

    // Keeps the source's bit depth and color space, so rotating does not degrade the pixels.
    private static func rotationContext(for image: CGImage, width: Int, height: Int) -> CGContext? {
        func make(_ space: CGColorSpace, _ bits: Int, _ info: UInt32) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: bits,
                      bytesPerRow: 0, space: space, bitmapInfo: info)
        }
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let rgbAlpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
        let bits = image.bitsPerComponent <= 8 ? 8 : image.bitsPerComponent <= 16 ? 16 : 32
        let order: CGBitmapInfo = bits == 8 ? [] : bits == 16 ? .byteOrder16Little : .byteOrder32Little
        let float: CGBitmapInfo = bits == 32 || image.bitmapInfo.contains(.floatComponents) ? .floatComponents : []
        let layout = order.rawValue | float.rawValue

        let source = image.colorSpace
        let space = source?.model == .indexed ? source?.baseColorSpace : source
        if let space, space.supportsOutput {
            // Gray and CMYK bitmaps cannot carry an alpha channel.
            let alpha = space.model == .rgb ? rgbAlpha : .none
            if space.model == .rgb || opaque, let context = make(space, bits, layout | alpha.rawValue) {
                return context
            }
        }
        // Core Graphics cannot draw in this format. Use 16 bits and a gamut that holds the colors.
        let fallback = space?.model == .monochrome ? CGColorSpace.sRGB : CGColorSpace.rommrgb
        return make(CGColorSpace(name: fallback)!, 16, CGBitmapInfo.byteOrder16Little.rawValue | rgbAlpha.rawValue)
    }

    static func nsImage(_ image: CGImage) -> NSImage {
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static func flipped(_ image: CGImage, horizontally: Bool) -> CGImage? {
        guard let context = rotationContext(for: image, width: image.width, height: image.height) else { return nil }
        if horizontally {
            context.translateBy(x: CGFloat(image.width), y: 0)
            context.scaleBy(x: -1, y: 1)
        } else {
            context.translateBy(x: 0, y: CGFloat(image.height))
            context.scaleBy(x: 1, y: -1)
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}

enum ImageExportError: LocalizedError {
    case unsupported(String)
    case failed

    var errorDescription: String? {
        switch self {
        case .unsupported(let message): return message
        case .failed: return "The edited image could not be written."
        }
    }
}

enum ImageExporter {
    static func type(forExtension ext: String) -> UTType? {
        switch ext.lowercased() {
        case "jpg", "jpeg": return .jpeg
        case "png": return .png
        case "tif", "tiff": return .tiff
        case "gif": return .gif
        case "heic": return .heic
        case "heif": return .heif
        case "webp": return UTType(importedAs: "org.webmproject.webp", conformingTo: .image)
        default: return nil
        }
    }

    static func write(loader: ImageLoader, edits: [ImageEdit], to url: URL) throws {
        if url.pathExtension.lowercased() == "webp" {
            try writeWebP(loader: loader, edits: edits, to: url)
            return
        }
        guard let type = type(forExtension: url.pathExtension),
              let writable = CGImageDestinationCopyTypeIdentifiers() as? [String],
              writable.contains(type.identifier) else {
            throw ImageExportError.unsupported("This format cannot be written by macOS. Use Save As and choose a supported format.")
        }
        let gif = type.conforms(to: .gif)
        let jpegQuality = type.conforms(to: .jpeg) ? JPEGQuality.estimate(for: loader.url) : nil
        let webp = type.identifier == "org.webmproject.webp"
        if loader.frameCount > 1 && !gif && !webp {
            throw ImageExportError.unsupported("Animated images must be saved as GIF or WebP to preserve animation.")
        }
        if loader.isMultiImage && loader.frameCount == 1 {
            throw ImageExportError.unsupported("This multi-image file cannot be safely exported by this viewer.")
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString,
                                                                  loader.frameCount, nil) else { throw ImageExportError.failed }
        if loader.frameCount > 1, let loop = loader.loopCount {
            let dictionary: CFString = gif ? kCGImagePropertyGIFDictionary : kCGImagePropertyWebPDictionary
            let key: CFString = gif ? kCGImagePropertyGIFLoopCount : kCGImagePropertyWebPLoopCount
            CGImageDestinationSetProperties(destination, [dictionary: [key: loop]] as CFDictionary)
        }
        for index in 0..<loader.frameCount {
            guard let original = loader.cgFrame(at: index), let image = ImageEdits.render(original, edits: edits) else {
                throw ImageExportError.failed
            }
            var properties = loader.properties(at: index)
            properties[kCGImageDestinationLossyCompressionQuality] = jpegQuality ?? 1.0
            properties[kCGImagePropertyOrientation] = 1
            properties.removeValue(forKey: kCGImagePropertyPixelWidth)
            properties.removeValue(forKey: kCGImagePropertyPixelHeight)
            if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                properties[kCGImagePropertyTIFFDictionary] = tiff
            }
            if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = image.width
                exif[kCGImagePropertyExifPixelYDimension] = image.height
                properties[kCGImagePropertyExifDictionary] = exif
            }
            if loader.frameCount > 1 {
                let dictionary: CFString = gif ? kCGImagePropertyGIFDictionary : kCGImagePropertyWebPDictionary
                let delay: CFString = gif ? kCGImagePropertyGIFUnclampedDelayTime : kCGImagePropertyWebPUnclampedDelayTime
                let clamped: CFString = gif ? kCGImagePropertyGIFDelayTime : kCGImagePropertyWebPDelayTime
                properties[dictionary] = [delay: loader.duration(at: index), clamped: loader.duration(at: index)]
            }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw ImageExportError.failed }
        if loader.frameCount > 1 {
            guard let check = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(check) == loader.frameCount else {
                throw ImageExportError.unsupported("The system encoder cannot preserve all animation frames in this format. Try Save As GIF.")
            }
        }
        try replaceContents(of: url, with: data as Data)
    }

    // Atomic replacement keeps the original intact if writing fails. An existing file keeps
    // its Finder tags, permissions and other attributes, and a symbolic link stays a link.
    private static func replaceContents(of url: URL, with data: Data) throws {
        let files = FileManager.default
        let target = url.resolvingSymlinksInPath()
        guard files.fileExists(atPath: target.path) else {
            try data.write(to: target, options: .atomic)
            return
        }
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                   appropriateFor: target, create: true)
        defer { try? files.removeItem(at: folder) }
        let replacement = folder.appendingPathComponent(target.lastPathComponent)
        try data.write(to: replacement)
        _ = try files.replaceItemAt(target, withItemAt: replacement)
    }

    private static func writeWebP(loader: ImageLoader, edits: [ImageEdit], to url: URL) throws {
        guard !loader.isMultiImage || loader.frameCount > 1 else {
            throw ImageExportError.unsupported("This multi-image file cannot be safely exported by this viewer.")
        }
        var encoder: OpaquePointer?
        defer { spv_webp_encoder_destroy(encoder) }
        for index in 0..<loader.frameCount {
            guard let source = loader.cgFrame(at: index), let image = ImageEdits.render(source, edits: edits) else {
                throw ImageExportError.failed
            }
            let width = image.width, height = image.height
            if encoder == nil {
                encoder = spv_webp_encoder_create(Int32(width), Int32(height), Int32(loader.loopCount ?? 1))
            }
            guard let encoder,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let memory = context.data else {
                throw ImageExportError.unsupported("WebP supports images up to 16,383 pixels per side.")
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = memory.bindMemory(to: UInt8.self, capacity: width * height * 4)
            // libwebp expects straight alpha.
            for offset in stride(from: 0, to: width * height * 4, by: 4) {
                let alpha = Int(bytes[offset + 3])
                if alpha > 0 && alpha < 255 {
                    for channel in 0..<3 {
                        bytes[offset + channel] = UInt8(min(255, (Int(bytes[offset + channel]) * 255 + alpha / 2) / alpha))
                    }
                }
            }
            let duration = Int32(max(1, min(16_777_215, Int(loader.duration(at: index) * 1000 + 0.5))))
            guard spv_webp_encoder_add(encoder, bytes, Int32(width * 4), duration) != 0 else { throw ImageExportError.failed }
        }
        var bytes: UnsafeMutablePointer<UInt8>?
        var count = 0
        guard let encoder, spv_webp_encoder_finish(encoder, &bytes, &count) != 0, let bytes else { throw ImageExportError.failed }
        defer { spv_webp_free(bytes) }
        let data = Data(bytes: bytes, count: count)
        guard let check = data.withUnsafeBytes({ spv_webp_decoder_create($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) else {
            throw ImageExportError.failed
        }
        defer { spv_webp_decoder_destroy(check) }
        guard Int(spv_webp_frames(check)) == loader.frameCount else { throw ImageExportError.failed }
        try replaceContents(of: url, with: data)
    }
}

final class ExportFormatAccessory: NSObject {
    let view: NSView
    private let popup = NSPopUpButton()
    private weak var panel: NSSavePanel?
    private let formats: [(String, String, UTType)]

    var selectedExtension: String { formats[max(0, popup.indexOfSelectedItem)].1 }

    init(panel: NSSavePanel, animated: Bool, preferredExtension: String) {
        self.panel = panel
        let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        let candidates: [(String, String)] = [
            ("JPEG", "jpg"), ("PNG", "png"), ("HEIC", "heic"),
            ("TIFF", "tiff"), ("GIF", "gif"), ("WebP", "webp")
        ]
        formats = candidates.compactMap { name, ext in
            guard !animated || ext == "gif" || ext == "webp",
                  let type = ImageExporter.type(forExtension: ext),
                  ext == "webp" || writable.contains(type.identifier) else { return nil }
            return (name, ext, type)
        }
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.addArrangedSubview(NSTextField(labelWithString: "Format"))
        stack.addArrangedSubview(popup)
        view = stack
        super.init()
        popup.addItems(withTitles: formats.map { $0.0 })
        let preferred = preferredExtension.lowercased()
        let normalized = preferred == "jpeg" ? "jpg" : preferred == "tif" ? "tiff" : preferred
        if let index = formats.firstIndex(where: { $0.1 == normalized }) {
            popup.selectItem(at: index)
        } else if animated, let index = formats.firstIndex(where: { $0.1 == "gif" }) {
            popup.selectItem(at: index)
        } else if let index = formats.firstIndex(where: { $0.1 == "png" }) {
            popup.selectItem(at: index)
        }
        popup.target = self
        popup.action = #selector(changeFormat)
        if !formats.isEmpty { panel.allowedContentTypes = [formats[popup.indexOfSelectedItem].2] }
        stack.setFrameSize(stack.fittingSize)
    }

    @objc private func changeFormat() {
        guard let panel, formats.indices.contains(popup.indexOfSelectedItem) else { return }
        let format = formats[popup.indexOfSelectedItem]
        panel.allowedContentTypes = [format.2]
        panel.nameFieldStringValue = (panel.nameFieldStringValue as NSString).deletingPathExtension + "." + format.1
    }
}
