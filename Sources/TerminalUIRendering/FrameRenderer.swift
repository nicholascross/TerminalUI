import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

struct RenderEnvironment {
    let theme: Theme
    let focusedID: String?
    var capturedPath: Set<ObjectIdentifier>?
}

/// Owns the live scene and the lifetime of its published input geometry.
final class FrameRenderer {
    private enum Repaint {
        case full, target(RepaintTarget), targets([RepaintTarget]), selection
    }

    let states: WidgetStateStore
    let tree: ElementTree
    private let measurement: LayoutMeasurer
    private let pointerMotionEnabled: Bool
    private let backdropFaintEnabled: Bool
    private let statistics = RenderingStatistics()
    var renderingMetrics: RenderingMetrics { statistics.metrics }
    private var layoutRoot: LayoutNode?
    private var retainedCanvas: Canvas?
    private var pendingRepaint = Repaint.full
    private(set) var hasLayoutDamage = false
    private var visibilityTarget: String?
    private var preparedSurfaces: [ObjectIdentifier: PreparedSurface] = [:]
    private var resolvedNavigation: Element?
    private var resolvedNavigationRevision: Int?
    private var checkedNavigationRevision = 0
    private var participationSize: WidgetSize?
    private(set) var geometry: FramePointerScene?
    weak var capturedSurface: FrameSurfaceCapture?
    var textSelection: SelectableCell?
    var sceneRoot: LayoutNode? { layoutRoot }
    var textLayoutCount: Int {
        states.resources.textLayouts.layoutCount
    }

    func navigationRoot(for declaration: Element) -> Element {
        if let size = participationSize {
            let rect = MouseRect(column: 0, row: 0, width: size.width, height: size.height).inset(by: declaration.insets)
            if rect.width == 0 || rect.height == 0 {
                var hidden = declaration
                hidden.isVisible = false
                return hidden
            }
        }
        return navigationProjection(of: declaration) ?? declaration
    }

    func prepareParticipation(size: WidgetSize, theme: Theme) -> Element? {
        guard participationSize != size, let root = layoutRoot else { return nil }
        UIEvaluationPhase.perform("placement") {
            FramePlacement(root: root, states: states, targetID: nil, measurement: measurement, theme: theme)
                .resolveParticipation(size: size)
        }
        participationSize = size
        return navigationRoot(for: root.element)
    }

    func changedNavigationAfterPlacement() -> Element? {
        let revision = statistics.placementOmissionRevision
        guard revision != checkedNavigationRevision, let geometry else { return nil }
        checkedNavigationRevision = revision
        return geometry.navigation
    }

    private func navigationProjection(of declaration: Element) -> Element? {
        layoutRoot?.navigationProjection(of: declaration)
    }

    private func resolvedNavigationProjection(in root: LayoutNode) -> Element? {
        let revision = statistics.placementOmissionRevision
        if resolvedNavigationRevision != revision {
            resolvedNavigation = navigationProjection(of: root.element)
            resolvedNavigationRevision = revision
        }
        return resolvedNavigation
    }

    init(
        states: WidgetStateStore,
        tree: ElementTree,
        measurement: LayoutMeasurer,
        pointerMotionEnabled: Bool = true,
        backdropFaintEnabled: Bool = true,
    ) {
        self.states = states
        self.tree = tree
        self.measurement = measurement
        self.pointerMotionEnabled = pointerMotionEnabled
        self.backdropFaintEnabled = backdropFaintEnabled
    }

    func invalidateGeometry() {
        discardInputGeometry()
        preparedSurfaces.removeAll()
    }

    private func discardInputGeometry() {
        geometry = nil
        if case .selection = pendingRepaint { pendingRepaint = .full }
    }

    func invalidateMeasurements() {
        participationSize = nil
        layoutRoot?.invalidateMeasurements()
        invalidate()
    }

    func invalidateLayout(at node: LayoutNode? = nil) {
        participationSize = nil
        guard let node, layoutRoot?.invalidateLayout(at: node) == true else {
            layoutRoot?.invalidateLayout()
            invalidate()
            return
        }
        repaintAfterLayoutChange(at: node)
    }

    func applyResize(_ allocation: StackResizeAllocation?, to node: LayoutNode, preferred: (WidgetStateKey, Int)? = nil) -> Bool {
        guard layoutRoot?.applyResize(allocation, to: node) == true else { return false }
        if let (key, size) = preferred { states.rememberLayoutSize(size, for: key) }
        repaintAfterLayoutChange(at: node)
        return true
    }

    private func repaintAfterLayoutChange(at node: LayoutNode) {
        participationSize = nil
        hasLayoutDamage = true
        repaint(.node(node))
    }

    func invalidateLayout(for target: RepaintTarget) {
        switch target {
        case let .node(node): invalidateLayout(at: node)
        case let .state(key): invalidateLayout(at: layoutRoot?.node(with: key))
        }
    }

