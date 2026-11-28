import TerminalUICore

package struct MenuShortcutRouter {
    package init() {}

    /// Only explicit modified shortcuts participate; data and focus traversal keep their meanings.
    package func route(_ key: KeyEvent, in root: Element, active: Element) -> UIEventResult? {
        guard let key = key.globalShortcut else { return nil }
        return findMenuShortcut(key, in: root, dialogID: active.modalID)
    }

    private func findMenuShortcut(_ key: KeyEvent, in element: Element, dialogID: String?) -> UIEventResult? {
        guard element.isVisible, element.isEnabled else { return nil }
        var remainingDialogID = dialogID
        if element.modalID == dialogID { remainingDialogID = nil }
        if remainingDialogID == nil {
            if let item = element.menuShortcutItems.first(where: { $0.globalShortcuts.contains(key) }) {
                return .rebuild(action: item.unavailableReason == nil ? .activated(item.id) : nil)
            }
            if let id = element.controlID, let shortcut = element.selectionShortcuts.first(where: { $0.key == key }) {
                return .rebuild(action: shortcut.value.map { .selectionChanged(id, $0) })
            }
        }
        let children = remainingDialogID == nil ? element.inputChildren : element.children[...]
        // Tree order resolves duplicate bindings, including an unavailable first match.
        for child in children {
            if let result = findMenuShortcut(key, in: child, dialogID: remainingDialogID) { return result }
        }
        return nil
    }
}
