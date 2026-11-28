import TerminalUICore

/// Queries retain distinct policies for modal, focus, state and visibility traversal.
package struct ElementTree {
    package init() {}
    package func stateKeys(_ element: Element) -> [WidgetStateKey] {
        guard element.isVisible else { return [] }
        let own = element.stateKey.map { [$0] } ?? []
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
        if element.onlyTopmostChildReceivesInput { return element.inputChildren.flatMap { focusables($0) } }
        if let container = element.container, let header = container.header, let body = container.children.last {
            let controls = focusables(body)
            if controls.isEmpty, element.allowsFocus, header.isVisible, header.isEnabled, let id = header.controlID {
                return [(id, element)]
            }
            return controls
        }
        let own = element.focusableControlID.map { [($0, element)] } ?? []
        return own + element.children.flatMap { focusables($0) }
    }

    package func containsFocus(_ element: Element, id: String?) -> Bool {
        guard element.isVisible, element.isEnabled, let id else { return false }
        if element.controlID == id { return true }
        return element.inputChildren.contains { containsFocus($0, id: id) }
    }

    func tabbedPanel(in element: Element, matching predicate: (Element, Element) -> Bool) -> Element? {
        guard element.isVisible, element.isEnabled else { return nil }
        for child in element.inputChildren {
            if let panel = tabbedPanel(in: child, matching: predicate) { return panel }
        }
        if let header = element.container?.header, predicate(element, header) { return element }
        return nil
    }
}
