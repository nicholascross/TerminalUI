import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

struct RenderEnvironment {
    let theme: Theme
    let focusedID: String?
}

/// Owns retained rendering and geometry lifetime; input services never receive this object.
final class FrameRenderer {
    private enum Repaint {
        case full, target(RepaintTarget), targets([RepaintTarget]), selection
    }

    private let states: WidgetStateStore
    private let tree: ElementTree
    private let measurement: LayoutMeasurer
    private let panelResizingEnabled: Bool
    private let backdropFaintEnabled: Bool
    private let statistics = RenderingStatistics()
    var renderingMetrics: RenderingMetrics { statistics.metrics }
    private var layoutRoot: LayoutNode?
    private var retainedCanvas: Canvas?
    private var pendingRepaint = Repaint.full
    private var visibilityTarget: String?
    private var preparedSurfaces: [ObjectIdentifier: PreparedSurface] = [:]
    private(set) var geometry: InputGeometry?
    var textLayoutCount: Int {
        states.resources.textLayouts.layoutCount
    }

    init(
        states: WidgetStateStore,
        tree: ElementTree,
        measurement: LayoutMeasurer,
        panelResizingEnabled: Bool = true,
        backdropFaintEnabled: Bool = true,
    ) {
        self.states = states
        self.tree = tree
        self.measurement = measurement
        self.panelResizingEnabled = panelResizingEnabled
        self.backdropFaintEnabled = backdropFaintEnabled
    }

    func invalidateGeometry() {
        discardInputGeometry()
        preparedSurfaces.removeAll()
    }

    private func discardInputGeometry() {
        geometry?.invalidate()
        geometry = nil
        if case .selection = pendingRepaint { pendingRepaint = .full }
    }

    func invalidateMeasurements() {
        layoutRoot?.invalidateMeasurements()
        invalidate()
    }

    func invalidateLayout(at node: LayoutNode? = nil) {
        layoutRoot?.invalidateLayout(at: node)
        invalidate()
    }

    func invalidate() {
        invalidateGeometry()
        retainedCanvas = nil
        pendingRepaint = .full
    }

    func repaint(_ target: RepaintTarget) {
        discardInputGeometry()
        switch target {
        case let .node(node): preparedSurfaces.removeValue(forKey: ObjectIdentifier(node))
        case .state: preparedSurfaces.removeAll()
        }
        switch pendingRepaint {
        case let .target(previous) where previous != target:
            pendingRepaint = .targets([previous, target])
        case var .targets(targets):
            if !targets.contains(target) {
                targets.append(target)
                pendingRepaint = .targets(targets)
            }
        default: pendingRepaint = .target(target)
        }
    }

    func repaintTextSelection() {
        switch pendingRepaint {
        case .target, .targets: break
        default: pendingRepaint = .selection
        }
    }

    func keepVisible(_ id: String) {
        visibilityTarget = id
        invalidate()
    }

    @discardableResult
    func updateTree(_ element: Element) -> LayoutNode {
        invalidate()
        if let layoutRoot {
            layoutRoot.update(element)
            return layoutRoot
        }
        let root = LayoutNode(element, statistics: statistics)
        layoutRoot = root
        return root
    }

    /// A placed leaf can resolve new local input geometry without moving other elements.
    /// Selectable cell maps are produced by composition, so that mode uses the usual frame path.
    func prepareMouseGeometry(size: WidgetSize, environment: RenderEnvironment) -> Bool {
        guard !states.resources.tracksSelectableText, let root = layoutRoot, let retainedCanvas,
              retainedCanvas.width == size.width, retainedCanvas.height == size.height else { return false }
        let targets: [RepaintTarget]
        switch pendingRepaint {
        case let .target(target): targets = [target]
        case let .targets(damage): targets = damage
        default: return false
        }
        let placement = framePlacement(root, environment: environment)
        var pending: [(LayoutNode, SurfaceElement, WidgetSize, Bool)] = []
        for target in targets {
            guard case let .node(node) = target, let bounds = node.mouse?.bounds,
                  case let .surface(surface) = node.element.kind else { return false }
            let revealsContent = placement.revealsContent(for: surface.stateKey)
            let prepared = preparedSurfaces[ObjectIdentifier(node)]
            if prepared?.size != bounds.size || prepared?.revealsContent != revealsContent {
                pending.append((node, surface, bounds.size, revealsContent))
            }
        }
        if !pending.isEmpty {
            UIEvaluationPhase.perform("placement") {
                for (node, surface, size, revealsContent) in pending {
                    let plan = placement.surface(surface, of: node, size: size)
                    node.mouse?.surface = plan.input
                    preparedSurfaces[ObjectIdentifier(node)] = PreparedSurface(size: size, revealsContent: revealsContent, plan: plan)
                }
            }
        }
        geometry = InputGeometry(root: root)
        return true
    }

