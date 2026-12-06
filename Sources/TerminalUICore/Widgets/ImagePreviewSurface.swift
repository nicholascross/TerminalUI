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

package struct ImagePlacement: Equatable, Sendable {
    package let png: Data
    package let bounds: MouseRect
    let style: TextStyle
}

extension Data {
    var hasPNGSignature: Bool { starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) }
}

struct ImagePreviewSurface: RetainedSurface {
    typealias State = Void

    let png: Data
    let altText: String
    let size: WidgetSize
    let mode: ImagePreviewMode

    var measurementKey: AnyHashable? { [size.width, size.height] }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: min(size.width, context.width), height: size.height)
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
    /// A PNG preview with preferred dimensions in terminal cells.
    static func imagePreview(png: Data, altText: String, width: Int, height: Int, mode: ImagePreviewMode = .auto) -> Self {
        .surface(ImagePreviewSurface(png: png, altText: altText, size: WidgetSize(width: width, height: height), mode: mode))
    }
}
