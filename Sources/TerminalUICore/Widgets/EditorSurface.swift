import Foundation

/// The editor owns its application value, caret motion and visual-row coordinate strategy.
struct EditorSurface: ElementSurface {
    let value: String
    let placeholder: String
    let multiline: Bool

    private struct State {
        var caret: Int?
        var selection: Int?
        var preferredColumn: Int?
        var width: Int?
    }

    private struct Measurement: Hashable {
        let value: String
        let placeholder: String
        let multiline: Bool
    }

    var measurementKey: AnyHashable? { Measurement(value: value, placeholder: placeholder, multiline: multiline) }

    func layoutPreference(vertical: Bool) -> LayoutPreference { vertical ? .content : .flexible() }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        let text = value.isEmpty ? placeholder : value
        return WidgetSize(
            width: min(context.width, max(1, CellWidth.length(of: text))),
            height: multiline ? max(1, context.resources.textLayouts.layout(text, width: context.width).lines.count) : 1,
        )
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        var editor = state[State.self] ?? State()
        if editor.width != context.size.width { editor.preferredColumn = nil }
        editor.width = context.size.width
        state[State.self] = editor
        let text = coordinates(in: context.resources).layout(value, width: context.size.width, multiline: multiline)
        return EditorPlacement(text: text, caret: editor.caret, anchor: editor.selection, placeholder: placeholder,
                               size: context.size, multiline: multiline, showsCaret: context.revealsContent, viewport: state.viewport)
    }

    func respond(
        to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        switch event {
        case let .key(key):
            if key == .enter, let submit = context.submitID { return .rebuild(action: .activated(submit)) }
            var editor = state[State.self] ?? State()
            let result = edit(key, id: context.id, state: &editor, resources: context.resources)
            state[State.self] = editor
            return result
        case let .mouse(mouse) where mouse.kind == .press:
            guard let geometry = context.geometry as? EditorInputGeometry else { return .rebuild(action: nil) }
            let text = coordinates(in: context.resources).layout(value, width: geometry.width, multiline: multiline)
            let row = min(mouse.row + geometry.verticalOffset, text.lastRow)
            let column = mouse.column + geometry.horizontalOffset
            var editor = state[State.self] ?? State()
            editor.caret = text.nearestCaret(column: column, row: row) ?? text.characters.count
            editor.selection = nil
            editor.preferredColumn = nil
            state[State.self] = editor
            return .rebuild(action: nil)
        default: return nil
        }
    }

    private func coordinates(in resources: SurfaceResources) -> EditorCoordinates {
        resources.shared(EditorCoordinates.self) { EditorCoordinates() }
    }

    private func edit(_ key: KeyEvent, id: String, state: inout State, resources: SurfaceResources) -> UIEventResult {
        switch key {
        case .altCharacter, .controlCharacter: return .rebuild(action: .unhandledKey(key))
        default: break
        }
        if multiline {
            switch key {
            case .up, .down, .shiftUp, .shiftDown:
                return moveVertically(key, state: &state, coordinates: coordinates(in: resources))
            default: break
            }
        }
        var chars = Array(value)
        var position = min(state.caret ?? chars.count, chars.count)
        let anchor = min(state.selection ?? position, chars.count)
        let selected = min(anchor, position) ..< max(anchor, position)
        let hadSelection = !selected.isEmpty
        switch key {
        case .up, .down, .shiftUp, .shiftDown: break
        default: state.preferredColumn = nil
        }
        switch key {
        case .shiftLeft, .shiftRight:
            if state.selection == nil { state.selection = position }
            position = key == .shiftLeft ? max(0, position - 1) : min(chars.count, position + 1)
            state.caret = position
            return .rebuild(action: nil)
        case .character, .paste, .delete, .backspace, .enter, .shiftEnter:
            if key == .enter || key == .shiftEnter, !multiline { break }
            if hadSelection {
                chars.removeSubrange(selected)
                position = selected.lowerBound
            }
            state.selection = nil
            if hadSelection, key == .delete || key == .backspace {
                state.caret = position
                return .rebuild(action: .textChanged(id, String(chars)))
            }
        default: state.selection = nil
        }
        switch key {
        case .left: position = hadSelection ? selected.lowerBound : max(0, position - 1)
        case .right: position = hadSelection ? selected.upperBound : min(chars.count, position + 1)
        case .home:
            while position > 0, chars[position - 1] != "\n" {
                position -= 1
            }
        case .end:
            while position < chars.count, chars[position] != "\n" {
                position += 1
            }
        case .delete:
            if position < chars.count {
                chars.remove(at: position)
                state.caret = position
                return .rebuild(action: .textChanged(id, String(chars)))
            }
        case .backspace:
            if position > 0 {
                chars.remove(at: position - 1)
                position -= 1
                state.caret = position
                return .rebuild(action: .textChanged(id, String(chars)))
            }
        case let .character(char):
            guard !char.isControlCharacter else { return .rebuild(action: nil) }
            return insert(String(char), chars: chars, at: position, id: id, state: &state)
        case .enter where multiline, .shiftEnter where multiline:
            chars.insert("\n", at: position)
            position += 1
            state.caret = position
            return .rebuild(action: .textChanged(id, String(chars)))
        case let .paste(text):
            let inserted = pasteCharacters(text)
            return insert(String(inserted), chars: chars, at: position, id: id, state: &state)
        default: return .rebuild(action: .unhandledKey(key))
        }
        state.caret = position
        return .rebuild(action: nil)
    }

    private func insert(_ text: String, chars: [Character], at position: Int, id: String, state: inout State) -> UIEventResult {
        let prefix = String(chars.prefix(position)) + text
        let result = prefix + String(chars.dropFirst(position))
        state.caret = prefix.count
        return .rebuild(action: .textChanged(id, result))
    }

    private func moveVertically(_ key: KeyEvent, state: inout State, coordinates: EditorCoordinates) -> UIEventResult {
        let text = coordinates.layoutForNavigation(value, width: state.width ?? 4096)
        let count = text.characters.count
        let position = min(state.caret ?? count, count)
        if key == .shiftUp || key == .shiftDown {
            if state.selection == nil { state.selection = position }
        } else {
            state.selection = nil
        }
        let current = text.positions[position]
        let desiredColumn = state.preferredColumn ?? current.column
        state.preferredColumn = desiredColumn
        let movesUp = key == .up || key == .shiftUp
        let targetRow = current.row + (movesUp ? -1 : 1)
        state.caret = text.nearestCaret(column: desiredColumn, row: targetRow) ?? position
        return .rebuild(action: nil)
    }

    private func pasteCharacters(_ text: String) -> [Character] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let safe = normalized.filter { $0 == "\n" || !$0.isControlCharacter }
        return Array(multiline ? safe : safe.replacingOccurrences(of: "\n", with: " "))
    }
}

