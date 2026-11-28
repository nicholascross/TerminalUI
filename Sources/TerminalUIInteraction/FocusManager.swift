import TerminalUICore

/// Owns modal restoration and successor selection when controls disappear.
package final class FocusManager {
    package private(set) var focusedID: String?
    private var previousFocus: String?
    private var modalActive = false
    private var previousOrder: [String] = []
    private var pendingGroupFocus: (delegateID: String, original: String?)?
    let tree: ElementTree

    package init(tree: ElementTree) {
        self.tree = tree
    }

    package func setFocus(_ id: String?) {
        focusedID = id
    }

    func focusGroupAfterUpdate(_ id: String, keepCurrentFocus: Bool = true) {
        pendingGroupFocus = (id, keepCurrentFocus ? focusedID : nil)
    }

    package func reset() {
        focusedID = nil
        previousFocus = nil
        modalActive = false
        previousOrder = []
        pendingGroupFocus = nil
    }

    package func requestFocus(_ id: String, in root: Element) -> Bool {
        guard tree.focusables(tree.modal(root) ?? root).contains(where: { $0.0 == id }) else { return false }
        focusedID = id
        return true
    }

    @discardableResult
    package func synchronize(_ root: Element) -> Bool {
        let previous = focusedID
        let groupFocus = pendingGroupFocus
        pendingGroupFocus = nil
        let activeModal = tree.modal(root)
        let enteringModal = activeModal != nil && !modalActive
        if enteringModal { previousFocus = focusedID }
        if activeModal == nil, modalActive { focusedID = previousFocus; previousFocus = nil }
        modalActive = activeModal != nil
        let active = activeModal ?? root
        let controls = tree.focusables(active)
        let order = controls.map(\.0)
        let startingScope = !order.contains(where: { $0 == focusedID }) && !previousOrder.contains(where: { order.contains($0) })
        if (startingScope || enteringModal), let preferred = controls.first(where: { $0.1.prefersInitialFocus }) {
            focusedID = preferred.0
        }
        if let groupFocus, groupFocus.original.map({ $0 == focusedID && !order.contains($0) }) ?? true,
           let group = tree.focusGroup(in: active, matching: { _, delegate, _ in delegate.controlID == groupFocus.delegateID }),
           let destination = tree.focusables(group).first?.0 {
            focusedID = destination
        }
        if !order.contains(where: { $0 == focusedID }) {
            let oldIndex = focusedID.flatMap { previousOrder.firstIndex(of: $0) } ?? 0
            let successors = previousOrder.dropFirst(min(oldIndex + 1, previousOrder.count))
            focusedID = successors.first(where: { order.contains($0) }) ?? order.first
        }
        previousOrder = order
        return focusedID != previous
    }
}
