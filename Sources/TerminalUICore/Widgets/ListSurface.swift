/// Lists measure wrapped titles and allocate visible items in an index-based viewport.
struct ListSurface: ElementSurface {
    let rows: [ListRow]
    let selection: String?
    let checkedIDs: Set<String>?
    let axis: StackLayout.Axis
    let lineLimit: Int
    let rowSpacing: Int

    fileprivate var prefixWidth: Int { checkedIDs == nil ? 2 : 6 }

    private struct Measurement: Hashable {
        let rows: [ListRow]
        let axis: StackLayout.Axis
        let lineLimit: Int
        let rowSpacing: Int
        let prefixWidth: Int

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.axis == rhs.axis && lhs.lineLimit == rhs.lineLimit && lhs.rowSpacing == rhs.rowSpacing
                && lhs.prefixWidth == rhs.prefixWidth && lhs.rows.count == rhs.rows.count
                && zip(lhs.rows, rhs.rows).allSatisfy { $0.displayTitle == $1.displayTitle }
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(axis)
            hasher.combine(lineLimit)
            hasher.combine(rowSpacing)
            hasher.combine(prefixWidth)
            hasher.combine(rows.count)
        }
    }

    private struct State {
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

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        var saved = state[State.self] ?? State()
        let cursor = checkedIDs == nil ? selection : saved.cursor
        let placed = place(cursorID: cursor, size: context.size, offset: state.viewport.offset,
                           revealsCursor: context.revealsContent, cache: context.resources.textLayouts)
        if axis == .horizontal {
            saved.horizontalPageSize = placed.scroll.pageSize
        } else {
            saved.verticalPageSize = placed.scroll.pageSize
        }
        state[State.self] = saved
        return placed
    }

    func respond(
        to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        switch event {
        case let .key(key):
            return respond(to: key, id: context.id, submitID: context.submitID, context: context, state: &state)
        case let .mouse(mouse) where mouse.kind == .press:
            guard let hit else { return .rebuild(action: nil) }
            if checkedIDs != nil {
                guard let row = rows.first(where: { $0.id == hit.id }) else { return .rebuild(action: nil) }
                var saved = state[State.self] ?? State()
                saved.cursor = row.id
                state[State.self] = saved
                return .rebuild(action: row.isEnabled ? .selectionChanged(context.id, row.id) : nil)
            }
            return .rebuild(action: .selectionChanged(context.id, hit.id))
        case let .mouse(mouse) where mouse.kind == .release:
            guard let hit, let row = rows.first(where: { $0.id == hit.id }), row.isEnabled, let action = row.activationID else { return nil }
            return .rebuild(action: .activated(context.actionID(for: action)))
        default: return nil
        }
    }

    private func respond(
        to key: KeyEvent, id: String, submitID: String?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        guard !rows.isEmpty else { return nil }
        let multiSelect = checkedIDs != nil
        var saved = state[State.self] ?? State()
        let selected = multiSelect ? saved.cursor : selection
        let index = selected.flatMap { selected in rows.firstIndex { $0.id == selected } } ?? 0
        let row = rows[index]
        if key == .character(" "), multiSelect {
            return row.isEnabled ? .rebuild(action: .selectionChanged(id, row.id)) : .repaint
        }
        if key == .enter, let action = row.activationID.map(context.actionID(for:)) ?? submitID {
            return .rebuild(action: row.isEnabled ? .activated(action) : nil)
        }
        let horizontal = axis == .horizontal
        let height = max(1, saved.verticalPageSize ?? 1)
        let step = horizontal ? max(1, saved.horizontalPageSize ?? 1) : height
        guard let next = key.navigationIndex(from: index, count: rows.count, pageSize: step, horizontal: horizontal) else { return nil }
        if multiSelect {
            saved.cursor = rows[next].id
            state[State.self] = saved
            return .repaint
        }
        let offset = state.viewport.offset
        if next < offset { state.viewport.requestedOffset = next }
        if next >= offset + height { state.viewport.requestedOffset = next - height + 1 }
        return .rebuild(action: .selectionChanged(id, rows[next].id))
    }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        let width = context.width
        let cache = context.resources.textLayouts
        let prefix = prefixWidth
        var widest = min(width, prefix), tallest = 1
        var totalWidth = 0, totalHeight = 0
        for row in rows {
            let itemWidth = min(width, CellWidth.length(of: row.displayTitle) + prefix)
            let height = min(lineLimit, lines(for: row, width: width - prefix, cache: cache).count)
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
        cursorID: String?, size: WidgetSize, offset requested: Int, revealsCursor: Bool, cache: TextLayoutCache,
    ) -> ListPlacement {
        let horizontal = axis == .horizontal
        let prefix = prefixWidth, spacing = rowSpacing
        let widths = horizontal ? rows.map { min(size.width, CellWidth.length(of: $0.displayTitle) + prefix) } : []
        let lines = rows.enumerated().map { index, row in
            self.lines(for: row, width: (horizontal ? widths[index] : size.width) - prefix, cache: cache)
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
        var placed: [SurfaceHitRegion] = []
        var visibleLines: [[String]] = []
        for index in offset ..< rows.count {
            guard position < capacity, !horizontal || position + widths[index] <= capacity else { break }
            let top = horizontal ? 0 : position
            let column = horizontal ? position : 0
            let bounds = MouseRect(column: column, row: top, width: horizontal ? widths[index] : size.width,
                                   height: min(heights[index], size.height - top))
            placed.append(SurfaceHitRegion(id: rows[index].id, bounds: bounds))
            visibleLines.append(lines[index])
            position += sizes[index] + spacing
        }
        let scroll = ResolvedViewport(offset: offset, limit: limit, pageSize: max(1, placed.count))
        return ListPlacement(list: self, scroll: scroll, rowBounds: placed, lines: visibleLines, cursor: cursor)
    }

    private func lines(for row: ListRow, width: Int, cache: TextLayoutCache) -> [String] {
        cache.layout(row.displayTitle, width: max(1, width)).lines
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

private struct ListPlacement: ResolvedSurface {
    let list: ListSurface
    let scroll: ResolvedViewport
    let rowBounds: [SurfaceHitRegion]
    let lines: [[String]]
    let cursor: Int?

    var viewport: ResolvedViewport? { scroll }

    var input: (any SurfaceInputGeometry)? { SurfaceHitRegions(rowBounds, matchesRelease: list.checkedIDs == nil) }

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        let element = context.element
        let rows = list.rows
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        let checkedIDs = list.checkedIDs
        let prefixWidth = list.prefixWidth
        let offset = self.scroll.offset
        let focused = context.focusedID == element.controlID
        if checkedIDs != nil {
            canvas.fill(x: context.originX, y: context.originY, width: contentWidth, height: contentHeight,
                        style: context.resolved(.normal))
        }
        if rows.isEmpty, focused {
            context.write("> (empty)", row: 0, style: context.theme.focused, canvas: &canvas)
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
            let style = context.resolved(element.textRole, state: rowRole)
            for (lineIndex, line) in lines.prefix(bounds.height).enumerated() {
                let text = lineIndex == bounds.height - 1 && lines.count > bounds.height
                    ? CellWidth.truncate(lines.dropFirst(lineIndex).joined(separator: " "), width: max(1, bounds.width - prefixWidth)) : line
                let prefix = lineIndex == 0 ? "\(marker) \(checkbox)" : String(repeating: " ", count: prefixWidth)
                let label = prefix + text
                let padding = String(repeating: " ", count: max(0, bounds.width - CellWidth.length(of: label)))
                context.write(label + padding, row: bounds.row + lineIndex, column: bounds.column, style: style, canvas: &canvas)
            }
        }
    }
}
