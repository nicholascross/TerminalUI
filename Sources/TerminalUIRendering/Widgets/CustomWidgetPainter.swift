import TerminalUICore

/// Gives custom widgets a clipped surface and composites it with the inherited background.
struct CustomWidgetPainter {
    func draw(_ widget: any CustomWidget, context: ElementPaintContext, canvas: inout Canvas) {
        let width = context.contentWidth, height = context.contentHeight
        var surface = Canvas(width: width, height: height)
        surface.fill(x: 0, y: 0, width: surface.width, height: surface.height, style: context.resolved(.normal))
        widget.draw(in: &surface, context: WidgetDrawContext(size: WidgetSize(width: width, height: height),
                                                             focused: widget.id != nil && widget.id == context.focusedID,
                                                             theme: context.theme, style: context.resolved(context.element.textRole),
                                                             enabled: context.active))
        canvas.composite(surface, x: context.originX, y: context.originY, fallbackBackground: context.resolved(.normal).background)
    }
}
