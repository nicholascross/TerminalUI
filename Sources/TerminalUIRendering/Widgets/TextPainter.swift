import TerminalUICore
import TerminalUILayoutEngine
import TerminalUIText

/// Paints single-line and paragraph text with the source ranges used by drag selection.
struct TextPainter {
    let layouts: NodeTextLayouts
    let metrics: TextMetrics

    func draw(_ text: TextContent, node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas) {
        switch text {
        case let .line(text): drawLine(text, node: node, context: context, canvas: &canvas)
        case let .paragraph(.plain(text)): drawParagraph(text, node: node, context: context, canvas: &canvas)
        case let .paragraph(.styled(spans)): drawParagraph(spans, node: node, context: context, canvas: &canvas)
        }
    }

    private func drawLine(_ text: String, node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas) {
        let line = TextContent.firstLine(of: text)
        let truncated = metrics.truncate(line, width: context.contentWidth)
        let offset = Alignment.offset(context.element.alignment, in: context.contentWidth - metrics.cellLength(truncated))
        let owner = selectionOwner(for: node, context: context)
        let selection = owner.map { Canvas.SelectionSource(owner: $0, map: sourceMap(for: truncated, in: line)) }
        context.write(truncated, row: 0, column: offset, canvas: &canvas, selection: selection)
    }

    private func drawParagraph(_ text: String, node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas) {
        let layout = layouts.layout(text, width: context.contentWidth, retaining: node)
        let owner = selectionOwner(for: node, context: context)
        let alignment = context.element.alignment
        for row in visibleRows(layout.lines.count, context: context, canvas: canvas) {
            let line = layout.lines[row]
            let offset = alignment == nil ? 0 : Alignment.offset(alignment, in: context.contentWidth - metrics.cellLength(line))
            let sourceMap = owner == nil ? nil : layout.sourceMaps?[row]
            let selection = source(owner: owner, map: sourceMap)
            context.write(line, row: row, column: offset, canvas: &canvas, selection: selection)
            extendClippedLineSelection(row, owner: owner, map: sourceMap, context: context, canvas: &canvas)
        }
    }

    private func drawParagraph(_ spans: [TextSpan], node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas) {
        let lines = layouts.layout(spans, width: context.contentWidth, retaining: node).lines
        let owner = selectionOwner(for: node, context: context)
        for row in visibleRows(lines.count, context: context, canvas: canvas) {
            let line = lines[row]
            let offset = Alignment.offset(context.element.alignment, in: context.contentWidth - line.width)
            for run in line.runs {
                if offset + run.column >= context.contentWidth { break }
                let span = spans[run.spanIndex]
                let style = span.style.applying(to: context.resolved(span.role))
                context.write(run.text, row: row, column: offset + run.column, style: style,
                              canvas: &canvas, selection: source(owner: owner, map: run.sourceMap))
            }
            extendClippedLineSelection(row, owner: owner, map: line.runs.last?.sourceMap, context: context, canvas: &canvas)
        }
    }

    private func visibleRows(_ count: Int, context: ElementPaintContext, canvas: Canvas) -> Range<Int> {
        let first = max(0, canvas.visibleRows.lowerBound - context.originY)
        let end = min(count, context.contentHeight, canvas.visibleRows.upperBound - context.originY)
        return first ..< max(first, end)
    }

    private func selectionOwner(for node: LayoutNode, context: ElementPaintContext) -> ObjectIdentifier? {
        guard layouts.tracksSource, context.active, context.element.isTextSelectable else { return nil }
        return ObjectIdentifier(node)
    }

    private func source(owner: ObjectIdentifier?, map: TextSourceMap?) -> Canvas.SelectionSource? {
        guard let owner, let map else { return nil }
        return Canvas.SelectionSource(owner: owner, map: map)
    }

    private func extendClippedLineSelection(
        _ row: Int, owner: ObjectIdentifier?, map: TextSourceMap?, context: ElementPaintContext, canvas: inout Canvas,
    ) {
        guard !context.element.wrapsParagraph, let owner, let end = map?.sourceEnd else { return }
        canvas.extendSelection(through: end, owner: owner, row: context.originY + row,
                               columns: context.originX ..< context.originX + context.contentWidth)
    }

    private func sourceMap(for drawn: String, in original: String) -> TextSourceMap {
        // The ellipsis added by truncation is decoration.
        let content = drawn == original ? drawn[...] : drawn.dropLast()
        let count = content.utf8.count
        var map = TextSourceMap()
        map.append(byteCount: count, source: 0 ..< count)
        return map
    }
}
