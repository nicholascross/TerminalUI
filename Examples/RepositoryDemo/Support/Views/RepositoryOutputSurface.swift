import Foundation
import TerminalUIEngine

/// Gives each source line one viewport row, with layout independent of the output's length.
struct RepositoryOutputSurface: RetainedSurface {
    private let lines: [String]

    init(_ output: String) {
        lines = output.components(separatedBy: "\n")
    }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: context.width, height: 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Placement {
        let viewport = ResolvedViewport(
            offset: context.viewportOffset, limit: lines.count - context.size.height, pageSize: context.size.height
        )
        return Placement(lines: lines, scroll: viewport)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<Void>, state: inout Void) -> UIEventResult? {
        guard case let .key(key) = event, let viewport = context.viewport,
              let offset = key.navigationIndex(from: viewport.offset, count: viewport.limit + 1, pageSize: viewport.pageSize)
        else { return nil }
        if offset != viewport.offset { context.scroll(to: offset) }
        return .repaint
    }

    struct Placement: RetainedSurfacePlacement {
        let lines: [String]
        let scroll: ResolvedViewport

        var viewport: ResolvedViewport? { scroll }

        func draw(in drawing: inout SurfaceDrawing) {
            let hasGutter = drawing.size.width > 1
            let textWidth = drawing.size.width - (hasGutter ? 1 : 0)
            for row in drawing.visibleRows where scroll.offset + row < lines.count {
                let line = lines[scroll.offset + row]
                let text = String(line.prefix(100_000).prefix { $0 != "\r" && $0 != "\r\n" })
                drawing.write(CellWidth.truncate(text, width: textWidth), row: row, style: drawing.resolved(role(for: line)))
            }
            if hasGutter, scroll.limit > 0 { drawScrollbar(in: &drawing, column: textWidth) }
        }

        private func drawScrollbar(in drawing: inout SurfaceDrawing, column: Int) {
            let height = scroll.pageSize
            let thumbHeight = max(1, height * height / lines.count)
            let thumbStart = (scroll.offset * (height - thumbHeight) + scroll.limit / 2) / scroll.limit
            let thumb = thumbStart ..< thumbStart + thumbHeight
            let borders = drawing.theme.borders
            let trackStyle = drawing.resolved(.muted)
            let thumbStyle = drawing.resolved(.accent)
            for row in drawing.visibleRows {
                let isThumb = thumb.contains(row)
                drawing.write(isThumb ? borders.scrollbarThumb : borders.vertical, row: row, column: column,
                              style: isThumb ? thumbStyle : trackStyle)
            }
        }

        private func role(for line: String) -> TextRole {
            if line.hasPrefix("+") { return .success }
            if line.hasPrefix("-") { return .error }
            if line.hasPrefix("@@") { return .info }
            return .normal
        }
    }
}
