/// The table owns column allocation, row selection and the index-based viewport.
struct TableSurface: RetainedSurface {
    typealias State = Void
    let columns: [TableColumn]
    let rows: [TableRow]
    let selection: String?
    let bordered: Bool

    private struct Measurement: Hashable {
        let rowCount: Int
        let bordered: Bool
    }

    var measurementKey: AnyHashable? { Measurement(rowCount: rows.count, bordered: bordered) }

    func layoutPreference(vertical: Bool) -> LayoutPreference { .flexible() }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: context.width, height: rows.count + TablePlacement.reservedRows(bordered: bordered))
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> TablePlacement {
        TablePlacement(self, size: context.size, offset: context.viewportOffset, revealsSelection: context.revealsContent)
    }

    func respond(
        to event: TerminalEvent, context: SurfaceInput<[TablePlacement.Item]>, state: inout Void,
    ) -> UIEventResult? {
        switch event {
        case let .mouse(mouse) where mouse.kind == .press:
            return .rebuild(action: context.hit.map { .selectionChanged(context.id, $0.id) })
        case let .key(key):
            guard !rows.isEmpty else { return nil }
            if key == .enter, let submit = context.submitAction { return .rebuild(action: submit) }
            let index = selection.flatMap { selection in rows.firstIndex { $0.id == selection } } ?? 0
            let step = max(1, context.viewport?.pageSize ?? 1)
            guard let next = key.navigationIndex(from: index, count: rows.count, pageSize: step) else { return nil }
            let offset = context.viewportOffset
            if next < offset { context.scroll(to: next) }
            if next >= offset + step { context.scroll(to: next - step + 1) }
            return .rebuild(action: .selectionChanged(context.id, rows[next].id))
        default:
            return nil
        }
    }
}

/// A table reserves its header and border before allocating visible body rows.
struct TablePlacement: RetainedSurfacePlacement {
    struct Item {
        let id: String
        let bounds: MouseRect
    }

    let table: TableSurface
    let scroll: ResolvedViewport
    let rowBounds: [Item]
    let columnWidths: [Int]
    let left: Int
    let headerRow: Int
    let firstRow: Int
    let hasSelection: Bool

    static func reservedRows(bordered: Bool) -> Int { bordered ? 4 : 1 }

    init(
        _ table: TableSurface, size: WidgetSize, offset requested: Int, revealsSelection: Bool,
    ) {
        self.table = table
        let bordered = table.bordered
        let rows = table.rows
        let capacity = max(0, size.height - Self.reservedRows(bordered: bordered))
        let limit = capacity > 0 ? max(0, rows.count - capacity) : 0
        var offset = min(max(0, requested), limit)
        let selectionIndex = rows.firstIndex { $0.id == table.selection }
        if revealsSelection, capacity > 0, let selectionIndex {
            offset = max(selectionIndex - capacity + 1, min(offset, selectionIndex))
        }
        scroll = ResolvedViewport(offset: offset, limit: limit, pageSize: capacity)
        columnWidths = Self.columnWidths(table.columns, available: max(0, size.width - (bordered ? 4 : 2)))
        let left = bordered ? 1 : 0
        let firstRow = bordered ? 3 : 1
        self.left = left
        headerRow = bordered ? 1 : 0
        self.firstRow = firstRow
        hasSelection = selectionIndex != nil
        rowBounds = rows.dropFirst(offset).prefix(capacity).enumerated().map { index, row in
            Item(id: row.id, bounds: MouseRect(column: left, row: firstRow + index,
                                                      width: max(0, size.width - 2 * left), height: 1))
        }
    }

    var viewport: ResolvedViewport? { scroll }

    var input: [Item]? { rowBounds }

    static func hit(at mouse: MouseEvent, input: [Item], context: SurfaceTargetContext) -> SurfaceHit? {
        input.first(where: { $0.bounds.contains(mouse) }).map { SurfaceHit(id: $0.id) }
    }

    private static func columnWidths(_ columns: [TableColumn], available: Int) -> [Int] {
        var remaining = max(0, available - min(available, max(0, columns.count - 1)))
        var widths = Array(repeating: 0, count: columns.count)
        var flexible: [(Int, Int)] = []
        for (index, column) in columns.enumerated() {
            switch column.width {
            case let .fixed(value):
                widths[index] = min(remaining, max(0, value))
            case .content:
                widths[index] = min(remaining, CellWidth.length(of: column.title))
            case let .fit(maximum):
                widths[index] = min(remaining, max(0, min(maximum, CellWidth.length(of: column.title))))
            case let .fill(weight): flexible.append((index, max(1, min(4096, weight))))
            }
            remaining -= widths[index]
        }
        var total = flexible.reduce(0) { $0 + $1.1 }
        for (index, weight) in flexible {
            let width = remaining * weight / total
            widths[index] = width
            remaining -= width
            total -= weight
        }
        return widths
    }
}

extension TablePlacement {
    func draw(in drawing: inout SurfaceDrawing) {
        let columns = table.columns, rows = table.rows, selected = table.selection, bordered = table.bordered
        let contentWidth = drawing.size.width
        let contentHeight = drawing.size.height
        let widths = columnWidths
        if bordered { drawBorder(widths: widths, drawing: &drawing) }
        func drawCells(_ cells: [String], row: Int, style: TextStyle) {
            var position = left + 2
            for (index, width) in widths.enumerated() {
                guard row < contentHeight, position < contentWidth - left else { break }
                if width > 0, index < cells.count {
                    drawing.write(CellWidth.truncate(String(cells[index].prefix(100000).prefix { !$0.isNewline }), width: width),
                                 row: row, column: position, style: style, width: width)
                }
                position += width + 1
            }
        }
        if !bordered || contentHeight > 2 {
            drawCells(columns.map(\.title), row: headerRow, style: drawing.resolved(.heading))
        }
        let focused = drawing.focused
        if rows.isEmpty, focused, scroll.pageSize > 0 {
            drawing.write("> (empty)", row: firstRow, column: left,
                          style: drawing.resolved(.focused), width: max(0, contentWidth - 2 * left))
        }
        for (index, placed) in rowBounds.enumerated() {
            let row = rows[scroll.offset + index]
            let chosen = row.id == selected
            let focusRow = focused && (chosen || (!hasSelection && index == 0))
            let style = drawing.resolved(drawing.role, state: chosen || focusRow ? .selection : nil)
            drawing.write(focusRow ? ">" : (chosen ? "•" : " "), row: placed.bounds.row, column: left,
                          style: style, width: placed.bounds.width)
            drawCells(row.cells, row: placed.bounds.row, style: style)
        }
    }

    private func drawBorder(widths: [Int], drawing: inout SurfaceDrawing) {
        let theme = drawing.theme
        let contentWidth = drawing.size.width
        let contentHeight = drawing.size.height
        func write(_ text: String, _ row: Int, _ col: Int = 0, style: TextStyle? = nil) {
            drawing.write(text, row: row, column: col, style: style)
        }
        let borderStyle = drawing.resolved(.border, state: drawing.focused ? .activeBorder : nil)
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
                drawing.horizontalStroke(theme.borders.horizontal, columns: 1 ..< (contentWidth - 1), row: row, style: borderStyle)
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
}
