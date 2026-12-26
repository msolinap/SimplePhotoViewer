import AppKit
import ImageIO
import UniformTypeIdentifiers

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }

let context = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
let image = context.makeImage()!
for (type, ext) in [(UTType.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff"), (.gif, "gif")] {
    let url = directory.appendingPathComponent("sample.\(ext)")
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
        fatalError("Cannot create \(ext) fixture")
    }
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination))
    let loader = ImageLoader()
    let decoded = loader.open(url)
    precondition(decoded?.size == NSSize(width: 64, height: 32), "Failed to decode \(ext)")
    precondition(loader.frameCount == 1)
}
print("Image decoding tests passed")

let animatedURL = directory.appendingPathComponent("animation.gif")
let destination = CGImageDestinationCreateWithURL(animatedURL as CFURL, UTType.gif.identifier as CFString, 2, nil)!
CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 3]] as CFDictionary)
for delay in [0.12, 0.24] {
    CGImageDestinationAddImage(destination, image, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
    ] as CFDictionary)
}
precondition(CGImageDestinationFinalize(destination))
let animated = ImageLoader()
precondition(animated.open(animatedURL) != nil && animated.frameCount == 2)
let editedURL = directory.appendingPathComponent("edited.gif")
let operations: [ImageEdit] = [.crop(CGRect(x: 4, y: 2, width: 20, height: 10)), .clockwise]
try ImageExporter.write(loader: animated, edits: operations, to: editedURL)
let result = ImageLoader()
let first = result.open(editedURL)
precondition(first?.size == NSSize(width: 10, height: 20))
precondition(result.frameCount == 2 && result.loopCount == 3)
precondition(abs(result.duration(at: 0) - 0.12) < 0.02)
precondition(abs(result.duration(at: 1) - 0.24) < 0.02)
do {
    try ImageExporter.write(loader: animated, edits: operations, to: directory.appendingPathComponent("flattened.png"))
    fatalError("Animated export to PNG should be rejected")
} catch ImageExportError.unsupported { }
print("Animated crop, rotation and export tests passed")

let webpURL = directory.appendingPathComponent("edited.webp")
try ImageExporter.write(loader: animated, edits: operations, to: webpURL)
let webp = ImageLoader()
precondition(webp.open(webpURL)?.size == NSSize(width: 10, height: 20))
precondition(webp.frameCount == 2 && webp.loopCount == 3)
precondition(abs(webp.duration(at: 0) - 0.12) < 0.002)
precondition(abs(webp.duration(at: 1) - 0.24) < 0.002)
let webpCopy = directory.appendingPathComponent("copy.webp")
try ImageExporter.write(loader: webp, edits: [.counterclockwise], to: webpCopy)
let reopened = ImageLoader()
precondition(reopened.open(webpCopy)?.size == NSSize(width: 20, height: 10))
precondition(reopened.frameCount == 2 && reopened.loopCount == 3)
let still = ImageLoader()
precondition(still.open(directory.appendingPathComponent("sample.png")) != nil)
let stillWebP = directory.appendingPathComponent("still.webp")
try ImageExporter.write(loader: still, edits: [.clockwise], to: stillWebP)
let stillResult = ImageLoader()
precondition(stillResult.open(stillWebP)?.size == NSSize(width: 32, height: 64))
print("WebP still and animation round-trip tests passed")