private extension Character {
    var isControlCharacter: Bool {
        unicodeScalars.contains { $0.value < 32 || (0x7F ... 0x9F).contains($0.value) }
    }
}

private struct EditorInputGeometry: SurfaceInputGeometry {
    let width: Int
    let horizontalOffset: Int
    let verticalOffset: Int
}

/// Resolves caret, selection and scroll against an allocated editor viewport.
private struct EditorPlacement: ResolvedSurface {
    let text: EditorTextLayout
    let caret: Int
    let selection: Range<Int>
    let placeholder: String
    let offsets: EditorInputGeometry
    let viewport: ResolvedViewport?
    var input: (any SurfaceInputGeometry)? { offsets }

    init(text: EditorTextLayout, caret savedCaret: Int?, anchor savedAnchor: Int?, placeholder: String, size: WidgetSize,
         multiline: Bool, showsCaret: Bool, viewport state: ViewportState) {
        self.text = text
        self.placeholder = placeholder
        let count = text.characters.count
        let caret = min(savedCaret ?? count, count)
        self.caret = caret
        let anchor = min(savedAnchor ?? caret, count)
        selection = min(anchor, caret) ..< max(anchor, caret)
        let point = text.positions[caret]
        let horizontalOffset = multiline ? 0 : max(0, point.column - size.width + 1)
        if multiline {
            let limit = max(0, text.lastRow - size.height + 1)
            var offset = min(max(0, state.offset), limit)
            if showsCaret {
                offset = max(point.row - size.height + 1, min(offset, point.row))
            }
            viewport = ResolvedViewport(offset: offset, limit: limit, pageSize: size.height)
        } else {
            viewport = nil
        }
        offsets = EditorInputGeometry(width: size.width, horizontalOffset: horizontalOffset, verticalOffset: viewport?.offset ?? 0)
    }

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        let element = context.element
        let focused = context.focusedID == element.controlID
        let originX = context.originX
        let originY = context.originY
        let contentWidth = context.contentWidth
        let contentHeight = context.contentHeight
        func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
            context.resolved(role, state: state)
        }
        func write(_ text: String, _ row: Int, _ col: Int = 0, style: TextStyle? = nil) {
            context.write(text, row: row, column: col, style: style, canvas: &canvas)
        }
        let fieldRole: TextRole = if case .normal = element.textRole { .field } else { element.textRole }
        let chars = text.characters
        let coordinates = text.positions
        let caretCoordinate = coordinates[caret]
        let horizontalOffset = offsets.horizontalOffset, verticalOffset = offsets.verticalOffset
        if chars.isEmpty, !placeholder.isEmpty { write(placeholder, 0, style: resolved(.muted)) }
        for (index, char) in chars.enumerated() where char != "\n" {
            let (cellX, cellY) = coordinates[index]
            let localX = cellX - horizontalOffset, localY = cellY - verticalOffset
            guard localY >= 0, localY < contentHeight, localX < contentWidth else { continue }
            var style = resolved(fieldRole, state: selection.contains(index) ? .selection : nil)
            if focused, index == caret { style.reversed.toggle() }
            if localX == -1, CellWidth.width(of: char) == 2 {
                write("�", localY, style: style)
                continue
            }
            guard localX >= 0 else { continue }
            canvas.write(String(char), x: originX + localX, y: originY + localY,
                         style: style, clipWidth: contentWidth - localX)
        }
        if focused, caret == chars.count || chars[caret] == "\n" {
            let localX = caretCoordinate.0 - horizontalOffset, localY = caretCoordinate.1 - verticalOffset
            if localX >= 0, localX < contentWidth, localY >= 0, localY < contentHeight {
                let cursor = chars.isEmpty && !placeholder.isEmpty ? String(placeholder.prefix(1)) : " "
                canvas.write(cursor, x: originX + localX, y: originY + localY, style: resolved(.cursor), clipWidth: contentWidth - localX)
            }
        }
    }
}
