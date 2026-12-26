import AppKit
import CoreGraphics

// Draw the app icon at each macOS icon size from the same vector artwork.
func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func gradient(_ context: CGContext, colors: [CGColor], from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func artwork(_ context: CGContext) {
    let tile = CGRect(x: 64, y: 64, width: 896, height: 896)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: color(0x10243D, alpha: 0.30))
    context.addPath(rounded(tile, 200))
    context.setFillColor(color(0x174D91))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(rounded(tile, 200))
    context.clip()
    gradient(context, colors: [color(0x48B9D0), color(0x2368AE), color(0x17396E)],
             from: CGPoint(x: 150, y: 940), to: CGPoint(x: 850, y: 70))
    context.restoreGState()
    context.addPath(rounded(tile.insetBy(dx: 2, dy: 2), 198))
    context.setStrokeColor(color(0xFFFFFF, alpha: 0.28))
    context.setLineWidth(3)
    context.strokePath()

    let frame = CGRect(x: 203, y: 225, width: 618, height: 574)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 25, color: color(0x10274A, alpha: 0.48))
    context.addPath(rounded(frame, 65))
    context.setFillColor(color(0xEAF5FB))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(rounded(frame, 65))
    context.clip()
    gradient(context, colors: [color(0xFFFFFF), color(0xC4DDEB)],
             from: CGPoint(x: 250, y: 800), to: CGPoint(x: 750, y: 225))
    context.restoreGState()

    let photo = CGRect(x: 239, y: 283, width: 546, height: 480)
    context.saveGState()
    context.addPath(rounded(photo, 36))
    context.clip()
    gradient(context, colors: [color(0x377AB8), color(0x88DDE1), color(0xD5F0DA)],
             from: CGPoint(x: 280, y: 780), to: CGPoint(x: 520, y: 290))
    context.setFillColor(color(0xFFE6A0))
    context.fillEllipse(in: CGRect(x: 626, y: 602, width: 105, height: 105))

    func mountain(_ points: [CGPoint], _ top: CGColor, _ bottom: CGColor) {
        context.saveGState()
        context.beginPath()
        context.move(to: points[0])
        for point in points.dropFirst() { context.addLine(to: point) }
        context.closePath()
        context.clip()
        gradient(context, colors: [top, bottom], from: CGPoint(x: 450, y: 610), to: CGPoint(x: 450, y: 270))
        context.restoreGState()
    }
    mountain([CGPoint(x: 215, y: 280), CGPoint(x: 215, y: 401), CGPoint(x: 422, y: 634),
              CGPoint(x: 555, y: 470), CGPoint(x: 633, y: 549), CGPoint(x: 806, y: 390),
              CGPoint(x: 806, y: 280)], color(0x2C7893), color(0x245C78))
    mountain([CGPoint(x: 215, y: 280), CGPoint(x: 215, y: 335), CGPoint(x: 369, y: 455),
              CGPoint(x: 492, y: 367), CGPoint(x: 664, y: 481), CGPoint(x: 806, y: 374),
              CGPoint(x: 806, y: 280)], color(0x1D646D), color(0x164957))
    context.restoreGState()
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        artwork(context)
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        let png = bitmap.representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        try png.write(to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
