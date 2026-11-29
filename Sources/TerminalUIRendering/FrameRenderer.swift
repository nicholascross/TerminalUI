import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

struct RenderEnvironment {
    let theme: Theme
    let focusedID: String?
    var capturedPath: [LayoutNode] = []
}

/// Owns the live scene and the lifetime of its published input geometry.
final class FrameRenderer {
    private enum Repaint {
        case idle, full, target(RepaintTarget), targets([RepaintTarget]), selection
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
    private var hasDeclarationDamage = false
    private var composedFocusID: String?
    private var needsFocusReveal = false
    private var visibilityTarget: String?
    private var preparedSurfaces: [ObjectIdentifier: PreparedSurface] = [:]
    private var resolvedNavigation: Element?
    private var resolvedNavigationRevision: Int?
    private var resolvedModalID: String?
    private var revealBranches: (target: String, branches: VisibilityBranches)?
    private var focusContainment: [ObjectIdentifier: Bool] = [:]
    private var focusContainmentID: String?
    private var focusContainmentRevision: Int?
    private var checkedNavigationRevision = 0
    private var participationSize: WidgetSize?
    private(set) var geometry: FramePointerScene?
    weak var capturedSurface: FrameSurfaceCapture?
    weak var selectionSource: FrameSelection?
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
        resolvedNavigationRevision = nil
        return resolvedNavigation(in: root)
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

    var currentNavigation: Element? {
        layoutRoot.map { resolvedNavigation(in: $0) }
    }

    private func resolvedNavigation(in root: LayoutNode) -> Element {
        let revision = statistics.placementOmissionRevision
        if resolvedNavigationRevision != revision {
            let navigation = navigationRoot(for: root.element)
            resolvedNavigation = navigation
            resolvedModalID = tree.modal(navigation)?.modalID
            resolvedNavigationRevision = revision
        }
        return resolvedNavigation ?? root.element
    }

    private func containsFocus(_ node: LayoutNode, id: String?) -> Bool {
        guard let id else { return false }
        let revision = statistics.placementOmissionRevision
        if focusContainmentID != id || focusContainmentRevision != revision {
            focusContainment.removeAll(keepingCapacity: true)
            focusContainmentID = id
            focusContainmentRevision = revision
        }
        let key = ObjectIdentifier(node)
        if let cached = focusContainment[key] { return cached }
        let result = tree.containsFocus(node.navigationProjection(of: node.element) ?? node.element, id: id)
        focusContainment[key] = result
        return result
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
        hasDeclarationDamage = false
    }

    func repaint(_ target: RepaintTarget) {
        discardInputGeometry()
        switch target {
        case let .node(node): preparedSurfaces.removeValue(forKey: ObjectIdentifier(node))
        case .state: preparedSurfaces.removeAll()
        }
        queueRepaint(target)
    }

    private func queueRepaint(_ target: RepaintTarget) {
        switch pendingRepaint {
        case .full: break
        case let .target(previous) where previous == target: break
        case let .target(previous) where previous != target:
            pendingRepaint = .targets([previous, target])
        case var .targets(targets):
            if !targets.contains(target) {
                targets.append(target)
                pendingRepaint = targets.count > 64 ? .full : .targets(targets)
            }
        default: pendingRepaint = .target(target)
        }
    }

    func repaintTextSelection() {
        switch pendingRepaint {
        case .target, .targets, .full: break
        default: pendingRepaint = .selection
        }
    }

    func keepVisible(_ id: String) {
        visibilityTarget = id
        invalidate()
    }

    func resumeFocusReveal() { needsFocusReveal = true }

    @discardableResult
    func updateTree(_ element: Element) -> LayoutNode {
        participationSize = nil
        invalidateGeometry()
        resolvedNavigationRevision = nil
        resolvedNavigation = nil
        revealBranches = nil
        focusContainment.removeAll(keepingCapacity: true)
        if let layoutRoot {
            if layoutRoot.mouse == nil { invalidate() }
            layoutRoot.update(element) { node in
                hasDeclarationDamage = true
                queueRepaint(.node(node))
            }
            return layoutRoot
        }
        let root = LayoutNode(element, statistics: statistics)
        layoutRoot = root
        return root
    }

    /// A placed leaf can resolve new local input geometry without moving other elements.
    /// Selectable cell maps are produced by composition, so that mode uses the usual frame path.
    func prepareMouseGeometry(size: WidgetSize, environment: RenderEnvironment) -> Bool {
        guard !hasLayoutDamage, !hasDeclarationDamage, !needsFocusReveal,
              composedFocusID == environment.focusedID, !states.resources.tracksSelectableText,
              let root = layoutRoot, let retainedCanvas,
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
        let navigation = resolvedNavigation(in: root)
        geometry = FramePointerScene(root: root, navigation: navigation, modalID: resolvedModalID,
                                     statistics: statistics, renderer: self)
        return true
    }

