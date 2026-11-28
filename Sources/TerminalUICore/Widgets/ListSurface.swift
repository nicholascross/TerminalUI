/// Lists measure wrapped titles and allocate visible items in an index-based viewport.
struct ListSurface: RetainedSurface {
    let rows: [ListRow]
    let selection: String?
    let checkedIDs: Set<String>?
    let axis: StackLayout.Axis
    let lineLimit: Int
    let rowSpacing: Int

    fileprivate var prefixWidth: Int { checkedIDs == nil ? 2 : 6 }

    private static func title(_ row: ListRow) -> String { row.isEnabled ? row.title : "[disabled] " + row.title }

    private struct Measurement: Hashable {
        let rows: [ListRow]
        let axis: StackLayout.Axis
        let lineLimit: Int
        let rowSpacing: Int
        let prefixWidth: Int

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.axis == rhs.axis && lhs.lineLimit == rhs.lineLimit && lhs.rowSpacing == rhs.rowSpacing
                && lhs.prefixWidth == rhs.prefixWidth && lhs.rows.count == rhs.rows.count
                && zip(lhs.rows, rhs.rows).allSatisfy { ListSurface.title($0) == ListSurface.title($1) }
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(axis)
            hasher.combine(lineLimit)
            hasher.combine(rowSpacing)
            hasher.combine(prefixWidth)
            hasher.combine(rows.count)
        }
    }

    struct State {
        var cursor: String?
        var verticalPageSize: Int?
        var horizontalPageSize: Int?
    }

    var measurementKey: AnyHashable? {
        Measurement(rows: rows, axis: axis, lineLimit: lineLimit, rowSpacing: rowSpacing, prefixWidth: prefixWidth)
    }

    func layoutPreference(vertical: Bool) -> LayoutPreference {
        vertical && axis == .horizontal ? .content : .flexible()
    }

    func makeState() -> State { State() }

    func place(in context: SurfaceAllocation, state: inout State) -> ListPlacement {
        let cursor = checkedIDs == nil ? selection : state.cursor
        let placed = place(cursorID: cursor, size: context.size, offset: context.viewportOffset,
                           revealsCursor: context.revealsContent, resources: context.resources)
        if axis == .horizontal {
            state.horizontalPageSize = placed.scroll.pageSize
        } else {
            state.verticalPageSize = placed.scroll.pageSize
        }
        return placed
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<[ListPlacement.Item]>, state: inout State) -> UIEventResult? {
        switch event {
        case let .key(key):
            return respond(to: key, context: context, state: &state)
        case let .mouse(mouse) where mouse.kind == .press:
            guard let hit = context.hit else { return .rebuild(action: nil) }
            if checkedIDs != nil {
                guard let row = rows.first(where: { $0.id == hit.id }) else { return .rebuild(action: nil) }
                state.cursor = row.id
                return .rebuild(action: row.isEnabled ? .selectionChanged(context.id, row.id) : nil)
            }
            return .rebuild(action: .selectionChanged(context.id, hit.id))
        case let .mouse(mouse) where mouse.kind == .release:
            guard let hit = context.hit, let row = rows.first(where: { $0.id == hit.id }),
                  row.isEnabled, let action = row.activationID else { return nil }
            return .rebuild(action: context.activation(action))
        default: return nil
        }
    }

    private func respond(to key: KeyEvent, context: SurfaceInput<[ListPlacement.Item]>, state: inout State) -> UIEventResult? {
        guard !rows.isEmpty else { return nil }
        let multiSelect = checkedIDs != nil
        let selected = multiSelect ? state.cursor : selection
        let index = selected.flatMap { selected in rows.firstIndex { $0.id == selected } } ?? 0
        let row = rows[index]
        if key == .character(" "), multiSelect {
            return row.isEnabled ? .rebuild(action: .selectionChanged(context.id, row.id)) : .repaint
        }
        if key == .enter, let action = row.activationID.map(context.activation(_:)) ?? context.submitAction {
            return .rebuild(action: row.isEnabled ? action : nil)
        }
        let horizontal = axis == .horizontal
        let height = max(1, state.verticalPageSize ?? 1)
        let step = horizontal ? max(1, state.horizontalPageSize ?? 1) : height
        guard let next = key.navigationIndex(from: index, count: rows.count, pageSize: step, horizontal: horizontal) else { return nil }
        if multiSelect {
            state.cursor = rows[next].id
            return .repaint
        }
        let offset = context.viewportOffset
        if next < offset { context.scroll(to: next) }
        if next >= offset + height { context.scroll(to: next - height + 1) }
        return .rebuild(action: .selectionChanged(context.id, rows[next].id))
    }

    func measure(_ context: SurfaceMeasurement, state: State) -> WidgetSize {
        let width = context.width
        let prefix = prefixWidth
        var widest = min(width, prefix), tallest = 1
        var totalWidth = 0, totalHeight = 0
        for row in rows {
            let itemWidth = min(width, CellWidth.length(of: Self.title(row)) + prefix)
            let height = min(lineLimit, lines(for: row, width: width - prefix, resources: context.resources).count)
            widest = max(widest, itemWidth)
            tallest = max(tallest, height)
            totalWidth = min(width, totalWidth + itemWidth)
            totalHeight = min(4096, totalHeight + height)
        }
        let spacing = max(0, rows.count - 1) * rowSpacing
        if axis == .horizontal {
            return WidgetSize(width: min(width, max(prefix, totalWidth + spacing)), height: tallest)
        }
        return WidgetSize(width: widest, height: max(1, min(4096, totalHeight + spacing)))
    }

    private func place(
        cursorID: String?, size: WidgetSize, offset requested: Int, revealsCursor: Bool, resources: SurfaceResources,
    ) -> ListPlacement {
        let horizontal = axis == .horizontal
        let prefix = prefixWidth, spacing = rowSpacing
        let widths = horizontal ? rows.map { min(size.width, CellWidth.length(of: Self.title($0)) + prefix) } : []
        let lines = rows.enumerated().map { index, row in
            self.lines(for: row, width: (horizontal ? widths[index] : size.width) - prefix, resources: resources)
        }
        let lineLimit = min(self.lineLimit, size.height)
        let heights = lines.map { min(lineLimit, $0.count) }
        let sizes = horizontal ? widths : heights
        let capacity = horizontal ? size.width : size.height
        let cursor = rows.firstIndex { $0.id == cursorID } ?? (checkedIDs == nil ? nil : rows.indices.first)
        let limit = startIndex(endingAt: rows.count - 1, sizes: sizes, spacing: spacing, capacity: capacity)
        var offset = min(max(0, requested), limit)
        if revealsCursor, let cursor {
            let firstVisible = startIndex(endingAt: cursor, sizes: sizes, spacing: spacing, capacity: capacity)
            offset = max(firstVisible, min(offset, cursor))
        }
        var position = 0
        var placed: [ListPlacement.Item] = []
        var visibleLines: [[String]] = []
        for index in offset ..< rows.count {
            guard position < capacity, !horizontal || position + widths[index] <= capacity else { break }
            let top = horizontal ? 0 : position
            let column = horizontal ? position : 0
            let bounds = MouseRect(column: column, row: top, width: horizontal ? widths[index] : size.width,
                                   height: min(heights[index], size.height - top))
            let row = rows[index]
            placed.append(ListPlacement.Item(id: row.id, bounds: bounds, matchesRelease: checkedIDs == nil && row.isEnabled))
            visibleLines.append(lines[index])
            position += sizes[index] + spacing
        }
        let scroll = ResolvedViewport(offset: offset, limit: limit, pageSize: max(1, placed.count))
        return ListPlacement(list: self, scroll: scroll, rowBounds: placed, lines: visibleLines, cursor: cursor)
    }

    private func lines(for row: ListRow, width: Int, resources: SurfaceResources) -> [String] {
        resources.wrap(Self.title(row), width: max(1, width)).lines
    }

    private func startIndex(endingAt end: Int, sizes: [Int], spacing: Int, capacity: Int) -> Int {
        guard end >= 0 else { return 0 }
        var start = end
        var remaining = capacity - sizes[end]
        while start > 0, sizes[start - 1] + spacing <= remaining {
            start -= 1
            remaining -= sizes[start] + spacing
        }
        return start
    }
}