    func invalidate() {
        invalidateGeometry()
        retainedCanvas = nil
        pendingRepaint = .full
        hasLayoutDamage = false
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
        participationSize = nil
        invalidate()
        resolvedNavigationRevision = nil
        resolvedNavigation = nil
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
        guard !hasLayoutDamage, !states.resources.tracksSelectableText, let root = layoutRoot, let retainedCanvas,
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
                    node.publishSurfaceInput(plan.input)
                    preparedSurfaces[ObjectIdentifier(node)] = PreparedSurface(size: size, revealsContent: revealsContent, plan: plan)
                }
            }
        }
        geometry = FramePointerScene(root: root, navigation: resolvedNavigationProjection(in: root) ?? root.element, renderer: self)
        return true
    }

    /// Paints without reconciling elements or invalidating measurements.
    func renderGrid(
        width: Int, height: Int, environment: RenderEnvironment, onResolved: () -> Void = {},
    ) -> CellGrid {
        statistics.metrics.frames += 1
        var environment = environment
        environment.capturedPath = capturedSurface?.retainedPath
        let theme = environment.theme
        let previous = retainedCanvas.flatMap { $0.width == width && $0.height == height ? $0 : nil }
        if case .selection = pendingRepaint, let previous, geometry != nil {
            pendingRepaint = .full
            onResolved()
            return frame(from: previous, selection: textSelection, theme: theme)
        }
        // Move the retained canvas into composition. Published grids still share
        // storage safely, and the renderer itself no longer forces a copy.
        retainedCanvas = nil
        let preparedSurfaces = preparedSurfaces
        invalidateGeometry()
        let placement = layoutRoot.map { framePlacement($0, environment: environment) }
        let repaintPaths: [[LayoutNode]]
        var canvas: Canvas
        if let previous = consume previous, let layoutRoot,
           let paths = pathsForPendingRepaint(in: layoutRoot, theme: theme) {
            repaintPaths = paths
            canvas = previous
        } else {
            repaintPaths = []
            canvas = Canvas(width: width, height: height)
            canvas.fill(x: 0, y: 0, width: canvas.width, height: canvas.height, style: theme.normal)
        }
        if let layoutRoot, let placement {
            placement.preparedSurfaces = preparedSurfaces
            let painter = FramePainter(
                tree: tree,
                placement: placement,
                pointerMotionEnabled: pointerMotionEnabled, backdropFaintEnabled: backdropFaintEnabled,
                statistics: statistics, environment: environment,
            )
            UIEvaluationPhase.perform("painting") {
                if repaintPaths.isEmpty {
                    painter.paint(layoutRoot, canvas: &canvas, repaintPath: nil)
                } else {
                    for path in repaintPaths {
                        painter.paint(layoutRoot, canvas: &canvas, repaintPath: path[...], restoringAllocation: hasLayoutDamage)
                    }
                }
            }
        }
        visibilityTarget = nil
        pendingRepaint = .full
        hasLayoutDamage = false
        retainedCanvas = canvas
        if width > 0, height > 0, let layoutRoot {
            geometry = FramePointerScene(root: layoutRoot, navigation: resolvedNavigationProjection(in: layoutRoot) ?? layoutRoot.element,
                                         cells: canvas.selectableCells, renderer: self)
        }
        onResolved()
        return frame(from: canvas, selection: textSelection, theme: theme)
    }

    private func pathsForPendingRepaint(in root: LayoutNode, theme: Theme) -> [[LayoutNode]]? {
        let targets: [RepaintTarget]
        switch pendingRepaint {
        case let .target(target):
            return root.repaintPath(to: target).map { [checkingAllocation(for: $0, theme: theme)] }
        case let .targets(damage): targets = damage
        default: return nil
        }
        var paths: [[LayoutNode]] = []
        for target in targets {
            guard var path = root.repaintPath(to: target) else { return nil }
            if paths.contains(where: { path.starts(with: $0, by: { $0 === $1 }) }) { continue }
            path = checkingAllocation(for: path, theme: theme)
            // A recomposed ancestor already includes damage in any of its descendants.
            paths.removeAll { $0.starts(with: path, by: { $0 === $1 }) }
            paths.append(path)
        }
        return paths
    }

    private func checkingAllocation(for path: [LayoutNode], theme: Theme) -> [LayoutNode] {
        guard hasLayoutDamage, path.count > 1 else { return path }
        return UIEvaluationPhase.perform("placement") { pathWithStableAncestors(path, theme: theme) }
    }

    /// A changed child assignment can expose old cells or move a sibling. Recompose the first
    /// ancestor whose assignments changed, reusing its new plan when painting.
    private func pathWithStableAncestors(_ path: [LayoutNode], theme: Theme) -> [LayoutNode] {
        for (index, node) in path.dropLast().enumerated() {
            guard let size = node.mouse?.bounds.size,
                  measurement.hasStableChildAssignments(in: node, size: size, theme: theme) else {
                return Array(path.prefix(index + 1))
            }
        }
        return path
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
