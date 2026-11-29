import TerminalUICore

/// Queries retain distinct policies for modal, focus, state and visibility traversal.
package struct ElementTree {
    package init() {}
    package func stateKeys(_ element: Element) -> [WidgetStateKey] {
        guard element.isVisible else { return [] }
        var own = element.stateKey.map { [$0] } ?? []
        if let resize = element.layoutResize { own.append(resize.stateKey) }
        let children = element.children
        return own + element.childIndices(for: .state).flatMap { stateKeys(children[$0]) }
    }

    package func modal(_ element: Element) -> Element? {
        guard element.isVisible else { return nil }
        if element.modalID != nil { return element }
        let children = element.children
        for index in element.childIndices(for: .navigation).reversed() {
            if let modal = modal(children[index]) { return modal }
        }
        return nil
    }

    package func focusables(_ element: Element) -> [(String, Element)] {
        guard element.isVisible, element.isEnabled else { return [] }
        let children = element.children
        let input = element.childIndices(for: .navigation, inputOnly: true)
        if let policy = element.focusDelegation, let delegate = element.focusDelegate {
            let controls = input.filter { $0 != policy.childIndex }.flatMap { focusables(children[$0]) }
            if controls.isEmpty, element.allowsFocus, delegate.isVisible, delegate.isEnabled, let id = delegate.controlID {
                return [(id, element)]
            }
            return controls
        }
        let own = element.onlyTopmostChildReceivesInput ? [] : element.focusableControlID.map { [($0, element)] } ?? []
        return own + input.flatMap { focusables(children[$0]) }
    }

    package func containsFocus(_ element: Element, id: String?) -> Bool {
        guard element.isVisible, element.isEnabled, let id else { return false }
        if element.controlID == id { return true }
        let children = element.children
        return element.childIndices(for: .navigation, inputOnly: true).contains { containsFocus(children[$0], id: id) }
    }

    func focusGroup(
        in element: Element, matching predicate: (Element, Element, ElementContainer.FocusDelegation) -> Bool,
    ) -> Element? {
        guard element.isVisible, element.isEnabled else { return nil }
        let children = element.children
        for index in element.childIndices(for: .navigation, inputOnly: true) {
            if let group = focusGroup(in: children[index], matching: predicate) { return group }
        }
        if let delegate = element.focusDelegate, delegate.isVisible, delegate.isEnabled,
           let policy = element.focusDelegation, predicate(element, delegate, policy) {
            return element
        }
        return nil
    }
}
