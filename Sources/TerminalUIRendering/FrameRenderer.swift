import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

struct RenderEnvironment {
    let theme: Theme
    let focusedID: String?
}

/// Owns retained rendering and geometry lifetime; input services never receive this object.
final class FrameRenderer {
    private enum Repaint {
        case full, viewport(String), selection
    }

    private let states: WidgetStateStore
    private let tree: ElementTree
    private let nodeTextLayouts: NodeTextLayouts
    private let metrics: TextMetrics
    private let measurement: LayoutMeasurer
    private let painters: BuiltInPainters
    private let panelResizingEnabled: Bool
    private let backdropFaintEnabled: Bool
    private let statistics = RenderingStatistics()
    var renderingMetrics: RenderingMetrics { statistics.metrics }
    private var layoutRoot: LayoutNode?
    private var retainedCanvas: Canvas?
    private var pendingRepaint = Repaint.full
    private var visibilityTarget: String?
    private(set) var geometry: RenderedGeometry?
    var textLayoutCount: Int {
        nodeTextLayouts.layoutCount
    }

    init(
        states: WidgetStateStore,
        tree: ElementTree,
        textLayouts: NodeTextLayouts,
        metrics: TextMetrics,
        measurement: LayoutMeasurer,
        painters: BuiltInPainters,
        panelResizingEnabled: Bool = true,
        backdropFaintEnabled: Bool = true,
    ) {
        self.states = states
        self.tree = tree
        nodeTextLayouts = textLayouts
        self.metrics = metrics
        self.measurement = measurement
        self.painters = painters
        self.panelResizingEnabled = panelResizingEnabled
        self.backdropFaintEnabled = backdropFaintEnabled
    }

    func invalidateGeometry() {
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

    func cancelPendingRepaint() {
        if case .viewport = pendingRepaint { pendingRepaint = .full }
    }

    func repaintViewport(_ id: String) {
        invalidateGeometry()
        pendingRepaint = .viewport(id)
    }

    func repaintTextSelection() {
        if case .viewport = pendingRepaint { return }
        pendingRepaint = .selection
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

    /// Paints without reconciling elements or invalidating measurements.
    func renderGrid(
        width: Int, height: Int, environment: RenderEnvironment, selection: (RenderedGeometry?) -> SelectableCell? = { _ in nil },
    ) -> CellGrid {
        statistics.metrics.frames += 1
        let theme = environment.theme
        let previous = retainedCanvas.flatMap { $0.width == width && $0.height == height ? $0 : nil }
        if case .selection = pendingRepaint, let previous, geometry != nil {
            pendingRepaint = .full
            return frame(from: previous, selection: selection(geometry), theme: theme)
        }
        invalidateGeometry()
        let repaintPath: [LayoutNode]?
        var canvas: Canvas
        if let previous, case let .viewport(id) = pendingRepaint, let path = layoutRoot?.repaintPath(toScroll: id) {
            repaintPath = path
            canvas = previous
        } else {
            repaintPath = nil
            canvas = Canvas(width: width, height: height)
            canvas.fill(x: 0, y: 0, width: canvas.width, height: canvas.height, style: theme.normal)
        }
        if let layoutRoot {
            let placement = FramePlacement(
                root: layoutRoot, states: states, targetID: visibilityTarget ?? environment.focusedID,
                measurement: measurement, metrics: metrics, theme: theme,
            )
            let painter = FramePainter(
                states: states, tree: tree, metrics: metrics,
                placement: placement, painters: painters,
                panelResizingEnabled: panelResizingEnabled, backdropFaintEnabled: backdropFaintEnabled,
                statistics: statistics, environment: environment,
            )
            painter.paint(layoutRoot, canvas: &canvas, repaintPath: repaintPath?[...])
        }
        visibilityTarget = nil
        pendingRepaint = .full
        retainedCanvas = canvas
        if width > 0, height > 0, let layoutRoot {
            geometry = RenderedGeometry(root: layoutRoot, selectableCells: canvas.selectableCells)
        }
        return frame(from: canvas, selection: selection(geometry), theme: theme)
    }

    private func frame(from canvas: Canvas, selection: SelectableCell?, theme: Theme) -> CellGrid {
        if let selection {
            return canvas.grid.highlighting(selection, in: canvas.selectableCells, style: theme.selection)
        }
        return canvas.grid
    }
}
