import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

struct ViewportPlacement {
    let content: MouseRect
    let scroll: ResolvedViewport
    let reveal: RevealBounds?
}

struct PreparedSurface {
    let size: WidgetSize
    let revealsContent: Bool
    let plan: ResolvedSurface
}

/// Reveal can require specific branches outside the spatial query.
struct VisibilityBranches {
    private(set) var nodes: Set<ObjectIdentifier> = []
    private(set) var children: [ObjectIdentifier: [LayoutNode]] = [:]

    init(root: LayoutNode, target: String) {
        func visit(_ node: LayoutNode) -> Bool {
            guard node.element.isVisible else { return false }
            let branches = node.element.childIndices(for: .reveal).compactMap { index in
                let child = node.children[index]
                return visit(child) ? child : nil
            }
            let found = !branches.isEmpty || node.element.visibilityID == target || node.element.controlID == target
            if found { nodes.insert(ObjectIdentifier(node)) }
            if !branches.isEmpty { children[ObjectIdentifier(node)] = branches }
            return found
        }
        _ = visit(root)
    }
}

/// Resolves placements and reuses plans already needed for reveal or input.
final class FramePlacement {
    private let measurement: LayoutMeasurer
    private let theme: Theme
    private let root: LayoutNode
    private let states: WidgetStateStore
    private let targetID: String?
    private let targetBranches: VisibilityBranches?
    private var viewportsOnRevealPath: [ObjectIdentifier: ViewportPlacement] = [:]
    var preparedSurfaces: [ObjectIdentifier: PreparedSurface] = [:]

    init(
        root: LayoutNode, states: WidgetStateStore, targetID: String?, measurement: LayoutMeasurer,
        theme: Theme, targetBranches: VisibilityBranches? = nil,
    ) {
        self.root = root
        self.states = states
        self.targetID = targetID
        self.targetBranches = targetBranches
        self.measurement = measurement
        self.theme = theme
    }

    func containsTarget(_ node: LayoutNode) -> Bool {
        targetBranches?.nodes.contains(ObjectIdentifier(node)) == true
    }

    func targetChildren(of node: LayoutNode) -> [LayoutNode] {
        targetBranches?.children[ObjectIdentifier(node)] ?? []
    }

    func content(of node: LayoutNode, size: WidgetSize) -> ContentPlacement {
        measurement.placeContent(in: node, size: size, theme: theme)
    }

    /// Establish navigation participation without resolving leaf input or drawing.
    func resolveParticipation(size: WidgetSize) {
        let bounds = MouseRect(column: 0, row: 0, width: size.width, height: size.height)
        root.resolveParticipation(at: bounds.inset(by: root.element.insets).size) { node, size in
            let layout = node.element.container?.layout ?? .fill
            let allocation = node.element.viewport.map { viewportSize($0, layout: layout, of: node, size: size) } ?? size
            return content(of: node, size: allocation)
        }
    }

    func surface(_ surface: SurfaceElement, of node: LayoutNode, size: WidgetSize) -> ResolvedSurface {
        let key = surface.stateKey
        let revealsContent = self.revealsContent(for: key)
        if let prepared = preparedSurfaces[ObjectIdentifier(node)], prepared.size == size, prepared.revealsContent == revealsContent {
            return prepared.plan
        }
        let context = SurfacePlacementContext(size: size, theme: theme, resources: states.resources,
                                              tracksTextSource: tracksTextSource(for: node.element), revealsContent: revealsContent)
        return states.place(surface, in: context)
    }

    func revealsContent(for key: WidgetStateKey?) -> Bool {
        key.map(states.revealsContent(in:)) ?? true
    }

    func tracksTextSource(for element: Element) -> Bool {
        states.resources.tracksSelectableText && element.isTextSelectable
    }

    func rememberViewport(_ placed: ViewportPlacement, for viewport: ElementContainer.Viewport) {
        states.acceptViewport(placed.scroll, for: viewport.stateKey)
    }

    func viewport(
        _ viewport: ElementContainer.Viewport, layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize,
    ) -> ViewportPlacement {
        if let placed = viewportsOnRevealPath[ObjectIdentifier(node)] { return placed }
        let contentSize = viewportSize(viewport, layout: layout, of: node, size: size)
        let width = contentSize.width, height = contentSize.height
        let limit = max(0, height - size.height)
        let state = states.viewport(for: viewport.stateKey)
        var offset = min(max(0, state.offset), limit)
        if viewport.followsEnd, state.offset >= (state.resolved?.limit ?? 0) { offset = limit }
        let bounds: RevealBounds?
        if targetID != viewport.id, states.revealsContent(in: viewport.stateKey), containsTarget(node) {
            let placed = content(of: node, size: WidgetSize(width: width, height: height))
            bounds = reveal(in: placed, of: node)
            if let bounds { offset = bounds.revealedOffset(from: offset, height: size.height, limit: limit) }
        } else {
            bounds = nil
        }
        return ViewportPlacement(
            content: MouseRect(column: 0, row: 0, width: width, height: height),
            scroll: ResolvedViewport(offset: offset, limit: limit, pageSize: size.height),
            reveal: bounds.map { RevealBounds(row: $0.row - offset, height: min($0.height, size.height)) },
        )
    }

    private func viewportSize(
        _ viewport: ElementContainer.Viewport, layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize,
    ) -> WidgetSize {
        let width = size.width - viewport.gutterWidth(for: size.width)
        let height = measurement.measureContent(layout, in: node, width: width, theme: theme).1
        return WidgetSize(width: width, height: min(4096, max(size.height, height)))
    }

    private func reveal(in placement: ContentPlacement, of node: LayoutNode) -> RevealBounds? {
        for ordinal in targetChildren(of: node).compactMap(placement.ordinal(of:)).sorted(by: >) {
            let child = placement.children[ordinal]
            if let bounds = reveal(child.node, in: child.rect) { return bounds }
        }
        return nil
    }

    private func reveal(_ node: LayoutNode, in rect: MouseRect) -> RevealBounds? {
        let element = node.element
        let bounds = rect.inset(by: element.insets)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let descendant: RevealBounds?
        if let container = element.container, let viewport = container.viewport {
            let placed = self.viewport(viewport, layout: container.layout, of: node, size: bounds.size)
            viewportsOnRevealPath[ObjectIdentifier(node)] = placed
            descendant = placed.reveal
        } else if element.container != nil || element.isComponentBoundary {
            descendant = reveal(in: content(of: node, size: bounds.size), of: node)
        } else {
            descendant = nil
        }
        if let descendant { return RevealBounds(row: bounds.row + descendant.row, height: descendant.height) }
        if element.visibilityID == targetID || element.controlID == targetID {
            return RevealBounds(row: bounds.row, height: bounds.height)
        }
        return nil
    }
}

/// A reveal target in the current canvas's coordinate space.
struct RevealBounds {
    let row: Int
    let height: Int

    func revealedOffset(from offset: Int, height viewportHeight: Int, limit: Int) -> Int {
        var proposed = min(offset, row)
        if row + height > proposed + viewportHeight {
            proposed = min(row, row + height - viewportHeight)
        }
        return min(max(0, proposed), limit)
    }
}
