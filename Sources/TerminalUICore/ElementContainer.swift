/// Describes how an element hosts real children. Placement and input scope are independent.
package struct ElementContainer {
    package enum Layout {
        /// Fills the assigned content rectangle with the first child.
        case fill
        case stack(axis: StackLayout.Axis, spacing: Int)
        case custom(any ElementLayout)
        case frame(title: String)
        case overlay
    }

    package enum ChildInput {
        case all
        case topmost
    }

    /// How this content is fitted and composited when used as an overlay layer.
    package struct LayerPresentation {
        package enum Backdrop { case dimmed }

        package let horizontal: Alignment
        package let vertical: Alignment
        package let backdrop: Backdrop?
        /// Receives the available size, intrinsic measurement at a width and proposal-based measurement.
        package let fit: (WidgetSize, (Int) -> WidgetSize, (LayoutProposal) -> WidgetSize) -> WidgetSize
    }

    package struct Viewport {
        package var id: String
        package let followsEnd: Bool
        package let showsScrollbar: Bool
        package var stateKey: WidgetStateKey { WidgetStateKey(.scroll, id) }

        package func scrollbarWidth(for width: Int?) -> Int {
            showsScrollbar && (width ?? 2) > 1 ? 1 : 0
        }
    }

    package var layout: Layout
    package var children: [Element]
    package var modalID: String?
    package var childInput: ChildInput = .all
    package var decoration: (any CustomWidget)?
    /// Restricts the visible area of the content placed by the layout.
    package var viewport: Viewport?
    package var layerPresentation: LayerPresentation?

    package init(layout: Layout, children: [Element], modalID: String? = nil, childInput: ChildInput = .all,
                 decoration: (any CustomWidget)? = nil, viewport: Viewport? = nil, layerPresentation: LayerPresentation? = nil) {
        self.layout = layout
        self.children = children
        self.modalID = modalID
        self.childInput = childInput
        self.decoration = decoration
        self.viewport = viewport
        self.layerPresentation = layerPresentation
    }

    package var frameTitle: String? {
        if case let .frame(title) = layout { return title }
        return nil
    }

    package var header: Element? {
        guard frameTitle != nil, children.count > 1 else { return nil }
        return children.first
    }

    package var repaintAsUnit: Bool {
        switch layout {
        case .overlay: return true
        default: return viewport != nil || decoration != nil
        }
    }
}
