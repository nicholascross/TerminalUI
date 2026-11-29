package struct ElementTreeRole: OptionSet {
    package let rawValue: UInt8
    package init(rawValue: UInt8) { self.rawValue = rawValue }

    package static let navigation = Self(rawValue: 1 << 0)
    package static let reveal = Self(rawValue: 1 << 1)
    package static let selection = Self(rawValue: 1 << 2)
    package static let state = Self(rawValue: 1 << 3)
    package static let component = Self(rawValue: 1 << 4)
}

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

    /// Sparse declaration slots for queries whose results cannot come from passive leaves.
    func childIndices(for roles: ElementTreeRole, inputOnly: Bool = false) -> [Int] {
        switch kind {
        case let .container(container):
            if inputOnly && onlyTopmostChildReceivesInput {
                guard let last = container.children.last, !last.treeRoles.isDisjoint(with: roles) else { return [] }
                return [container.children.count - 1]
            }
            return container.childIndices(for: roles)
        case let .boundary(_, child): return child.treeRoles.isDisjoint(with: roles) ? [] : [0]
        default: return []
        }
    }

    /// Component slots must survive hidden ancestors. Other roles follow declaration visibility.
    var treeRoles: ElementTreeRole {
        var roles: ElementTreeRole
        switch kind {
        case let .container(container): roles = container.childRoles
        case .boundary: roles = .component
        default: roles = []
        }
        if isVisible {
            if !roles.contains(.navigation),
               controlID != nil || modalID != nil || !scopeKeyActions.isEmpty || focusDelegation != nil { roles.insert(.navigation) }
            if controlID != nil || visibilityID != nil { roles.insert(.reveal) }
            if isTextSelectable { roles.insert(.selection) }
            if stateKey != nil || layoutResize != nil { roles.insert(.state) }
        } else {
            return roles.intersection(.component)
        }
        if case let .boundary(_, child) = kind { roles.formUnion(child.treeRoles) }
        return roles
    }

    var focusDelegation: ElementContainer.FocusDelegation? { container?.focusDelegation }

    var focusDelegate: Element? {
        guard let delegation = focusDelegation, inputChildren.indices.contains(delegation.childIndex) else { return nil }
        return children[delegation.childIndex]
    }

    var textSource: (any SelectableTextSource)? {
        if case let .surface(surface) = kind { return surface.content.value(as: (any SelectableTextSource).self) }
        return nil
    }

    var controlID: String? {
        switch kind {
        case let .surface(surface): surface.id
        case let .container(container): container.viewport?.id
        default: nil
        }
    }

    var focusableControlID: String? {
        guard allowsFocus else { return nil }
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
