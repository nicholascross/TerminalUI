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
    let plan: any ResolvedSurface
}

/// Resolves placements and reuses plans already needed for reveal or input.
final class FramePlacement {
    private let measurement: LayoutMeasurer
    private let theme: Theme
    private let root: LayoutNode
    private let states: WidgetStateStore
    private let targetID: String?
    private var viewportsOnRevealPath: [ObjectIdentifier: ViewportPlacement] = [:]
    var preparedSurfaces: [ObjectIdentifier: PreparedSurface] = [:]

    private lazy var targetBranches: Set<ObjectIdentifier> = {
        guard let targetID else { return [] }
        var branches = Set<ObjectIdentifier>()
        func visit(_ node: LayoutNode) -> Bool {
            guard node.element.isVisible else { return false }
            var found = node.element.visibilityID == targetID || node.element.controlID == targetID
            for child in node.children where visit(child) { found = true }
            if found { branches.insert(ObjectIdentifier(node)) }
            return found
        }
        _ = visit(root)
        return branches
    }()

    init(
        root: LayoutNode, states: WidgetStateStore, targetID: String?, measurement: LayoutMeasurer,
        theme: Theme,
    ) {
        self.root = root
        self.states = states
        self.targetID = targetID
        self.measurement = measurement
        self.theme = theme
    }

    func containsTarget(_ node: LayoutNode) -> Bool {
        targetID != nil && targetBranches.contains(ObjectIdentifier(node))
    }

    func content(_ layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize) -> ContentPlacement {
        if let retained = node.placement(at: size) { return retained }
        let resolved = placeContent(layout, of: node, size: size)
        node.remember(resolved, at: size)
        return resolved
    }

    /// Clipped branches with conditional layouts still establish their logical children.
    /// Resolve only the allocations needed to reach those layouts.
    func resolveParticipation(in node: LayoutNode, size: WidgetSize) {
        guard node.requiresParticipationPlacement, size.width > 0, size.height > 0 else { return }
        let layout = node.element.container?.layout ?? .fill
        let contentSize = node.element.viewport.map { viewport($0, layout: layout, of: node, size: size).content.size } ?? size
        let placed = content(layout, of: node, size: contentSize)
        for child in placed.children where child.node.requiresParticipationPlacement {
            resolveParticipation(in: child.node, size: child.rect.inset(by: child.node.element.insets).size)
        }
    }

    func surface(_ surface: SurfaceElement, of node: LayoutNode, size: WidgetSize) -> any ResolvedSurface {
        let key = surface.stateKey
        let revealsContent = self.revealsContent(for: key)
        if let prepared = preparedSurfaces[ObjectIdentifier(node)], prepared.size == size, prepared.revealsContent == revealsContent {
            return prepared.plan
        }
        var state = key.map { states[$0].surface } ?? SurfaceState()
        let context = SurfacePlacementContext(size: size, theme: theme, resources: states.resources,
                                              tracksTextSource: tracksTextSource(for: node.element), revealsContent: revealsContent)
        let placed = surface.content.place(in: context, state: &state, memo: &node.surfaceMemo)
        if let key {
            if let viewport = placed.viewport { state.viewport.accept(viewport) }
            states[key].surface = state
        }
        return placed
    }

    func revealsContent(for key: WidgetStateKey?) -> Bool {
        key.map { !states.manuallyScrolled.contains($0) } ?? true
    }

    func tracksTextSource(for element: Element) -> Bool {
        states.resources.tracksSelectableText && element.isTextSelectable
    }

    func rememberViewport(_ placed: ViewportPlacement, for viewport: ElementContainer.Viewport) {
        states[viewport.stateKey].viewport.accept(placed.scroll)
    }

