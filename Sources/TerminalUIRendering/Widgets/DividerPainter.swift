import TerminalUICore

struct DividerPainter {
    func draw(context: ElementPaintContext, canvas: inout Canvas) {
        canvas.drawHorizontalStroke(context.theme.borders.horizontal, columns: context.originX ..< (context.originX + context.contentWidth),
                                    row: context.originY, style: context.resolved(.border))
    }
}
