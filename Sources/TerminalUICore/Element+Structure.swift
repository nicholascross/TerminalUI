package extension Element {
    var container: ElementContainer? {
        if case let .container(container) = kind { return container }
        return nil
    }

    var modalID: String? { container?.modalID }
    var viewport: ElementContainer.Viewport? { container?.viewport }
    var layerPresentation: ElementContainer.LayerPresentation? {
        if case let .boundary(_, child) = kind { return child.layerPresentation }
        return container?.layerPresentation
    }
    var onlyTopmostChildReceivesInput: Bool { container?.childInput == .topmost }
    var isComponentBoundary: Bool {
        if case .boundary = kind { return true }
        return false
    }

    var viewportID: String? {
        switch kind {
        case let .field(id, _, _, _), let .list(id, _, _), let .table(id, _, _, _, _): id
        case let .container(container): container.viewport?.id
        default: nil
        }
    }

    var children: [Element] {
        switch kind {
        case let .container(container): container.children
        case let .boundary(_, child): [child]
        default: []
        }
    }

    var inputChildren: ArraySlice<Element> {
        onlyTopmostChildReceivesInput ? children.suffix(1) : children[...]
    }

    var textSource: TextContent? {
        if case let .text(source) = kind { return source }
        return nil
    }

    var controlID: String? {
        switch kind {
        case let .button(_, id), let .field(id, _, _, _), let .list(id, _, _), let .table(id, _, _, _, _): id
        case let .container(container): container.viewport?.id
        case let .custom(widget): widget.id
        default: nil
        }
    }

    var focusableControlID: String? {
        guard allowsFocus else { return nil }
        if case let .custom(widget) = kind, !widget.isFocusable { return nil }
        return controlID
    }

    var stateKey: WidgetStateKey? {
        if let panelResize { return panelResize.stateKey }
        switch kind {
        case let .field(id, _, _, multiline): return WidgetStateKey(field: id, multiline: multiline)
        case let .list(id, _, _): return WidgetStateKey(.list, id)
        case let .table(id, _, _, _, _): return WidgetStateKey(.table, id)
        case let .container(container): return container.viewport?.stateKey
        default: return nil
        }
    }
}
