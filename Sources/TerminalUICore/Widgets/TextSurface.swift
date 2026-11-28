struct TextSurface: ElementSurface, SelectableTextSource {
    let content: TextContent
    var wraps = true

    private struct Measurement: Hashable {
        let content: TextContent
        let wraps: Bool

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.wraps == rhs.wraps && lhs.content.hasSameLayout(as: rhs.content)
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(wraps)
        }
    }

    var measurementKey: AnyHashable? { Measurement(content: content, wraps: wraps) }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        let width = context.width
        switch resolve(width: width, tracksSource: context.tracksTextSource, cache: context.resources.textLayouts, memo: &memo) {
        case let .line(line):
            return WidgetSize(width: min(width, CellWidth.length(of: line)), height: 1)
        case let .plain(layout):
            return WidgetSize(width: wraps ? min(width, layout.width) : layout.width, height: layout.lines.count)
        case let .styled(layout, _):
            return WidgetSize(width: layout.width, height: layout.lines.count)
        }
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        let body = resolve(width: context.size.width, tracksSource: context.tracksTextSource, cache: context.resources.textLayouts, memo: &memo)
        return TextPlacement(body: body, wraps: wraps)
    }

    private func resolve(width: Int, tracksSource: Bool, cache: TextLayoutCache, memo: inout SurfaceLayoutMemo) -> TextPlacement.Body {
        let offered = wraps ? width : nil
        switch content {
        case let .line(text):
            return .line(TextContent.firstLine(of: text))
        case let .paragraph(.plain(text)):
            let entry = cache.entry(text, width: offered, tracksSource: tracksSource, reusing: memo.value as? TextLayoutCache.Entry)
            memo.value = entry
            guard case let .plain(layout) = entry.layout else { preconditionFailure("Expected plain text layout") }
            return .plain(layout)
        case let .paragraph(.styled(spans)):
            let entry = cache.entry(spans, width: offered, tracksSource: tracksSource, reusing: memo.value as? TextLayoutCache.Entry)
            memo.value = entry
            guard case let .styled(layout) = entry.layout else { preconditionFailure("Expected styled text layout") }
            return .styled(layout, spans)
        }
    }

    func hasSameSource(as other: any SelectableTextSource) -> Bool {
        guard let text = other as? TextSurface else { return false }
        return content.hasSameSource(as: text.content)
    }

    func text(in range: Range<Int>) -> String? { content.text(in: range) }
}

private struct TextPlacement: ResolvedSurface {
    enum Body {
        case line(String)
        case plain(WrappedText)
        case styled(WrappedStyledText, [TextSpan])
    }

    let body: Body
    let wraps: Bool

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        switch body {
        case let .line(line): drawLine(line, context: context, canvas: &canvas)
        case let .plain(layout): drawParagraph(layout, context: context, canvas: &canvas)
        case let .styled(layout, spans): drawParagraph(layout, spans: spans, context: context, canvas: &canvas)
        }
    }

    private func drawLine(_ line: String, context: ElementPaintContext, canvas: inout Canvas) {
        let truncated = CellWidth.truncate(line, width: context.contentWidth)
        let offset = Alignment.offset(context.element.alignment, in: context.contentWidth - CellWidth.length(of: truncated))
        let owner = context.selectionOwner
        let selection = owner.map { Canvas.SelectionSource(owner: $0, map: sourceMap(for: truncated, in: line)) }
        context.write(truncated, row: 0, column: offset, canvas: &canvas, selection: selection)
    }

    private func drawParagraph(_ layout: WrappedText, context: ElementPaintContext, canvas: inout Canvas) {
        let owner = context.selectionOwner
        let alignment = context.element.alignment
        for row in visibleRows(layout.lines.count, context: context, canvas: canvas) {
            let line = layout.lines[row]
            let offset = alignment == nil ? 0 : Alignment.offset(alignment, in: context.contentWidth - CellWidth.length(of: line))
            let sourceMap = owner == nil ? nil : layout.sourceMaps?[row]
            let selection = source(owner: owner, map: sourceMap)
            context.write(line, row: row, column: offset, canvas: &canvas, selection: selection)
            extendClippedLineSelection(row, owner: owner, map: sourceMap, context: context, canvas: &canvas)
        }
    }

    private func drawParagraph(_ layout: WrappedStyledText, spans: [TextSpan], context: ElementPaintContext, canvas: inout Canvas) {
        let lines = layout.lines
        let owner = context.selectionOwner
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

    private func source(owner: ObjectIdentifier?, map: TextSourceMap?) -> Canvas.SelectionSource? {
        guard let owner, let map else { return nil }
        return Canvas.SelectionSource(owner: owner, map: map)
    }

    private func extendClippedLineSelection(
        _ row: Int, owner: ObjectIdentifier?, map: TextSourceMap?, context: ElementPaintContext, canvas: inout Canvas,
    ) {
        guard !wraps, let owner, let end = map?.sourceEnd else { return }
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
