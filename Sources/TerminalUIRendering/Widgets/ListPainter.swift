import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

struct ListPainter {
    let states: WidgetStateStore
    let textLayouts: TextLayoutCache
    let metrics: TextMetrics

    func draw(node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas) {
        guard case let .list(id, rows, selected) = context.element.kind else { return }
        let element = context.element
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        let bounds = context.bounds
        let stateID = "list:" + id
        let checkedIDs = element.multiSelection
        let horizontal = element.listAxis == .horizontal
        let prefixWidth = element.listPrefixWidth
        let spacing = element.listRowSpacing
        let widths = rows.map { row in
            horizontal ? min(contentWidth, metrics.cellLength(row.displayTitle) + prefixWidth) : contentWidth
        }
        let lines = rows.enumerated().map { index, row in
            textLayouts.layout(row.displayTitle, width: max(1, widths[index] - prefixWidth)).lines
        }
        let lineLimit = min(element.listLineLimit, contentHeight)
        let heights = lines.map { min(lineLimit, $0.count) }
        let sizes = horizontal ? widths : heights
        let capacity = horizontal ? contentWidth : contentHeight
        let cursorID = checkedIDs == nil ? selected : states[stateID].listCursor
        let cursor = rows.firstIndex { $0.id == cursorID } ?? (checkedIDs == nil ? nil : rows.indices.first)
        let limit = startIndex(endingAt: rows.count - 1, sizes: sizes, spacing: spacing, capacity: capacity)
        states[stateID].viewport.limit = limit
        var offset = min(max(0, states[stateID].viewport.offset ?? 0), limit)
        if !context.manuallyScrolled.contains(stateID), let cursor {
            let firstVisible = startIndex(endingAt: cursor, sizes: sizes, spacing: spacing, capacity: capacity)
            offset = max(firstVisible, min(offset, cursor))
        }
        states[stateID].viewport.offset = offset
        let focused = context.focusedID == id
        if checkedIDs != nil {
            canvas.fill(x: context.originX, y: context.originY, width: contentWidth, height: contentHeight,
                        style: context.resolved(.normal))
        }
        if rows.isEmpty, focused {
            context.write("> (empty)", row: 0, style: context.theme.focused, canvas: &canvas)
        }
        var position = 0
        var visibleItems = 0
        for index in offset ..< rows.count {
            guard position < capacity, !horizontal || position + widths[index] <= capacity else { break }
            let row = rows[index]
            let isSelected = checkedIDs?.contains(row.id) ?? (row.id == selected)
            let isFocusRow = focused && index == (cursor ?? offset)
            let marker = isFocusRow ? ">" : (checkedIDs == nil && isSelected ? "•" : " ")
            let checkbox = checkedIDs == nil ? "" : (isSelected ? "[x] " : "[ ] ")
            let state: TextRole? = !row.isEnabled ? .disabled : (isSelected || isFocusRow ? .selection : nil)
            let column = horizontal ? position : 0
            let top = horizontal ? 0 : position
            let width = widths[index]
            let height = min(heights[index], contentHeight - top)
            node.mouse?.rows.append((row.id, MouseRect(column: bounds.column + column, row: bounds.row + top,
                                                       width: width, height: height)))
            let style = context.resolved(element.textRole, state: state)
            for (lineIndex, line) in lines[index].prefix(height).enumerated() {
                let text = lineIndex == height - 1 && lines[index].count > height
                    ? metrics.truncate(lines[index].dropFirst(lineIndex).joined(separator: " "), width: max(1, width - prefixWidth)) : line
                let prefix = lineIndex == 0 ? "\(marker) \(checkbox)" : String(repeating: " ", count: prefixWidth)
                let label = prefix + text
                let padding = String(repeating: " ", count: max(0, width - metrics.cellLength(label)))
                context.write(label + padding, row: top + lineIndex, column: column, style: style, canvas: &canvas)
            }
            position += sizes[index] + spacing
            visibleItems += 1
        }
        if horizontal {
            states[stateID].viewport.width = max(1, visibleItems)
        } else {
            states[stateID].viewport.height = max(1, visibleItems)
        }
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
