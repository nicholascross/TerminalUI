/// Describes how an element hosts real children. Placement and input scope are independent.
package struct ElementContainer {
    /// Identifies a copied declaration when a caller supplies a root separately from its frame.
    package final class DeclarationIdentity {}

    package enum Layout {
        /// Fills the assigned content rectangle with the first child.
        case fill
        case custom(any ElementLayout)
        case overlay
    }

    package enum ChildInput {
        case all
        case topmost
    }

    /// A child that can represent this group and handle keys its peers leave unhandled.
    package struct FocusDelegation {
        package let childIndex: Int
        package let fallbackKeys: [KeyEvent]
        package let requestsFocusOnPress: Bool
        package let requestsFocusAfter: (UIAction, String) -> Bool

        package init(childIndex: Int, fallbackKeys: [KeyEvent], requestsFocusOnPress: Bool,
                     requestsFocusAfter: @escaping (UIAction, String) -> Bool) {
            self.childIndex = childIndex
            self.fallbackKeys = fallbackKeys
            self.requestsFocusOnPress = requestsFocusOnPress
            self.requestsFocusAfter = requestsFocusAfter
        }
    }

    /// How this content is fitted and composited when used as an overlay layer.
    package final class LayerPresentation {
        /// Applies an effect between the base and top layers. The last argument permits terminal faint styling.
        package typealias Backdrop = (inout Canvas, MouseRect, Bool) -> Void

        package let horizontal: Alignment
        package let vertical: Alignment
        package let backdrop: Backdrop?
        /// Receives the available size, intrinsic measurement at a width and proposal-based measurement.
        package let fit: (WidgetSize, (Int) -> WidgetSize, (LayoutProposal) -> WidgetSize) -> WidgetSize

        package init(horizontal: Alignment, vertical: Alignment, backdrop: Backdrop?,
                     fit: @escaping (WidgetSize, (Int) -> WidgetSize, (LayoutProposal) -> WidgetSize) -> WidgetSize) {
            self.horizontal = horizontal
            self.vertical = vertical
            self.backdrop = backdrop
            self.fit = fit
        }
    }

    package struct Viewport {
        package var id: String
        package let followsEnd: Bool
        package let decoration: ViewportDecoration?

        package init(id: String, followsEnd: Bool, decoration: ViewportDecoration? = nil) {
            self.id = id
            self.followsEnd = followsEnd
            self.decoration = decoration
        }

        package var stateKey: WidgetStateKey { WidgetStateKey(.scroll, id) }

        package func gutterWidth(for width: Int?) -> Int {
            let reserved = decoration?.width ?? 0
            return width.map { $0 > reserved ? reserved : 0 } ?? reserved
        }
    }

    /// Reserves a trailing gutter and draws into it using the resolved viewport.
    package struct ViewportDecoration {
        package let width: Int
        package let draw: (ResolvedViewport, ElementPaintContext, inout Canvas) -> Void

        package init(width: Int, draw: @escaping (ResolvedViewport, ElementPaintContext, inout Canvas) -> Void) {
            self.width = max(0, min(4095, width))
            self.draw = draw
        }
    }

    package var layout: Layout
    package let declarationIdentity = DeclarationIdentity()
    package var children: [Element] {
        didSet { indexChildren() }
    }
    private var indexedChildren: [(index: Int, roles: ElementTreeRole)] = []
    var childRoles: ElementTreeRole = []
    package var modalID: String?
    package var focusDelegation: FocusDelegation?
    package var childInput: ChildInput = .all
    package var decoration: ContainerDecoration?
    package var focusesDescendantOnPress = false
    /// Minimum space added by the container's drawing beyond its children.
    package var decorationInsets: Insets?
    /// Restricts the visible area of the content placed by the layout.
    package var viewport: Viewport?
    package var layerPresentation: LayerPresentation?

    package init(layout: Layout, children: [Element], modalID: String? = nil, childInput: ChildInput = .all,
                 decoration: ContainerDecoration? = nil, viewport: Viewport? = nil, layerPresentation: LayerPresentation? = nil,
                 focusDelegation: FocusDelegation? = nil) {
        self.layout = layout
        self.children = children
        self.modalID = modalID
        self.childInput = childInput
        self.focusDelegation = focusDelegation
        self.decoration = decoration
        self.viewport = viewport
        self.layerPresentation = layerPresentation
        indexChildren()
    }

    private mutating func indexChildren() {
        indexedChildren = []
        childRoles = []
        for (index, child) in children.enumerated() {
            let roles = child.treeRoles
            if !roles.isEmpty {
                indexedChildren.append((index, roles))
                childRoles.formUnion(roles)
            }
        }
    }

    func childIndices(for roles: ElementTreeRole) -> [Int] {
        guard !childRoles.isDisjoint(with: roles) else { return [] }
        return indexedChildren.compactMap { $0.roles.isDisjoint(with: roles) ? nil : $0.index }
    }

    package var repaintAsUnit: Bool {
        switch layout {
        case .overlay: return true
        default: return viewport != nil || decoration?.repaintAsUnit == true
        }
    }
}
