import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

/// Deterministic, terminal-independent rendering and interaction state.
public final class UIEngine {
    public var metrics: RenderingMetrics { renderer.renderingMetrics }

    public var focusedID: String? {
        focusManager.focusedID
    }

    public var theme: Theme {
        didSet { renderer.invalidateMeasurements() }
    }

    private let tree: ElementTree
    private let focusManager: FocusManager
    private let states: WidgetStateStore
    private let keyboard: KeyboardRouter
    private let pointer: PointerRouter
    private let renderer: FrameRenderer
    private var renderedSize: WidgetSize?
    private var inputSize: WidgetSize?
    var textLayoutCount: Int {
        renderer.textLayoutCount
    }

    public convenience init(theme: Theme = .init()) {
        self.init(theme: theme, textSelectionEnabled: false)
    }

    package init(
        theme: Theme = .init(), textSelectionEnabled: Bool, pointerMotionEnabled: Bool = true, backdropFaintEnabled: Bool = true,
    ) {
        self.theme = theme
        let tree = ElementTree()
        self.tree = tree
        let focus = FocusManager(tree: tree)
        focusManager = focus
        let states = WidgetStateStore(resources: SurfaceResources(tracksSelectableText: textSelectionEnabled))
        self.states = states
        keyboard = KeyboardRouter(states: states, focus: focus, tree: tree,
                                  shortcuts: ScopeShortcutRouter())
        pointer = PointerRouter(states: states, focus: focus, motionEnabled: pointerMotionEnabled)
        let measurement = LayoutMeasurer(resources: states.resources, preferredLayoutSize: states.preferredLayoutSize(for:),
                                         surfaceState: states.surfaceState(for:))
        renderer = FrameRenderer(states: states, tree: tree, measurement: measurement,
                                 pointerMotionEnabled: pointerMotionEnabled, backdropFaintEnabled: backdropFaintEnabled)
    }

    @discardableResult
    package func configureImageSampling(enabled: Bool, cellAspect: Double?) -> Bool {
        let resources = states.resources
        guard resources.samplesImages != enabled || resources.imageCellAspect != cellAspect else { return false }
        resources.samplesImages = enabled
        resources.imageCellAspect = cellAspect
        renderer.invalidate()
        return true
    }

    /// Focuses an enabled, visible control in the active tree. Returns false if it cannot receive focus.
    @discardableResult
    public func focus(_ id: String, in root: Element) -> Bool {
        focus(id) { renderer.navigationRoot(for: root) }
    }

    @discardableResult
    package func focusInInstalledTree(_ id: String) -> Bool {
        focus(id) { renderer.currentNavigation }
    }

    private func focus(_ id: String, navigating resolveNavigation: () -> Element?) -> Bool {
        resolvePendingLayout()
        guard let navigation = resolveNavigation() else { return false }
        synchronizeFocus(navigation)
        guard focusManager.requestFocus(id, in: navigation) else { return false }
        cancelPointerPress()
        resumeAutomaticVisibility()
        renderer.invalidateGeometry()
        return true
    }

    /// Requests that identified content be revealed by its enclosing scroll views on the next render.
    public func keepVisible(_ id: String) {
        resumeAutomaticVisibility()
        renderer.keepVisible(id)
    }

    public func resetState(for id: String) {
        cancelPointerPress()
        states.reset(id: id)
        renderer.invalidateLayout()
        if focusedID == id { focusManager.setFocus(nil) }
    }

    package func resetFocus() {
        focusManager.reset()
        cancelPointerPress()
    }

    public func handle(_ key: KeyEvent, in root: Element) -> UIAction? {
        handleEvent(key, in: root).action
    }

    /// Handles input and identifies changes that can reuse the retained tree.
    public func handleEvent(_ key: KeyEvent, in root: Element) -> UIEventResult {
        handleEvent(key) { renderer.navigationRoot(for: root) }
    }

    package func handleEventInInstalledTree(_ key: KeyEvent) -> UIEventResult {
        handleEvent(key) { renderer.currentNavigation }
    }

    private func handleEvent(_ key: KeyEvent, navigating resolveNavigation: () -> Element?) -> UIEventResult {
        let cancelledCapture = key == .escape && pointer.captureConsumesEscape
        cancelPointerPress()
        if cancelledCapture { return .repaint }
        resolvePendingLayout()
        resumeAutomaticVisibility()
        renderer.invalidateGeometry()
        guard let navigation = resolveNavigation() else { return .repaint }
        return apply(keyboard.handle(key, in: navigation, theme: theme))
    }

    /// Routes mouse input against the current rendered tree. Render again after geometry-changing input.
    /// Without current geometry, input is ignored. Mouse focus and actions follow the same modal rules as keys.
    public func handleMouseEvent(_ mouse: MouseEvent) -> UIEventResult {
        handleMouseEvent(mouse, copySelection: { _ in })
    }

