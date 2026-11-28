import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

struct FieldPainter {
    struct Content {
        let id: String
        let value: String
        let placeholder: String
        let multiline: Bool

        var stateKey: WidgetStateKey { WidgetStateKey(field: id, multiline: multiline) }
    }

    let coordinates: EditorCoordinates

    func draw(
        _ content: Content, node: LayoutNode, context: ElementPaintContext, state: inout WidgetState, canvas: inout Canvas,
    ) {
        let value = content.value, placeholder = content.placeholder, multiline = content.multiline
        let element = context.element
        let focusedID = context.focusedID
        let originX = context.originX
        let originY = context.originY
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        let manuallyScrolled = context.manuallyScrolled
        func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
            context.resolved(role, state: state)
        }
        func write(_ text: String, _ row: Int, _ col: Int = 0, style: TextStyle? = nil) {
            context.write(text, row: row, column: col, style: style, canvas: &canvas)
        }
        let fieldRole: TextRole = if case .normal = element.textRole { .field } else { element.textRole }
        if state.viewport.width != contentWidth { state.editor.preferredColumn = nil }
        state.viewport.width = contentWidth
        let chars = Array(value.prefix(100000))
        let caret = min(state.editor.caret ?? chars.count, chars.count)
        let coordinates = coordinates.positions(chars, width: contentWidth, multiline: multiline)
        let caretCoordinate = coordinates[caret]
        var verticalOffset = multiline ? max(0, state.viewport.offset ?? 0) : 0
        if multiline {
            state.viewport.height = contentHeight
            state.viewport.limit = max(0, coordinates[chars.count].1 - contentHeight + 1)
            verticalOffset = min(verticalOffset, state.viewport.limit ?? 0)
            if !manuallyScrolled.contains(content.stateKey) {
                if caretCoordinate.1 < verticalOffset { verticalOffset = caretCoordinate.1 }
                if caretCoordinate.1 >= verticalOffset + contentHeight {
                    verticalOffset = max(0, caretCoordinate.1 - contentHeight + 1)
                }
            }
            state.viewport.offset = verticalOffset
        }
        let horizontalOffset = multiline ? 0 : max(0, caretCoordinate.0 - contentWidth + 1)
        node.mouse?.horizontalOffset = horizontalOffset
        node.mouse?.verticalOffset = verticalOffset
        if chars.isEmpty, !placeholder.isEmpty { write(placeholder, 0, style: resolved(.muted)) }
        let anchor = min(state.editor.selection ?? caret, chars.count)
        let selection = min(anchor, caret) ..< max(anchor, caret)
        for (index, char) in chars.enumerated() where char != "\n" {
            let (cellX, cellY) = coordinates[index]
            let localX = cellX - horizontalOffset, localY = cellY - verticalOffset
            guard localY >= 0, localY < contentHeight, localX < contentWidth else { continue }
            var style = resolved(fieldRole, state: selection.contains(index) ? .selection : nil)
            if focusedID == content.id, index == caret { style.reversed.toggle() }
            if localX == -1, CellWidth.width(of: char) == 2 {
                write("�", localY, style: style)
                continue
            }
            guard localX >= 0 else { continue }
            canvas.write(String(char), x: originX + localX, y: originY + localY,
                         style: style, clipWidth: contentWidth - localX)
        }
        if focusedID == content.id, caret == chars.count || chars[caret] == "\n" {
            let localX = caretCoordinate.0 - horizontalOffset, localY = caretCoordinate.1 - verticalOffset
            if localX >= 0, localX < contentWidth, localY >= 0, localY < contentHeight {
                let cursor = chars.isEmpty && !placeholder.isEmpty ? String(placeholder.prefix(1)) : " "
                canvas.write(cursor, x: originX + localX, y: originY + localY, style: resolved(.cursor), clipWidth: contentWidth - localX)
            }
        }
    }
}
