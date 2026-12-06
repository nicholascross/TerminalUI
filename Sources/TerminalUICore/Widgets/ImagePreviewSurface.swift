import Foundation

package struct ImagePlacement: Equatable, Sendable {
    package let png: Data
    package let bounds: MouseRect
    let style: TextStyle
}

struct ImagePreviewSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    let png: Data
    let altText: String
    let size: WidgetSize

    var measurementKey: AnyHashable? { [size.width, size.height] }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: min(size.width, context.width), height: size.height)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        drawing.imagePreview(png: png, altText: altText, size: size)
    }
}

public extension Element {
    /// A PNG preview with a preferred size in terminal cells and a text fallback.
    static func imagePreview(png: Data, altText: String, width: Int, height: Int) -> Self {
        .surface(ImagePreviewSurface(png: png, altText: altText, size: WidgetSize(width: width, height: height)))
    }
}
