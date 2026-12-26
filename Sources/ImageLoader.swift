import AppKit
import ImageIO
import UniformTypeIdentifiers
import CoreImage

final class WebPFrames {
    private let decoder: OpaquePointer
    private static let context = CIContext(options: [.cacheIntermediates: false])
    let count: Int
    let loops: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let decoder = data.withUnsafeBytes({ bytes in
                  spv_webp_decoder_create(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
              }) else { return nil }
        self.decoder = decoder
        count = Int(spv_webp_frames(decoder))
        loops = Int(spv_webp_loops(decoder))
    }

    deinit { spv_webp_decoder_destroy(decoder) }

    func frame(at index: Int, orientation: Int) -> CGImage? {
        let width = Int(spv_webp_width(decoder)), height = Int(spv_webp_height(decoder))
        guard let bytes = spv_webp_frame(decoder, Int32(index), nil),
              let provider = CGDataProvider(data: Data(bytes: bytes, count: width * height * 4) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        guard (2...8).contains(orientation) else { return image }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: Int32(orientation))
        return Self.context.createCGImage(oriented, from: oriented.extent)
    }

    func duration(at index: Int) -> TimeInterval {
        var milliseconds: Int32 = 0
        guard spv_webp_frame(decoder, Int32(index), &milliseconds) != nil else { return 0.1 }
        return milliseconds > 0 ? Double(milliseconds) / 1000 : 0.1
    }
}

final class ImageLoader {
    private var source: CGImageSource?
    private var webp: WebPFrames?
    private var orientation = 1
    private(set) var frameCount = 0
    private(set) var isMultiImage = false
    private(set) var url: URL?
    private var maxDimension = 0

    func open(_ url: URL) -> NSImage? {
        self.url = url
        webp = nil
        if url.pathExtension.lowercased() == "webp", let frames = WebPFrames(url: url) {
            webp = frames
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
            orientation = (properties(at: 0)[kCGImagePropertyOrientation] as? Int) ?? 1
            frameCount = frames.count
            isMultiImage = frames.count > 1
            return frame(at: 0)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            self.source = nil
            frameCount = 0
            return nil
        }
        self.source = source
        let type = CGImageSourceGetType(source).map { $0 as String }
        let animated = type == UTType.gif.identifier || type == "org.webmproject.webp"
        isMultiImage = CGImageSourceGetCount(source) > 1
        frameCount = animated ? CGImageSourceGetCount(source) : 1
        maxDimension = max(width, height)
        return frame(at: 0)
    }

    func frame(at index: Int) -> NSImage? {
        cgFrame(at: index).map(ImageEdits.nsImage)
    }

    func cgFrame(at index: Int) -> CGImage? {
        if let webp { return webp.frame(at: index, orientation: orientation) }
        guard let source, index >= 0, index < frameCount else { return nil }
        if let image = printColorFrame(source, at: index) { return image }
        // ImageIO applies EXIF orientation while decoding at full resolution.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    // The thumbnail decoder converts CMYK and Lab images to sRGB, which a save would make
    // permanent. Decode those directly and apply the EXIF rotation separately.
    private func printColorFrame(_ source: CGImageSource, at index: Int) -> CGImage? {
        let properties = properties(at: index)
        guard let model = properties[kCGImagePropertyColorModel] as? String,
              model == kCGImagePropertyColorModelCMYK as String || model == kCGImagePropertyColorModelLab as String else { return nil }
        guard let image = CGImageSourceCreateImageAtIndex(source, index,
                                                          [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? Int) ?? 1
        switch orientation {
        case 2: return ImageEdits.flipped(image, horizontally: true)
        case 4: return ImageEdits.flipped(image, horizontally: false)
        case 5, 7:
            guard let flipped = ImageEdits.flipped(image, horizontally: true) else { return nil }
            return ImageEdits.render(flipped, edits: [orientation == 5 ? .counterclockwise : .clockwise])
        case 3: return ImageEdits.render(image, edits: [.clockwise, .clockwise])
        case 6: return ImageEdits.render(image, edits: [.clockwise])
        case 8: return ImageEdits.render(image, edits: [.counterclockwise])
        default: return image
        }
    }

    func properties(at index: Int) -> [CFString: Any] {
        guard let source else { return [:] }
        return CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
    }

    var loopCount: Int? {
        if let webp { return webp.count > 1 ? webp.loops : nil }
        guard let source, let props = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] else { return nil }
        let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        return (gif?[kCGImagePropertyGIFLoopCount] as? Int) ?? (webp?[kCGImagePropertyWebPLoopCount] as? Int)
    }

    func duration(at index: Int) -> TimeInterval {
        if let webp { return webp.duration(at: index) }
        guard let source,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return 0.1 }
        let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let webp = properties[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
            ?? (webp?[kCGImagePropertyWebPUnclampedDelayTime] as? Double)
            ?? (webp?[kCGImagePropertyWebPDelayTime] as? Double) ?? 0.1
        return delay > 0 ? delay : 0.1
    }
}
