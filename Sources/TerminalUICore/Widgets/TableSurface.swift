/// The table owns column allocation, row selection and the index-based viewport.
struct TableSurface: ElementSurface {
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

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        WidgetSize(width: context.width, height: rows.count + TablePlacement.reservedRows(bordered: bordered))
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        TablePlacement(self, size: context.size, offset: state.viewport.offset, revealsSelection: context.revealsContent)
    }

    func respond(
        to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        switch event {
        case let .mouse(mouse) where mouse.kind == .press:
            return .rebuild(action: hit.map { .selectionChanged(context.id, $0.id) })
        case let .key(key):
            guard !rows.isEmpty else { return nil }
            if key == .enter, let submit = context.submitID { return .rebuild(action: .activated(submit)) }
            let index = selection.flatMap { selection in rows.firstIndex { $0.id == selection } } ?? 0
            let step = max(1, state.viewport.resolved?.pageSize ?? 1)
            guard let next = key.navigationIndex(from: index, count: rows.count, pageSize: step) else { return nil }
            let offset = state.viewport.offset
            if next < offset { state.viewport.requestedOffset = next }
            if next >= offset + step { state.viewport.requestedOffset = next - step + 1 }
            return .rebuild(action: .selectionChanged(context.id, rows[next].id))
        default:
            return nil
        }
    }
}

/// A table reserves its header and border before allocating visible body rows.
private struct TablePlacement: ResolvedSurface {
    let table: TableSurface
    let scroll: ResolvedViewport
    let rowBounds: [SurfaceHitRegion]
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
            SurfaceHitRegion(id: row.id, bounds: MouseRect(column: left, row: firstRow + index,
                                                      width: max(0, size.width - 2 * left), height: 1))
        }
    }

    var viewport: ResolvedViewport? { scroll }

    var input: (any SurfaceInputGeometry)? { SurfaceHitRegions(rowBounds) }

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

private extension TablePlacement {
    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        let columns = table.columns, rows = table.rows, selected = table.selection, bordered = table.bordered
        let element = context.element
        let focusedID = context.focusedID
        let originX = context.originX
        let originY = context.originY
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
            context.resolved(role, state: state)
        }
        let widths = columnWidths
        if bordered { drawBorder(widths: widths, context: context, canvas: &canvas) }
        func drawCells(_ cells: [String], row: Int, style: TextStyle) {
            var position = left + 2
            for (index, width) in widths.enumerated() {
                guard row < contentHeight, position < contentWidth - left else { break }
                if width > 0, index < cells.count {
                    canvas.write(CellWidth.truncate(String(cells[index].prefix(100000).prefix { !$0.isNewline }), width: width),
                                 x: originX + position, y: originY + row, style: style, clipWidth: width)
                }
                position += width + 1
            }
        }
        if !bordered || contentHeight > 2 {
            drawCells(columns.map(\.title), row: headerRow, style: resolved(.heading))
        }
        let focused = focusedID == element.controlID
        if rows.isEmpty, focused, scroll.pageSize > 0 {
            canvas.write("> (empty)", x: originX + left, y: originY + firstRow,
                         style: resolved(.focused), clipWidth: max(0, contentWidth - 2 * left))
        }
        for (index, placed) in rowBounds.enumerated() {
            let row = rows[scroll.offset + index]
            let chosen = row.id == selected
            let focusRow = focused && (chosen || (!hasSelection && index == 0))
            let style = resolved(element.textRole, state: chosen || focusRow ? .selection : nil)
            canvas.write(focusRow ? ">" : (chosen ? "•" : " "), x: originX + left,
                         y: originY + placed.bounds.row, style: style, clipWidth: placed.bounds.width)
            drawCells(row.cells, row: placed.bounds.row, style: style)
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
}