    package func handleMouseEvent(
        _ mouse: MouseEvent, copySelection: (String) -> Void,
        commit: (_ callback: @MainActor () -> Void) -> Void = { _ in },
    ) -> UIEventResult {
        let geometry = renderer.geometry
        let hadManualVisibility = states.hasManualVisibility
        let outcome = pointer.handle(mouse, scene: geometry, theme: theme)
        if hadManualVisibility && !states.hasManualVisibility { renderer.resumeFocusReveal() }
        if case let .textSelection(copy?) = outcome, !copy.isEmpty { copySelection(copy) }
        return apply(outcome, notifyResize: commit)
    }

    /// Returns a snapshot without terminal control sequences.
    public func render(_ element: Element, width: Int, height: Int) -> [String] {
        renderGrid(element, width: width, height: height).lines
    }

    public func renderGrid(_ element: Element, width: Int, height: Int) -> CellGrid {
        updateTree(element, size: WidgetSize(width: width, height: height))
        return repaintGrid(width: width, height: height)
    }

    package func updateTree(_ element: Element, size: WidgetSize? = nil) {
        renderer.updateTree(element)
        if let size = size ?? inputSize {
            _ = renderer.prepareParticipation(size: size, theme: theme)
        }
        synchronizeFocus(renderer.currentNavigation ?? element, preservingSelection: true)
        states.evictInactive(excluding: Set(tree.stateKeys(element)))
        pointer.reconcileSelection()
    }

    /// Resolve allocation-dependent focus before the host observes it or delivers input.
    package func prepareNavigation(size: WidgetSize) {
        inputSize = size
        _ = apply(pointer.resize(to: size))
        guard let navigation = renderer.prepareParticipation(size: size, theme: theme) else { return }
        if focusManager.validatePlacement(navigation) {
            resumeAutomaticVisibility()
            _ = apply(pointer.cancelPress(preservingSelection: true))
            renderer.invalidateGeometry()
        }
    }

    /// Paints the current tree without reconciling elements.
    package func repaintGrid(width: Int, height: Int) -> CellGrid {
        let size = WidgetSize(width: width, height: height)
        renderedSize = size
        var feedback = InteractionOutcome.unchanged
        func paint(notifyCapture: Bool, validateCapture: Bool = true) -> CellGrid {
            prepareNavigation(size: size)
            return renderer.renderGrid(width: width, height: height,
                                       environment: RenderEnvironment(theme: theme, focusedID: focusedID), reusesUnchangedFrame: true) {
                if renderer.changedNavigationAfterPlacement() != nil { pointer.reconcileSelection() }
                if validateCapture { feedback = pointer.geometryDidResolve(notifyCapture: notifyCapture) }
            }
        }

        let frame = paint(notifyCapture: true)
        if case .unchanged = feedback { return frame }
        _ = apply(feedback)

        // Placement feedback runs once per frame. Revalidate the result, then finish any
        // required rollback after termination without giving the old capture more feedback.
        feedback = .unchanged
        let corrected = paint(notifyCapture: false)
        if case .unchanged = feedback { return corrected }
        _ = apply(feedback)
        return paint(notifyCapture: false, validateCapture: false)
    }

    private func resolvePendingLayout() {
        guard renderer.hasLayoutDamage, let size = inputSize else { return }
        _ = repaintGrid(width: size.width, height: size.height)
    }

    /// Refreshes input geometry without consuming the host's pending output frame.
    package func prepareMouseInput(width: Int, height: Int) {
        let size = WidgetSize(width: width, height: height)
        if renderedSize == size {
            let environment = RenderEnvironment(theme: theme, focusedID: focusedID)
            if renderer.geometry != nil || renderer.prepareMouseGeometry(size: size, environment: environment) { return }
        }
        _ = repaintGrid(width: width, height: height)
    }

    package var wantsPointerTick: Bool {
        renderer.geometry != nil && pointer.wantsTick
    }

    package func tickPointer() -> UIEventResult? {
        guard renderer.geometry != nil else { return nil }
        let outcome = pointer.tick()
        if case .unchanged = outcome { return nil }
        return apply(outcome)
    }

    private func apply(
        _ outcome: InteractionOutcome,
        notifyResize: (_ callback: @MainActor () -> Void) -> Void = { _ in },
    ) -> UIEventResult {
        switch outcome {
        case .unchanged, .shortcut: break
        case let .repaint(target): renderer.repaint(.state(target))
        case .rebuild: renderer.invalidate()
        case .focusChanged: renderer.invalidateGeometry()
        case .textSelection: renderer.repaintTextSelection()
        case let .invalidateLayout(target, _): renderer.invalidateLayout(for: .state(target))
        case let .pointer(damage, needsLayout, _): damage.apply(needsLayout)
        case let .resize(apply, notify):
            if apply(), let notify { notifyResize(notify) }
        }
        return outcome.event
    }

    private func synchronizeFocus(_ root: Element, preservingSelection: Bool = false) {
        if focusManager.synchronize(root) {
            resumeAutomaticVisibility()
            _ = apply(pointer.cancelPress(preservingSelection: preservingSelection))
        }
    }

    private func resumeAutomaticVisibility() {
        if states.resumeAutomaticVisibility() { renderer.resumeFocusReveal() }
    }

    package func cancelPointerPress() {
        _ = apply(pointer.cancelPress())
    }
}
