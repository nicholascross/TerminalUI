import TerminalUICore

/// Queries retain distinct policies for modal, focus, state and visibility traversal.
package struct ElementTree {
    package init() {}
    package func stateKeys(_ element: Element) -> [WidgetStateKey] {
        guard element.isVisible else { return [] }
        var own = element.stateKey.map { [$0] } ?? []
        if let resize = element.layoutResize { own.append(resize.stateKey) }
        return own + element.children.flatMap { stateKeys($0) }
    }

    package func modal(_ element: Element) -> Element? {
        guard element.isVisible else { return nil }
        if element.modalID != nil { return element }
        for child in element.children.reversed() {
            if let modal = modal(child) { return modal }
        }
        return nil
    }

    package func focusables(_ element: Element) -> [(String, Element)] {
        guard element.isVisible, element.isEnabled else { return [] }
        if let policy = element.focusDelegation, let delegate = element.focusDelegate {
            let controls = element.inputChildren.indices.filter { $0 != policy.childIndex }
                .flatMap { focusables(element.inputChildren[$0]) }
            if controls.isEmpty, element.allowsFocus, delegate.isVisible, delegate.isEnabled, let id = delegate.controlID {
                return [(id, element)]
            }
            return controls
        }
        if element.onlyTopmostChildReceivesInput { return element.inputChildren.flatMap { focusables($0) } }
        let own = element.focusableControlID.map { [($0, element)] } ?? []
        return own + element.children.flatMap { focusables($0) }
    }

    package func containsFocus(_ element: Element, id: String?) -> Bool {
        guard element.isVisible, element.isEnabled, let id else { return false }
        if element.controlID == id { return true }
        return element.inputChildren.contains { containsFocus($0, id: id) }
    }

    func focusGroup(
        in element: Element, matching predicate: (Element, Element, ElementContainer.FocusDelegation) -> Bool,
    ) -> Element? {
        guard element.isVisible, element.isEnabled else { return nil }
        for child in element.inputChildren {
            if let group = focusGroup(in: child, matching: predicate) { return group }
        }
        if let delegate = element.focusDelegate, delegate.isVisible, delegate.isEnabled,
           let policy = element.focusDelegation, predicate(element, delegate, policy) {
            return element
        }
        return nil
    }
}
