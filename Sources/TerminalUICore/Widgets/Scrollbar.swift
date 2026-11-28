enum Scrollbar {
    static var decoration: ElementContainer.ViewportDecoration {
        .init(width: 1, draw: draw)
    }

    private static func draw(_ viewport: ResolvedViewport, context: ElementPaintContext, canvas: inout Canvas) {
        let offset = viewport.offset, limit = viewport.limit
        let column = context.originX
        let height = context.contentHeight
        guard limit > 0 else {
            canvas.fill(x: column, y: context.originY, width: 1, height: height, style: context.resolved(.normal))
            return
        }
        let thumbHeight = max(1, height * height / (height + limit))
        let thumbStart = context.originY + (offset * (height - thumbHeight) + limit / 2) / limit
        let thumb = thumbStart ..< thumbStart + thumbHeight
        let rows = (context.originY ..< context.originY + height).clamped(to: canvas.visibleRows)
        let trackStyle = context.resolved(.muted), thumbStyle = context.resolved(.accent)
        let borders = context.theme.borders
        for row in rows {
            let onThumb = thumb.contains(row)
            canvas.write(onThumb ? borders.scrollbarThumb : borders.vertical, x: column, y: row,
                         style: onThumb ? thumbStyle : trackStyle, clipWidth: 1)
        }
    }
}
