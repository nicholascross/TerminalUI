import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

struct TablePainter {
    struct Content {
        let id: String
        let columns: [TableColumn]
        let rows: [TableRow]
        let selection: String?
        let bordered: Bool

        var stateKey: WidgetStateKey { WidgetStateKey(.table, id) }
    }

    let metrics: TextMetrics

    func draw(
        _ content: Content, node: LayoutNode, context: ElementPaintContext, state: inout WidgetState, canvas: inout Canvas,
    ) {
        let columns = content.columns, rows = content.rows, selected = content.selection, bordered = content.bordered
        let element = context.element
        let focusedID = context.focusedID
        let originX = context.originX
        let originY = context.originY
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        let bounds = context.bounds
        let manuallyScrolled = context.manuallyScrolled
        func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
            context.resolved(role, state: state)
        }
        let rowHeight = max(0, contentHeight - (bordered ? 4 : 1))
        state.viewport.height = rowHeight
        state.viewport.limit = rowHeight > 0 ? max(0, rows.count - rowHeight) : 0
        var offset = min(max(0, state.viewport.offset ?? 0), state.viewport.limit ?? 0)
        if !manuallyScrolled.contains(content.stateKey), rowHeight > 0, let index = rows.firstIndex(where: { $0.id == selected }) {
            if index < offset { offset = index }
            if index >= offset + rowHeight { offset = index - rowHeight + 1 }
        }
        state.viewport.offset = offset
        let widths = columnWidths(columns, available: max(0, contentWidth - (bordered ? 4 : 2)))
        let left = bordered ? 1 : 0
        let headerRow = bordered ? 1 : 0
        let firstRow = bordered ? 3 : 1
        if bordered { drawBorder(widths: widths, context: context, canvas: &canvas) }
        func drawCells(_ cells: [String], row: Int, style: TextStyle) {
            var position = left + 2
            for (index, width) in widths.enumerated() {
                guard row < contentHeight, position < contentWidth - left else { break }
                if width > 0, index < cells.count {
                    canvas.write(metrics.truncate(String(cells[index].prefix(100000).prefix { !$0.isNewline }), width: width),
                                 x: originX + position, y: originY + row, style: style, clipWidth: width)
                }
                position += width + 1
            }
        }
        if !bordered || contentHeight > 2 {
            drawCells(columns.map(\.title), row: headerRow, style: resolved(.heading))
        }
        let focused = focusedID == content.id
        let hasSelection = rows.contains { $0.id == selected }
        if rows.isEmpty, focused, rowHeight > 0 {
            canvas.write("> (empty)", x: originX + left, y: originY + firstRow,
                         style: resolved(.focused), clipWidth: max(0, contentWidth - 2 * left))
        }
        for (index, row) in rows.dropFirst(offset).prefix(rowHeight).enumerated() {
            node.mouse?.rows.append((row.id, MouseRect(column: bounds.column + left, row: bounds.row + index + firstRow,
                                                       width: max(0, contentWidth - 2 * left), height: 1)))
            let chosen = row.id == selected
            let focusRow = focused && (chosen || (!hasSelection && index == 0))
            let style = resolved(element.textRole, state: chosen || focusRow ? .selection : nil)
            canvas.write(focusRow ? ">" : (chosen ? "•" : " "), x: originX + left,
                         y: originY + index + firstRow, style: style, clipWidth: max(0, contentWidth - 2 * left))
            drawCells(row.cells, row: index + firstRow, style: style)
        }
    }

    private func drawBorder(widths: [Int], context: ElementPaintContext, canvas: inout Canvas) {
        let theme = context.theme
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
            context.resolved(role, state: state)
        }
        func write(_ text: String, _ row: Int, _ col: Int = 0, style: TextStyle? = nil) {
            context.write(text, row: row, column: col, style: style, canvas: &canvas)
        }
        let borderStyle = resolved(.border, state: context.focusedID == context.element.controlID ? .activeBorder : nil)
        if contentHeight > 1 {
            for row in 1 ..< contentHeight - 1 {
                write(theme.borders.vertical, row, style: borderStyle)
                if contentWidth > 1 { write(theme.borders.vertical, row, contentWidth - 1, style: borderStyle) }
            }
        }
        func horizontal(_ row: Int, _ left: String, _ right: String, _ junction: String) {
            guard row < contentHeight else { return }
            write(left, row, style: borderStyle)
            if contentWidth > 2 {
                let columns = (context.originX + 1) ..< (context.originX + contentWidth - 1)
                canvas.drawHorizontalStroke(theme.borders.horizontal, columns: columns, row: context.originY + row, style: borderStyle)
            }
            if contentWidth > 1 { write(right, row, contentWidth - 1, style: borderStyle) }
            var position = 3
            for width in widths.dropLast() {
                position += width
                if position < contentWidth - 1 { write(junction, row, position, style: borderStyle) }
                position += 1
            }
        }
        horizontal(0, theme.borders.topLeft, theme.borders.topRight, theme.borders.topJoin)
        if contentHeight > 2 { horizontal(2, theme.borders.leftJoin, theme.borders.rightJoin, theme.borders.cross) }
        if contentHeight > 1 { horizontal(contentHeight - 1, theme.borders.bottomLeft, theme.borders.bottomRight, theme.borders.bottomJoin) }
        var position = 3
        for width in widths.dropLast() {
            position += width
            if position < contentWidth - 1, contentHeight > 2 {
                for row in 1 ..< contentHeight - 1 where row != 2 {
                    write(theme.borders.vertical, row, position, style: borderStyle)
                }
            }
            position += 1
        }
    }

    private func columnWidths(_ columns: [TableColumn], available: Int) -> [Int] {
        var remaining = max(0, available - min(available, max(0, columns.count - 1)))
        var widths = Array(repeating: 0, count: columns.count)
        var flexible: [(Int, Int)] = []
        for (index, column) in columns.enumerated() {
            switch column.width {
            case let .fixed(value):
                widths[index] = min(remaining, max(0, value)); remaining -= widths[index]
            case .content:
                widths[index] = min(remaining, metrics.cellLength(column.title)); remaining -= widths[index]
            case let .fit(maximum):
                widths[index] = min(remaining, max(0, min(maximum, metrics.cellLength(column.title)))); remaining -= widths[index]
            case let .fill(weight): flexible.append((index, max(1, min(4096, weight))))
            }
        }
        var total = flexible.reduce(0) { $0 + $1.1 }
        for (index, weight) in flexible {
            let width = remaining * weight / total
            widths[index] = width; remaining -= width; total -= weight
        }
        return widths
    }
}
