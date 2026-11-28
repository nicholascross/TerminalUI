import TerminalUICore

/// Keyboard selection and activation for application-controlled lists and tables.
package struct CollectionInteraction {
    let states: WidgetStateStore

    package init(states: WidgetStateStore) {
        self.states = states
    }

    package func handle(_ key: KeyEvent, control: Element) -> UIEventResult {
        let id: String, ids: [String], selection: String?, stateID: WidgetStateKey, listRows: [ListRow]?
        let isMultiSelect = control.multiSelection != nil
        switch control.kind {
        case let .list(value, rows, selected):
            id = value
            ids = rows.map(\.id)
            stateID = WidgetStateKey(.list, value)
            listRows = rows
            selection = isMultiSelect ? states[stateID].listCursor : selected
        case let .table(value, _, rows, selected, _):
            id = value
            ids = rows.map(\.id)
            stateID = WidgetStateKey(.table, value)
            listRows = nil
            selection = selected
        default: return .rebuild(action: .unhandledKey(key))
        }
        guard !ids.isEmpty else { return .rebuild(action: .unhandledKey(key)) }
        let index = selection.flatMap { ids.firstIndex(of: $0) } ?? 0
        let row = listRows?[index]
        if key == .character(" "), isMultiSelect {
            guard row?.isEnabled == true else { return .repaint }
            return .rebuild(action: .selectionChanged(id, ids[index]))
        }
        if key == .enter, let submitID = row?.activationID ?? control.submitID {
            if row?.isEnabled == false { return .rebuild(action: nil) }
            return .rebuild(action: .activated(submitID))
        }
        let horizontal = control.listAxis == .horizontal
        let viewport = states[stateID].viewport
        let step = max(1, (horizontal ? viewport.width : viewport.height) ?? 1)
        let next: Int
        switch key {
        case .up where !horizontal, .left where horizontal: next = max(0, index - 1)
        case .down where !horizontal, .right where horizontal: next = min(ids.count - 1, index + 1)
        case .pageUp: next = max(0, index - step)
        case .pageDown: next = min(ids.count - 1, index + step)
        case .home: next = 0
        case .end: next = ids.count - 1
        default: return .rebuild(action: .unhandledKey(key))
        }
        if isMultiSelect {
            states[stateID].listCursor = ids[next]
            return .repaint
        }
        let height = max(1, viewport.height ?? 1)
        let offset = viewport.offset ?? 0
        if next < offset { states[stateID].viewport.offset = next }
        if next >= offset + height { states[stateID].viewport.offset = next - height + 1 }
        return .rebuild(action: .selectionChanged(id, ids[next]))
    }
}
