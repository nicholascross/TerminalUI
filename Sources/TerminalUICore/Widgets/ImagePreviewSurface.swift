import Foundation

/// Controls how a PNG preview is rendered.
public enum ImagePreviewMode: String, Sendable {
    /// Uses native graphics when available and sampled cells otherwise.
    case auto
    /// Uses native graphics when available and alt text otherwise.
    case native
    /// Draws the image as colored terminal cells.
    case sampled
}

/// Controls how a preview preserves the image’s aspect ratio inside its allocation.
public enum ImagePreviewAspectRatio: Sendable {
    /// Shows the entire image from the top leading corner.
    case fit
    /// Fills the allocation by cropping around the centre of the image.
    case fill
}

package struct ImageCrop: Equatable, Sendable {
    package let x: Int
    package let y: Int
    package let width: Int
    package let height: Int
}

struct ImagePreviewGeometry: Equatable, Sendable {
    let size: WidgetSize
    let crop: ImageCrop?

    static let defaultCellAspect = 0.5

    static func fit(width: Int, height: Int, within bounds: WidgetSize, cellAspect: Double) -> WidgetSize {
        guard bounds.width > 0, bounds.height > 0 else { return WidgetSize(width: 0, height: 0) }
        let aspect = Double(width) / Double(height) / cellAspect
        if aspect >= Double(bounds.width) / Double(bounds.height) {
            return WidgetSize(width: bounds.width, height: max(1, Int((Double(bounds.width) / aspect).rounded())))
        }
        return WidgetSize(width: max(1, Int((Double(bounds.height) * aspect).rounded())), height: bounds.height)
    }

    static func fill(width: Int, height: Int, within bounds: WidgetSize, cellAspect: Double) -> Self {
        let aspect = Double(bounds.width) / Double(bounds.height) * cellAspect
        let cropWidth = max(1, Int(min(Double(width), Double(height) * aspect).rounded()))
        let cropHeight = max(1, Int(min(Double(height), Double(width) / aspect).rounded()))
        let crop = cropWidth == width && cropHeight == height ? nil : ImageCrop(
            x: (width - cropWidth) / 2, y: (height - cropHeight) / 2, width: cropWidth, height: cropHeight,
        )
        return Self(size: bounds, crop: crop)
    }
}

package struct ImagePlacement: Equatable, Sendable {
    package let png: Data
    package let bounds: MouseRect
    let geometry: ImagePreviewGeometry
    let style: TextStyle

    package var imageSize: WidgetSize { geometry.size }
    package var crop: ImageCrop? { geometry.crop }
}

extension Data {
    var hasPNGSignature: Bool { starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) }
}

struct ImagePreviewSurface: RetainedSurface {
    typealias State = Void

    let png: Data
    let altText: String
    let mode: ImagePreviewMode
    let aspectRatio: ImagePreviewAspectRatio
    private let measurement: Measurement

    private enum Measurement: Hashable {
        case image(width: Int, height: Int)
        case fallback(width: Int)

        init(png: Data, altText: String) {
            // The PNG header supplies the intrinsic size without decoding pixels during layout.
            let header = png.dropFirst(8).prefix(16)
            if header.count == 16, png.hasPNGSignature,
               header.prefix(4).elementsEqual([0, 0, 0, 13]),
               header.dropFirst(4).prefix(4).elementsEqual("IHDR".utf8) {
                let width = header.dropFirst(8).prefix(4).reduce(0) { ($0 << 8) | Int($1) }
                let height = header.suffix(4).reduce(0) { ($0 << 8) | Int($1) }
                if (1 ... Int(Int32.max)).contains(width), (1 ... Int(Int32.max)).contains(height) {
                    self = .image(width: width, height: height)
                    return
                }
            }
            self = .fallback(width: max(1, CellWidth.length(of: altText)))
        }
    }

    init(png: Data, altText: String, mode: ImagePreviewMode, aspectRatio: ImagePreviewAspectRatio) {
        self.png = png
        self.altText = altText
        self.mode = mode
        self.aspectRatio = aspectRatio
        measurement = Measurement(png: png, altText: altText)
    }

    var measurementKey: AnyHashable? { measurement }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        switch measurement {
        case let .image(width, height):
            let bounds = WidgetSize(width: min(width, context.width), height: (height + 1) / 2)
            return ImagePreviewGeometry.fit(width: width, height: height, within: bounds, cellAspect: ImagePreviewGeometry.defaultCellAspect)
        case let .fallback(width):
            return WidgetSize(width: min(width, context.width), height: 1)
        }
    }

    func geometry(within bounds: WidgetSize, cellAspect: Double?) -> ImagePreviewGeometry? {
        guard case let .image(width, height) = measurement else { return nil }
        let cellAspect = cellAspect ?? ImagePreviewGeometry.defaultCellAspect
        switch aspectRatio {
        case .fit:
            let size = ImagePreviewGeometry.fit(width: width, height: height, within: bounds, cellAspect: cellAspect)
            return ImagePreviewGeometry(size: size, crop: nil)
        case .fill:
            return ImagePreviewGeometry.fill(width: width, height: height, within: bounds, cellAspect: cellAspect)
        }
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Placement {
        Placement(preview: self, resources: context.resources)
    }

    struct Placement: RetainedSurfacePlacement {
        typealias Input = Void

        let preview: ImagePreviewSurface
        let resources: SurfaceResources

        func draw(in drawing: inout SurfaceDrawing) {
            drawing.imagePreview(preview, resources: resources)
        }
    }
}

public extension Element {
    /// A PNG preview with flexible width and height.
    static func imagePreview(
        png: Data, altText: String, mode: ImagePreviewMode = .auto, aspectRatio: ImagePreviewAspectRatio = .fit,
    ) -> Self {
        .surface(ImagePreviewSurface(png: png, altText: altText, mode: mode, aspectRatio: aspectRatio))
            .width(.fill()).height(.fill())
    }
}
