struct DividerSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    var measurementKey: AnyHashable? { 0 }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: 1, height: 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        drawing.horizontalStroke(drawing.theme.borders.horizontal, columns: 0 ..< drawing.size.width,
                                 row: 0, style: drawing.resolved(.border))
    }
}
