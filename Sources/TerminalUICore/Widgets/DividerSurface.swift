struct DividerSurface: ElementSurface, ResolvedSurface {
    var measurementKey: AnyHashable? { 0 }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        WidgetSize(width: 1, height: 1)
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface { self }

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        canvas.drawHorizontalStroke(context.theme.borders.horizontal,
                                    columns: context.originX ..< (context.originX + context.contentWidth),
                                    row: context.originY, style: context.resolved(.border))
    }
}