    /// Paints without reconciling elements or invalidating measurements.
    func renderGrid(
        width: Int, height: Int, environment: RenderEnvironment, selection: (InputGeometry?) -> SelectableCell? = { _ in nil },
    ) -> CellGrid {
        statistics.metrics.frames += 1
        let theme = environment.theme
        let previous = retainedCanvas.flatMap { $0.width == width && $0.height == height ? $0 : nil }
        if case .selection = pendingRepaint, let previous, geometry != nil {
            pendingRepaint = .full
            return frame(from: previous, selection: selection(geometry), theme: theme)
        }
        let preparedSurfaces = preparedSurfaces
        invalidateGeometry()
        let repaintPath: [LayoutNode]?
        let additionalPaths: ArraySlice<[LayoutNode]>
        var canvas: Canvas
        if let previous, case let .target(target) = pendingRepaint, let path = layoutRoot?.repaintPath(to: target) {
            repaintPath = path
            additionalPaths = []
            canvas = previous
        } else if let previous, let layoutRoot, case let .targets(targets) = pendingRepaint,
                  let paths = repaintPaths(to: targets, in: layoutRoot), let first = paths.first {
            repaintPath = first
            additionalPaths = paths.dropFirst()
            canvas = previous
        } else {
            repaintPath = nil
            additionalPaths = []
            canvas = Canvas(width: width, height: height)
            canvas.fill(x: 0, y: 0, width: canvas.width, height: canvas.height, style: theme.normal)
        }
        if let layoutRoot {
            let placement = framePlacement(layoutRoot, environment: environment)
            placement.preparedSurfaces = preparedSurfaces
            let painter = FramePainter(
                tree: tree,
                placement: placement,
                panelResizingEnabled: panelResizingEnabled, backdropFaintEnabled: backdropFaintEnabled,
                statistics: statistics, environment: environment,
            )
            UIEvaluationPhase.perform("painting") {
                painter.paint(layoutRoot, canvas: &canvas, repaintPath: repaintPath?[...])
                for path in additionalPaths { painter.paint(layoutRoot, canvas: &canvas, repaintPath: path[...]) }
            }
        }
        visibilityTarget = nil
        pendingRepaint = .full
        retainedCanvas = canvas
        if width > 0, height > 0, let layoutRoot {
            geometry = InputGeometry(root: layoutRoot, selectableCells: canvas.selectableCells)
        }
        return frame(from: canvas, selection: selection(geometry), theme: theme)
    }

    private func repaintPaths(to targets: [RepaintTarget], in root: LayoutNode) -> [[LayoutNode]]? {
        var paths: [[LayoutNode]] = []
        for target in targets {
            guard let path = root.repaintPath(to: target) else { return nil }
            // A recomposed ancestor already includes damage in any of its descendants.
            if paths.contains(where: { path.starts(with: $0, by: { $0 === $1 }) }) { continue }
            paths.removeAll { $0.starts(with: path, by: { $0 === $1 }) }
            paths.append(path)
        }
        return paths
    }

    private func framePlacement(_ root: LayoutNode, environment: RenderEnvironment) -> FramePlacement {
        FramePlacement(root: root, states: states, targetID: visibilityTarget ?? environment.focusedID,
                       measurement: measurement, theme: environment.theme)
    }

    private func frame(from canvas: Canvas, selection: SelectableCell?, theme: Theme) -> CellGrid {
        if let selection {
            return canvas.grid.highlighting(selection, in: canvas.selectableCells, style: theme.selection)
        }
        return canvas.grid
    }
}
