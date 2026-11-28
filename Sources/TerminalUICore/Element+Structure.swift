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

    var scrollStateKey: WidgetStateKey? {
        switch kind {
        case let .surface(surface) where surface.scrollable: surface.stateKey
        case let .container(container): container.viewport?.stateKey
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

    var focusDelegation: ElementContainer.FocusDelegation? { container?.focusDelegation }

    var focusDelegate: Element? {
        guard let delegation = focusDelegation, inputChildren.indices.contains(delegation.childIndex) else { return nil }
        return children[delegation.childIndex]
    }

    var textSource: (any SelectableTextSource)? {
        if case let .surface(surface) = kind { return surface.content as? any SelectableTextSource }
        return nil
    }

    var controlID: String? {
        switch kind {
        case let .surface(surface): surface.id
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
        switch kind {
        case let .surface(surface): return surface.stateKey
        case let .container(container): return container.viewport?.stateKey
        default: return nil
        }
    }
}
