import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#elseif os(Linux)
import CTerminalSupport
#endif

final class SampledImageCache {
    private let images = NSCache<NSData, Entry>()

    private final class Entry {
        let image: DecodedPNG?
        var samples: SampledImage?

        init(_ image: DecodedPNG?) { self.image = image }
    }

    init() {
        images.countLimit = 16
        images.totalCostLimit = 64 * 1024 * 1024
    }

    func sample(_ png: Data, geometry: ImagePreviewGeometry) -> SampledImage? {
        let key = png as NSData
        let entry = images.object(forKey: key) ?? Entry(DecodedPNG(png))
        guard let image = entry.image else {
            images.setObject(entry, forKey: key, cost: png.count)
            return nil
        }
        if let samples = entry.samples, samples.geometry == geometry { return samples }
        let samples = SampledImage(image, geometry: geometry)
        entry.samples = samples
        let sampleBytes = samples.pixels.count * MemoryLayout<SampledImage.Pixel>.stride
        images.setObject(entry, forKey: key, cost: png.count + image.pixels.count + sampleBytes)
        return samples
    }
}

struct SampledImage {
    struct Pixel {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
        let alpha: UInt8

        func over(_ background: TextStyle.Color) -> TextStyle.Color {
            if alpha == 0 { return background }
            if alpha < 255, case let .rgb(baseRed, baseGreen, baseBlue) = background {
                let remaining = UInt16(255 - alpha)
                func blend(_ image: UInt8, _ base: UInt8) -> UInt8 {
                    UInt8(clamping: UInt16(image) + (UInt16(base) * remaining + 127) / 255)
                }
                return .rgb(blend(red, baseRed), blend(green, baseGreen), blend(blue, baseBlue))
            }
            return .rgb(red, green, blue)
        }
    }

    let geometry: ImagePreviewGeometry
    var size: WidgetSize { geometry.size }
    let pixels: [Pixel]

    fileprivate init(_ image: DecodedPNG, geometry: ImagePreviewGeometry) {
        self.geometry = geometry
        let columns = geometry.size.width, rows = geometry.size.height * 2
        let originX = geometry.crop?.x ?? 0, originY = geometry.crop?.y ?? 0
        let width = geometry.crop?.width ?? image.width, height = geometry.crop?.height ?? image.height
        let sampleWidth = Double(width) / Double(columns)
        let sampleHeight = Double(height) / Double(rows)
        let sampleArea = sampleWidth * sampleHeight
        pixels = image.pixels.withUnsafeBytes { raw in
            let source = raw.bindMemory(to: UInt8.self)
            var samples: [Pixel] = []
            samples.reserveCapacity(columns * rows)
            for row in 0 ..< rows {
                let top = Double(originY) + Double(row) * sampleHeight
                let bottom = Double(originY) + Double(row + 1) * sampleHeight
                for column in 0 ..< columns {
                    let left = Double(originX) + Double(column) * sampleWidth
                    let right = Double(originX) + Double(column + 1) * sampleWidth
                    var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0
                    for y in Int(top) ..< min(originY + height, Int(bottom.rounded(.up))) {
                        let vertical = min(bottom, Double(y + 1)) - max(top, Double(y))
                        for x in Int(left) ..< min(originX + width, Int(right.rounded(.up))) {
                            let area = vertical * (min(right, Double(x + 1)) - max(left, Double(x)))
                            let offset = (y * image.width + x) * 4
                            let opacity = Double(source[offset + 3])
                            let weight = image.premultiplied ? area : area * opacity / 255
                            red += Double(source[offset]) * weight
                            green += Double(source[offset + 1]) * weight
                            blue += Double(source[offset + 2]) * weight
                            alpha += opacity * area
                        }
                    }
                    func average(_ sum: Double) -> UInt8 { UInt8(clamping: Int((sum / sampleArea).rounded())) }
                    samples.append(Pixel(red: average(red), green: average(green), blue: average(blue), alpha: average(alpha)))
                }
            }
            return samples
        }
    }
}

private struct DecodedPNG {
    let width: Int
    let height: Int
    let pixels: Data
    let premultiplied: Bool

    init?(_ png: Data) {
        guard png.hasPNGSignature else { return nil }
        #if canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              width > 0, height > 0, width <= 16_777_216 / height,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        var pixels = Data(count: width * height * 4)
        let didDecode = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDecode else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
        premultiplied = true
        #elseif os(Linux)
        var width: UInt32 = 0, height: UInt32 = 0
        guard let decoded = png.withUnsafeBytes({ tui_decode_png($0.baseAddress, $0.count, &width, &height) }) else { return nil }
        self.width = Int(width)
        self.height = Int(height)
        pixels = Data(bytesNoCopy: decoded, count: Int(width) * Int(height) * 4, deallocator: .free)
        premultiplied = false
        #else
        return nil
        #endif
    }
}