    func viewport(
        _ viewport: ElementContainer.Viewport, layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize,
    ) -> ViewportPlacement {
        if let placed = viewportsOnRevealPath[ObjectIdentifier(node)] { return placed }
        let width = size.width - viewport.gutterWidth(for: size.width)
        let measuredHeight = measurement.measureContent(layout, in: node, width: width, theme: theme).1
        let height = min(4096, max(size.height, measuredHeight))
        let limit = max(0, height - size.height)
        let state = states[viewport.stateKey].viewport
        var offset = min(max(0, state.offset), limit)
        if viewport.followsEnd, state.offset >= (state.resolved?.limit ?? 0) { offset = limit }
        let bounds: RevealBounds?
        if targetID != viewport.id, !states.manuallyScrolled.contains(viewport.stateKey), containsTarget(node) {
            let placed = content(layout, of: node, size: WidgetSize(width: width, height: height))
            bounds = reveal(in: placed)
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

    private func reveal(in placement: ContentPlacement) -> RevealBounds? {
        for child in placement.children.reversed() where containsTarget(child.node) {
            if let bounds = reveal(child.node, in: child.rect) { return bounds }
        }
        return nil
    }

    private func reveal(_ node: LayoutNode, in rect: MouseRect) -> RevealBounds? {
        let element = node.element
        let bounds = rect.inset(by: element.insets)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let descendant: RevealBounds?
        if let container = element.container {
            if let viewport = container.viewport {
                let placed = self.viewport(viewport, layout: container.layout, of: node, size: bounds.size)
                viewportsOnRevealPath[ObjectIdentifier(node)] = placed
                descendant = placed.reveal
            } else {
                descendant = revealContent(container.layout, of: node, size: bounds.size)
            }
        } else if element.isComponentBoundary {
            descendant = revealContent(.fill, of: node, size: bounds.size)
        } else {
            descendant = nil
        }
        if let descendant { return RevealBounds(row: bounds.row + descendant.row, height: descendant.height) }
        if element.visibilityID == targetID || element.controlID == targetID {
            return RevealBounds(row: bounds.row, height: bounds.height)
        }
        return nil
    }

    private func revealContent(_ layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize) -> RevealBounds? {
        let placed = content(layout, of: node, size: size)
        return reveal(in: placed)
    }

    private func placeContent(_ layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize) -> ContentPlacement {
        let rect = MouseRect(column: 0, row: 0, width: size.width, height: size.height)
        switch layout {
        case .fill:
            return ContentPlacement(children: node.children.prefix(1).map { ChildPlacement(node: $0, rect: rect) })
        case .custom:
            guard let strategy = measurement.childLayout(layout, of: node, theme: theme) else { return ContentPlacement() }
            let plan = strategy.place(in: size)
            return place(plan.placements, children: strategy.children, size: size, resize: plan.resize)
        case .overlay:
            let base = ChildPlacement(node: node.children[0], rect: rect)
            let top = node.children[1]
            guard let presentation = top.element.layerPresentation else {
                return ContentPlacement(children: [base, ChildPlacement(node: top, rect: rect)])
            }
            let desired = presentation.fit(size, { width in
                let measured = measurement.measure(top, width: width, theme: theme)
                return WidgetSize(width: measured.0, height: measured.1)
            }, { proposal in
                measurement.measure(top, proposal: proposal, theme: theme)
            })
            let width = min(size.width, desired.width), height = min(size.height, desired.height)
            let layer = MouseRect(column: Alignment.offset(presentation.horizontal, in: size.width - width),
                                  row: Alignment.offset(presentation.vertical, in: size.height - height),
                                  width: width, height: height)
            return ContentPlacement(children: [base, ChildPlacement(node: top, rect: layer)], backdrop: presentation.backdrop)
        }
    }

    private func place(
        _ placements: [LayoutPlacement], children: [LayoutNode], size: WidgetSize, resize: StackResizeAllocation?,
    ) -> ContentPlacement {
        var result = ContentPlacement(resize: resize, resizeChildren: resize == nil ? [] : children)
        var placed = Set<Int>()
        for placement in placements where children.indices.contains(placement.index) && placed.insert(placement.index).inserted {
            let left = min(size.width, placement.x), top = min(size.height, placement.y)
            let rect = MouseRect(column: left, row: top, width: min(size.width - left, placement.size.width),
                                 height: min(size.height - top, placement.size.height))
            result.children.append(ChildPlacement(node: children[placement.index], rect: rect))
        }
        if placed.count != children.count {
            result.unplaced = children.enumerated().compactMap { placed.contains($0.offset) ? nil : $0.element }
        }
        return result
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
