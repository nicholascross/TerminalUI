struct TextSurface: RetainedSurface, SelectableTextSource {
    typealias State = Void
    let content: TextContent
    var wraps = true
    private let paragraph: SurfaceTextLayout?

    init(content: TextContent) {
        self.content = content
        switch content {
        case .line: paragraph = nil
        case let .paragraph(.plain(text)): paragraph = SurfaceTextLayout(text)
        case let .paragraph(.styled(spans)): paragraph = SurfaceTextLayout(spans)
        }
    }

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

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        let width = context.width
        switch resolve(width: width, tracksSource: context.tracksTextSource, resources: context.resources) {
        case let .line(line):
            return WidgetSize(width: min(width, CellWidth.length(of: line)), height: 1)
        case let .plain(layout):
            return WidgetSize(width: wraps ? min(width, layout.width) : layout.width, height: layout.lines.count)
        case let .styled(layout, _):
            return WidgetSize(width: layout.width, height: layout.lines.count)
        }
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> TextPlacement {
        let body = resolve(width: context.size.width, tracksSource: context.tracksTextSource, resources: context.resources)
        return TextPlacement(body: body, wraps: wraps)
    }

    private func resolve(width: Int, tracksSource: Bool, resources: SurfaceResources) -> TextPlacement.Body {
        let offered = wraps ? width : nil
        if let paragraph {
            switch paragraph.wrap(width: offered, tracksSource: tracksSource, using: resources) {
            case let .plain(layout): return .plain(layout)
            case let .styled(layout):
                guard case let .paragraph(.styled(spans)) = content else { preconditionFailure("Expected a styled source") }
                return .styled(layout, spans)
            }
        }
        guard case let .line(text) = content else { preconditionFailure("Expected a line source") }
        return .line(TextContent.firstLine(of: text))
    }

    func hasSameSource(as other: any SelectableTextSource) -> Bool {
        guard let text = other as? TextSurface else { return false }
        return content.hasSameSource(as: text.content)
    }

    func text(in range: Range<Int>) -> String? { content.text(in: range) }
}

struct TextPlacement: RetainedSurfacePlacement {
    typealias Input = Void
    enum Body {
        case line(String)
        case plain(WrappedText)
        case styled(WrappedStyledText, [TextSpan])
    }

    let body: Body
    let wraps: Bool

    func draw(in drawing: inout SurfaceDrawing) {
        switch body {
        case let .line(line):
            let truncated = CellWidth.truncate(line, width: drawing.size.width)
            let offset = Alignment.offset(drawing.alignment, in: drawing.size.width - CellWidth.length(of: truncated))
            let source = drawing.tracksTextSource ? sourceMap(for: truncated, in: line) : nil
            drawing.write(truncated, row: 0, column: offset, source: source)
        case let .plain(layout):
            for row in visibleRows(layout.lines.count, drawing: drawing) {
                let line = layout.lines[row]
                let offset = drawing.alignment.map { Alignment.offset($0, in: drawing.size.width - CellWidth.length(of: line)) } ?? 0
                let source = drawing.tracksTextSource ? layout.sourceMaps?[row] : nil
                drawing.write(line, row: row, column: offset, source: source)
                if !wraps, let end = source?.sourceEnd { drawing.extendSelection(row: row, through: end) }
            }
        case let .styled(layout, spans):
            for row in visibleRows(layout.lines.count, drawing: drawing) {
                let line = layout.lines[row]
                let offset = Alignment.offset(drawing.alignment, in: drawing.size.width - line.width)
                for run in line.runs {
                    if offset + run.column >= drawing.size.width { break }
                    let span = spans[run.spanIndex]
                    let style = span.style.applying(to: drawing.resolved(span.role))
                    drawing.write(run.text, row: row, column: offset + run.column, style: style, source: run.sourceMap)
                }
                if !wraps, let end = line.runs.last?.sourceMap?.sourceEnd { drawing.extendSelection(row: row, through: end) }
            }
        }
    }

    private func visibleRows(_ count: Int, drawing: borrowing SurfaceDrawing) -> Range<Int> {
        drawing.visibleRows.clamped(to: 0 ..< count)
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