struct ListPlacement: RetainedSurfacePlacement {
    struct Item {
        let id: String
        let bounds: MouseRect
        let matchesRelease: Bool
    }

    let list: ListSurface
    let scroll: ResolvedViewport
    let rowBounds: [ListPlacement.Item]
    let lines: [[String]]
    let cursor: Int?

    var viewport: ResolvedViewport? { scroll }

    var input: [Item]? { rowBounds }

    static func hit(at mouse: MouseEvent, input: [Item], context: SurfaceTargetContext) -> SurfaceHit? {
        input.first(where: { $0.bounds.contains(mouse) }).map { SurfaceHit(id: $0.id, matchesRelease: $0.matchesRelease) }
    }

    func draw(in drawing: inout SurfaceDrawing) {
        let rows = list.rows
        let checkedIDs = list.checkedIDs
        let prefixWidth = list.prefixWidth
        let offset = self.scroll.offset
        let focused = drawing.focused
        if checkedIDs != nil { drawing.fill(style: drawing.resolved(.normal)) }
        if rows.isEmpty, focused {
            drawing.write("> (empty)", row: 0, style: drawing.theme.focused)
        }
        for (visibleIndex, placed) in rowBounds.enumerated() {
            let index = offset + visibleIndex
            let row = rows[index]
            let isSelected = checkedIDs?.contains(row.id) ?? (row.id == list.selection)
            let isFocusRow = focused && index == (self.cursor ?? offset)
            let marker = isFocusRow ? ">" : (checkedIDs == nil && isSelected ? "•" : " ")
            let checkbox = checkedIDs == nil ? "" : (isSelected ? "[x] " : "[ ] ")
            let rowRole: TextRole? = !row.isEnabled ? .disabled : (isSelected || isFocusRow ? .selection : nil)
            let bounds = placed.bounds
            let lines = self.lines[visibleIndex]
            let style = drawing.resolved(drawing.role, state: rowRole)
            for (lineIndex, line) in lines.prefix(bounds.height).enumerated() {
                let text = lineIndex == bounds.height - 1 && lines.count > bounds.height
                    ? CellWidth.truncate(lines.dropFirst(lineIndex).joined(separator: " "), width: max(1, bounds.width - prefixWidth)) : line
                let prefix = lineIndex == 0 ? "\(marker) \(checkbox)" : String(repeating: " ", count: prefixWidth)
                let label = prefix + text
                let padding = String(repeating: " ", count: max(0, bounds.width - CellWidth.length(of: label)))
                drawing.write(label + padding, row: bounds.row + lineIndex, column: bounds.column, style: style)
            }
        }
    }
}