    /// Paints without reconciling elements or invalidating measurements.
    func renderGrid(
        width: Int, height: Int, environment: RenderEnvironment, reusesUnchangedFrame: Bool = false, onResolved: () -> Void = {},
    ) -> CellGrid {
        statistics.metrics.frames += 1
        var environment = environment
        environment.capturedPath = capturedSurface?.path ?? selectionSource?.placementPath ?? []
        let theme = environment.theme
        let previous = retainedCanvas.flatMap { $0.width == width && $0.height == height ? $0 : nil }
        if previous != nil, let layoutRoot {
            enqueueFocusDamage(in: layoutRoot, focusedID: environment.focusedID)
        }
        needsFocusReveal = false
        if case .selection = pendingRepaint, let previous, geometry != nil {
            pendingRepaint = .idle
            onResolved()
            return frame(from: previous, selection: textSelection, theme: theme)
        }
        if reusesUnchangedFrame, case .idle = pendingRepaint, let previous {
            composedFocusID = environment.focusedID
            if geometry == nil, let layoutRoot, width > 0, height > 0 { publishScene(layoutRoot, canvas: previous) }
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
           let paths = pathsForPendingRepaint(in: layoutRoot, theme: theme),
           !paths.contains(where: { $0.count == 1 }) {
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
                placement: placement,
                pointerMotionEnabled: pointerMotionEnabled, backdropFaintEnabled: backdropFaintEnabled,
                statistics: statistics, environment: environment, containsFocus: { self.containsFocus($0, id: environment.focusedID) },
            )
            UIEvaluationPhase.perform("painting") {
                if repaintPaths.isEmpty {
                    painter.paint(layoutRoot, canvas: &canvas, repaintPath: nil)
                } else {
                    for path in repaintPaths {
                        painter.paint(layoutRoot, canvas: &canvas, repaintPath: path[...],
                                      restoringAllocation: hasLayoutDamage || hasDeclarationDamage)
                    }
                }
            }
        }
        visibilityTarget = nil
        pendingRepaint = .idle
        hasLayoutDamage = false
        hasDeclarationDamage = false
        composedFocusID = environment.focusedID
        retainedCanvas = canvas
        if width > 0, height > 0, let layoutRoot {
            publishScene(layoutRoot, canvas: canvas)
        }
        onResolved()
        return frame(from: canvas, selection: textSelection, theme: theme)
    }

    private func publishScene(_ root: LayoutNode, canvas: Canvas) {
        let navigation = resolvedNavigation(in: root)
        geometry = FramePointerScene(root: root, navigation: navigation, modalID: resolvedModalID,
                                     cells: canvas.selectableCells, statistics: statistics, renderer: self)
    }

    private func enqueueFocusDamage(in root: LayoutNode, focusedID: String?) {
        guard composedFocusID != focusedID || needsFocusReveal else { return }
        if case .full = pendingRepaint { return }
        let old = composedFocusID.map { VisibilityBranches(root: root, target: $0) }
        let next = focusedID.map { VisibilityBranches(root: root, target: $0) }
        func visit(_ node: LayoutNode) {
            guard node.mouse != nil else { return }
            let key = ObjectIdentifier(node)
            let hadFocus = old?.nodes.contains(key) == true
            let hasFocus = next?.nodes.contains(key) == true
            guard hadFocus || hasFocus else { return }
            let element = node.element
            if element.viewport != nil || (hadFocus != hasFocus && element.container?.decoration != nil)
                || element.controlID.map({ $0 == composedFocusID || $0 == focusedID }) == true {
                queueRepaint(.node(node))
                return
            }
            let previous = old?.children[key] ?? []
            for child in previous { visit(child) }
            for child in next?.children[key] ?? [] where !previous.contains(where: { $0 === child }) { visit(child) }
        }
        visit(root)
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
        guard hasLayoutDamage || hasDeclarationDamage, path.count > 1 else { return path }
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
        let target = visibilityTarget ?? environment.focusedID
        if let target, revealBranches?.target != target {
            revealBranches = (target, VisibilityBranches(root: root, target: target))
        }
        return FramePlacement(root: root, states: states, targetID: target, measurement: measurement, theme: environment.theme,
                              targetBranches: target == nil ? nil : revealBranches?.branches)
    }

    private func frame(from canvas: Canvas, selection: SelectableCell?, theme: Theme) -> CellGrid {
        if let selection {
            return canvas.grid.highlighting(selection, in: canvas.selectableCells, style: theme.selection)
        }
        return canvas.grid
    }
}
