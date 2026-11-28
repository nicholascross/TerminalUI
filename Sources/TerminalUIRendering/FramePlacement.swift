import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

/// A child's assigned rectangle in its parent's content coordinates.
struct ChildPlacement {
    let node: LayoutNode
    let rect: MouseRect
}

struct ContentPlacement {
    var children: [ChildPlacement] = []
    var unplaced: [LayoutNode] = []
    var resize: StackResizeAllocation?
    var titleWidth: Int?
    var backdrop: ElementContainer.LayerPresentation.Backdrop?
}

struct ViewportPlacement {
    let content: MouseRect
    let offset: Int
    let limit: Int
    let reveal: RevealBounds?
}

/// Resolves placements on the reveal path before painting and reuses them when drawing.
final class FramePlacement {
    let measurement: LayoutMeasurer
    let metrics: TextMetrics
    let theme: Theme
    private let root: LayoutNode
    private let states: WidgetStateStore
    private let targetID: String?
    private var contentOnRevealPath: [ObjectIdentifier: ContentPlacement] = [:]
    private var viewportsOnRevealPath: [ObjectIdentifier: ViewportPlacement] = [:]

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
        metrics: TextMetrics, theme: Theme,
    ) {
        self.root = root
        self.states = states
        self.targetID = targetID
        self.measurement = measurement
        self.metrics = metrics
        self.theme = theme
    }

    func containsTarget(_ node: LayoutNode) -> Bool {
        targetID != nil && targetBranches.contains(ObjectIdentifier(node))
    }

    func content(_ layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize) -> ContentPlacement {
        contentOnRevealPath[ObjectIdentifier(node)] ?? placeContent(layout, of: node, size: size)
    }

    func viewport(
        _ viewport: ElementContainer.Viewport, layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize,
    ) -> ViewportPlacement {
        if let placed = viewportsOnRevealPath[ObjectIdentifier(node)] { return placed }
        let width = size.width - viewport.scrollbarWidth(for: size.width)
        let measuredHeight = measurement.measureContent(layout, in: node, width: width, theme: theme).1
        let height = min(4096, max(size.height, measuredHeight))
        let limit = max(0, height - size.height)
        let state = states[viewport.stateKey].viewport
        var offset = min(max(0, state.offset ?? 0), limit)
        if viewport.followsEnd, (state.offset ?? 0) >= (state.limit ?? 0) { offset = limit }
        let bounds: RevealBounds?
        if targetID != viewport.id, !states.manuallyScrolled.contains(viewport.stateKey), containsTarget(node) {
            let placed = content(layout, of: node, size: WidgetSize(width: width, height: height))
            contentOnRevealPath[ObjectIdentifier(node)] = placed
            bounds = reveal(in: placed)
            if let bounds { offset = bounds.revealedOffset(from: offset, height: size.height, limit: limit) }
        } else {
            bounds = nil
        }
        return ViewportPlacement(
            content: MouseRect(column: 0, row: 0, width: width, height: height), offset: offset, limit: limit,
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
        contentOnRevealPath[ObjectIdentifier(node)] = placed
        return reveal(in: placed)
    }

    private func placeContent(_ layout: ElementContainer.Layout, of node: LayoutNode, size: WidgetSize) -> ContentPlacement {
        let rect = MouseRect(column: 0, row: 0, width: size.width, height: size.height)
        switch layout {
        case .fill:
            return ContentPlacement(children: node.children.prefix(1).map { ChildPlacement(node: $0, rect: rect) })
        case let .frame(title):
            return placeFrame(node, title: title, size: size)
        case .custom, .stack:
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
        var result = ContentPlacement(resize: resize)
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

    private func placeFrame(_ node: LayoutNode, title: String, size: WidgetSize) -> ContentPlacement {
        var result = ContentPlacement()
        if let header = node.panelHeader, size.width > 2 {
            let available = size.width - 2
            let titleWidth = min(metrics.cellLength(title), max(0, available - header.element.panelTabLabelWidth - 3))
            let offset = titleWidth == 0 ? 0 : titleWidth + 3
            let width = measurement.measure(header, width: available - offset, theme: theme).0
            result.titleWidth = titleWidth
            result.children.append(ChildPlacement(node: header, rect: MouseRect(column: 1 + offset, row: 0, width: width, height: 1)))
        } else if let header = node.panelHeader {
            result.unplaced.append(header)
        }
        if let body = node.children.last {
            if size.width > 2, size.height > 2 {
                let rect = MouseRect(column: 1, row: 1, width: size.width - 2, height: size.height - 2)
                result.children.append(ChildPlacement(node: body, rect: rect))
            } else {
                result.unplaced.append(body)
            }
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
