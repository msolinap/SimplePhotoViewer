import Foundation
import ImageIO
import UniformTypeIdentifiers

enum JPEGQuality {
    struct Signature: Equatable {
        var tables: [Int: [Int]] = [:]
        var sampling: [Int] = []
    }

    // ImageIO's quality scale is encoder-specific. Measure its quantization tables
    // on this system instead of assuming a particular 0–100 JPEG quality scale.
    private static let reference: [(Double, Signature)] = {
        let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let image = context?.makeImage() else { return [] }
        return (0...100).compactMap { step in
            let quality = Double(step) / 100
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination), let signature = signature(data as Data) else { return nil }
            return (quality, signature)
        }
    }()

    static func estimate(for url: URL?) -> Double {
        guard let url, ["jpg", "jpeg"].contains(url.pathExtension.lowercased()),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let source = signature(data) else { return 0.9 }
        let scores = reference.map { ($0.0, distance(source, $0.1)) }
        guard let best = scores.map(\.1).min(), best.isFinite else { return 0.9 }
        // Several settings can produce identical tables. Choose the middle of
        // that range so a plateau does not bias the estimate toward either end.
        let matches = scores.filter { abs($0.1 - best) < 0.0000001 }.map(\.0)
        guard let low = matches.min(), let high = matches.max() else { return 0.9 }
        return (low + high) / 2
    }

    private static func distance(_ a: Signature, _ b: Signature) -> Double {
        var total = 0.0
        var weight = 0.0
        for (id, table) in a.tables {
            guard let other = b.tables[id], other.count == table.count else { return .infinity }
            let importance = id == 0 ? 2.0 : 1.0
            for (x, y) in zip(table, other) {
                let delta = log(Double(max(1, x)) / Double(max(1, y)))
                total += importance * delta * delta
                weight += importance
            }
        }
        guard weight > 0 else { return .infinity }
        return total / weight + (a.sampling == b.sampling ? 0 : 0.02)
    }

    // JPEG DQT values are stored in zigzag order. Comparing them in that order
    // avoids needing to reconstruct the coefficient layout.
    static func signature(_ data: Data) -> Signature? {
        data.withUnsafeBytes { raw -> Signature? in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard bytes.count >= 4, bytes[0] == 0xff, bytes[1] == 0xd8 else { return nil }
            var result = Signature()
            var offset = 2
            while offset < bytes.count {
                guard bytes[offset] == 0xff else { return nil }
                while offset < bytes.count && bytes[offset] == 0xff { offset += 1 }
                guard offset < bytes.count else { return nil }
                let marker = Int(bytes[offset])
                offset += 1
                if marker == 0xda || marker == 0xd9 { break }
                if marker == 0x01 || (0xd0...0xd7).contains(marker) { continue }
                guard offset + 2 <= bytes.count else { return nil }
                let length = Int(bytes[offset]) * 256 + Int(bytes[offset + 1])
                guard length >= 2, length <= bytes.count - offset else { return nil }
                let end = offset + length
                var cursor = offset + 2
                if marker == 0xdb {
                    while cursor < end {
                        let info = Int(bytes[cursor])
                        cursor += 1
                        let precision = info >> 4
                        guard precision <= 1, end - cursor >= 64 * (precision + 1) else { return nil }
                        var table: [Int] = []
                        for _ in 0..<64 {
                            var value = Int(bytes[cursor])
                            cursor += 1
                            if precision == 1 {
                                value = value * 256 + Int(bytes[cursor])
                                cursor += 1
                            }
                            guard value > 0 else { return nil }
                            table.append(value)
                        }
                        result.tables[info & 0x0f] = table
                    }
                } else if [0xc0, 0xc1, 0xc2, 0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf].contains(marker) {
                    guard end - cursor >= 6 else { return nil }
                    let components = Int(bytes[cursor + 5])
                    guard end - cursor >= 6 + components * 3 else { return nil }
                    result.sampling = (0..<components).map { Int(bytes[cursor + 7 + $0 * 3]) }
                }
                offset = end
            }
            return result.tables.isEmpty ? nil : result
        }
    }
}