func rgb(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
    let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
    var bytes = [UInt8](repeating: 0, count: 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    return Array(bytes.prefix(3))
}
let pixels: [UInt8] = [
    255, 0, 0, 255, 0, 255, 0, 255,
    0, 0, 255, 255, 255, 255, 0, 255,
    255, 0, 255, 255, 0, 255, 255, 255
]
let provider = CGDataProvider(data: Data(pixels) as CFData)!
let pattern = CGImage(width: 2, height: 3, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
let rotated = ImageEdits.render(pattern, edits: [.clockwise])!
precondition(rgb(rotated, x: 0, y: 0) == [255, 0, 255])
precondition(rgb(rotated, x: 2, y: 0) == [255, 0, 0])
let cropped = ImageEdits.render(rotated, edits: [.crop(CGRect(x: 1, y: 0, width: 2, height: 1))])!
precondition(rgb(cropped, x: 1, y: 0) == [255, 0, 0])
let patternPNG = directory.appendingPathComponent("pattern.png")
let patternDestination = CGImageDestinationCreateWithURL(patternPNG as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(patternDestination, pattern, nil)
precondition(CGImageDestinationFinalize(patternDestination))
let patternLoader = ImageLoader()
precondition(patternLoader.open(patternPNG) != nil)
let patternWebP = directory.appendingPathComponent("pattern.webp")
try ImageExporter.write(loader: patternLoader, edits: [], to: patternWebP)
let patternResult = ImageLoader()
precondition(patternResult.open(patternWebP) != nil)
let decodedPattern = patternResult.cgFrame(at: 0)!
for y in 0..<3 {
    for x in 0..<2 {
        precondition(rgb(decodedPattern, x: x, y: y) == rgb(pattern, x: x, y: y))
    }
}
print("Pixel rotation and crop coordinate tests passed")

func jpegData(quality: Double) -> Data {
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
    return data as Data
}
for quality in [0.35, 0.65, 0.85, 0.95, 1.0] {
    let input = jpegData(quality: quality)
    let url = directory.appendingPathComponent("quality-\(quality).jpg")
    try input.write(to: url)
    let estimated = JPEGQuality.estimate(for: url)
    precondition(JPEGQuality.signature(input) == JPEGQuality.signature(jpegData(quality: estimated)),
                 "Failed to match JPEG tables at \(quality), estimated \(estimated)")
    let loader = ImageLoader()
    precondition(loader.open(url) != nil)
    let output = directory.appendingPathComponent("matched-\(quality).jpg")
    try ImageExporter.write(loader: loader, edits: [.clockwise], to: output)
    let outputSignature = JPEGQuality.signature(try Data(contentsOf: output))
    precondition(outputSignature == JPEGQuality.signature(input), "Export quality mismatch at \(quality)")
}
precondition(JPEGQuality.signature(Data([0xff, 0xd8, 0xff])) == nil)
precondition(JPEGQuality.estimate(for: nil) == 0.9)
print("Automatic JPEG quality matching tests passed")

func depthAndProfile(_ url: URL) -> (Int?, String?) {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
    return (properties[kCGImagePropertyDepth] as? Int, properties[kCGImagePropertyProfileName] as? String)
}
func rotatedCopyKeepsFormat(_ name: String, space: CGColorSpace, bits: Int, info: UInt32, color: CGColor, type: UTType, ext: String) throws {
    let context = CGContext(data: nil, width: 8, height: 4, bitsPerComponent: bits, bytesPerRow: 0, space: space, bitmapInfo: info)!
    context.setFillColor(color)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 4))
    let input = directory.appendingPathComponent("\(name).\(ext)")
    let destination = CGImageDestinationCreateWithURL(input as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    let loader = ImageLoader()
    precondition(loader.open(input) != nil)
    let output = directory.appendingPathComponent("\(name)-rotated.\(ext)")
    try ImageExporter.write(loader: loader, edits: [.clockwise], to: output)
    precondition(depthAndProfile(input) == depthAndProfile(output),
                 "\(name) changed from \(depthAndProfile(input)) to \(depthAndProfile(output))")
    let rotated = ImageLoader()
    precondition(rotated.open(output)?.size == NSSize(width: 4, height: 8))
    // Four turns must return exactly the original pixels.
    let original = loader.cgFrame(at: 0)!
    let once = ImageEdits.render(original, edits: [.clockwise])!
    let fiveTimes = ImageEdits.render(original, edits: Array(repeating: .clockwise, count: 5))!
    precondition(once.dataProvider!.data! as Data == fiveTimes.dataProvider!.data! as Data, "\(name) pixels drifted")
}
let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
let gray = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!
let little16 = CGBitmapInfo.byteOrder16Little.rawValue
let wide = CGColor(colorSpace: p3, components: [1, 0.1, 0.05, 1])!
try rotatedCopyKeepsFormat("p3-16", space: p3, bits: 16, info: CGImageAlphaInfo.noneSkipLast.rawValue | little16, color: wide, type: .png, ext: "png")
try rotatedCopyKeepsFormat("p3-16-alpha", space: p3, bits: 16, info: CGImageAlphaInfo.premultipliedLast.rawValue | little16, color: wide.copy(alpha: 0.5)!, type: .png, ext: "png")
try rotatedCopyKeepsFormat("p3-8", space: p3, bits: 8, info: CGImageAlphaInfo.noneSkipLast.rawValue, color: wide, type: .tiff, ext: "tiff")
try rotatedCopyKeepsFormat("gray-16", space: gray, bits: 16, info: CGImageAlphaInfo.none.rawValue | little16, color: CGColor(colorSpace: gray, components: [0.3, 1])!, type: .tiff, ext: "tiff")
let cmyk = CGColorSpace(name: CGColorSpace.genericCMYK)!
try rotatedCopyKeepsFormat("cmyk", space: cmyk, bits: 8, info: CGImageAlphaInfo.none.rawValue, color: CGColor(colorSpace: cmyk, components: [0.8, 0.2, 0.1, 0.1, 1])!, type: .tiff, ext: "tiff")
let cmykContext = CGContext(data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: cmyk,
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
let orientedCMYK = directory.appendingPathComponent("cmyk-oriented.jpg")
let cmykDestination = CGImageDestinationCreateWithURL(orientedCMYK as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(cmykDestination, cmykContext.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
precondition(CGImageDestinationFinalize(cmykDestination))
let cmykLoader = ImageLoader()
precondition(cmykLoader.open(orientedCMYK)?.size == NSSize(width: 4, height: 8), "CMYK orientation was ignored")
precondition(cmykLoader.cgFrame(at: 0)?.colorSpace?.model == .cmyk)
print("Rotation depth and color profile tests passed")

for ext in ["png", "webp"] {
    let real = directory.appendingPathComponent("tagged.\(ext)")
    try ImageExporter.write(loader: still, edits: [], to: real)
    try (real as NSURL).setResourceValue(["Review"], forKey: .tagNamesKey)
    precondition(setxattr(real.path, "com.example.note", "keep", 4, 0, 0) == 0)
    precondition(chmod(real.path, 0o640) == 0)
    let link = directory.appendingPathComponent("link.\(ext)")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    for (target, edits, size) in [(real, [ImageEdit.clockwise], NSSize(width: 32, height: 64)), (link, [], NSSize(width: 64, height: 32))] {
        try ImageExporter.write(loader: still, edits: edits, to: target)
        let saved = ImageLoader()
        precondition(saved.open(real)?.size == size, "Saving did not update the file")
        let tags = try URL(fileURLWithPath: real.path).resourceValues(forKeys: [.tagNamesKey]).tagNames
        precondition(tags == ["Review"], "Finder tags were lost")
        precondition(getxattr(real.path, "com.example.note", nil, 0, 0, 0) == 4, "Extended attribute was lost")
        let mode = try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int
        precondition(mode == 0o640, "Permissions changed")
    }
    precondition((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil, "Symbolic link was replaced")
}
print("Save attribute and symbolic link tests passed")
