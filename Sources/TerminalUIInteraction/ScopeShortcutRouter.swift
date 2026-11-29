import TerminalUICore

package struct ScopeShortcutRouter {
    package init() {}

    /// Only explicit modified shortcuts participate; data and focus traversal keep their meanings.
    package func route(_ key: KeyEvent, in root: Element, active: Element) -> UIEventResult? {
        guard let key = key.globalShortcut else { return nil }
        return findShortcut(key, in: root, dialogID: active.modalID)
    }

    private func findShortcut(_ key: KeyEvent, in element: Element, dialogID: String?) -> UIEventResult? {
        guard element.isVisible, element.isEnabled else { return nil }
        var remainingDialogID = dialogID
        if element.modalID == dialogID { remainingDialogID = nil }
        if remainingDialogID == nil {
            if let binding = element.scopeKeyActions.first(where: { $0.key == key }) {
                return .rebuild(action: binding.action)
            }
        }
        let children = element.children
        // Tree order resolves duplicate bindings, including an unavailable first match.
        for index in element.childIndices(for: .navigation, inputOnly: remainingDialogID == nil) {
            if let result = findShortcut(key, in: children[index], dialogID: remainingDialogID) { return result }
        }
        return nil
    }
}
