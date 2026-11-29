import TerminalUICore

/// Transient state is keyed by control kind and ID; application values stay in Element.
struct WidgetState {
    var surface = SurfaceState()
    var viewport: ViewportState {
        get { surface.viewport }
        set { surface.viewport = newValue }
    }
    var preferredLayoutSize: Int?

    var isEmpty: Bool {
        surface.isEmpty && preferredLayoutSize == nil
    }
}

/// Owns reset and bounded retention for every kind of transient control state.
package final class WidgetStateStore {
    package let resources: SurfaceResources
    private var manuallyScrolled: Set<WidgetStateKey> = []
    private var entries: [WidgetStateKey: WidgetState] = [:]
    private var inactiveOrder: [WidgetStateKey] = []
    private let inactiveLimit: Int

    package init(inactiveLimit: Int = 256, resources: SurfaceResources = SurfaceResources()) {
        self.resources = resources
        self.inactiveLimit = max(0, inactiveLimit)
    }

    subscript(id: WidgetStateKey) -> WidgetState {
        get { entries[id] ?? WidgetState() }
        set { entries[id] = newValue.isEmpty ? nil : newValue }
    }

    package func surfaceState(for key: WidgetStateKey) -> SurfaceState { self[key].surface }

    package func place(
        _ surface: SurfaceElement, in context: SurfacePlacementContext,
    ) -> ResolvedSurface {
        let key = surface.stateKey
        var state = key.map(surfaceState(for:)) ?? SurfaceState()
        let placement = surface.content.place(context, &state)
        if let key {
            if let viewport = placement.viewport { state.viewport.accept(viewport) }
            self[key].surface = state
        }
        return placement
    }

    package func preferredLayoutSize(for key: WidgetStateKey) -> Int? { self[key].preferredLayoutSize }

    package func rememberLayoutSize(_ size: Int, for key: WidgetStateKey) {
        self[key].preferredLayoutSize = size
    }

    package func viewport(for key: WidgetStateKey) -> ViewportState { self[key].viewport }

    package func acceptViewport(_ viewport: ResolvedViewport, for key: WidgetStateKey) {
        self[key].viewport.accept(viewport)
    }

    package func revealsContent(in key: WidgetStateKey) -> Bool { !manuallyScrolled.contains(key) }

    func respond(to event: TerminalEvent, on element: Element, focused: Bool, theme: Theme,
                 effects: SurfaceInputEffects) -> UIEventResult? {
        guard case let .surface(surface) = element.kind else { return nil }
        return respond(to: event, surface: surface, submitID: element.submitID, focused: focused,
                       theme: theme, effects: effects)
    }

    func respond(
        to event: TerminalEvent, surface: SurfaceElement, submitID: String?, hit: SurfaceHit? = nil,
        focused: Bool, theme: Theme, geometry: SurfaceInputGeometry? = nil, size: WidgetSize? = nil,
        effects: SurfaceInputEffects,
    ) -> UIEventResult? {
        let context = SurfaceEventContext(id: surface.id ?? "", focused: focused, size: size, theme: theme,
                                          submitID: submitID, geometry: geometry, resources: resources,
                                          actionIDs: surface.actionIDs, effects: effects)
        if let key = surface.stateKey {
            var state = self[key].surface
            let response = surface.content.respond(to: event, hit: hit, context: context, state: &state)
            if let offset = effects.requestedOffset { state.viewport.requestedOffset = offset }
            self[key].surface = state
            return response
        }
        var state = SurfaceState()
        return surface.content.respond(to: event, hit: hit, context: context, state: &state)
    }

    func rememberSurfaceState(_ state: SurfaceState, for key: WidgetStateKey) { self[key].surface = state }

    package var hasManualVisibility: Bool { !manuallyScrolled.isEmpty }

    @discardableResult
    package func resumeAutomaticVisibility() -> Bool {
        guard hasManualVisibility else { return false }
        manuallyScrolled.removeAll()
        return true
    }

    func requestScroll(to offset: Int, in key: WidgetStateKey, suppressingRevealIn path: Set<WidgetStateKey> = []) {
        self[key].viewport.requestedOffset = offset
        manuallyScrolled.formUnion(path)
    }

    package func reset(id: String) {
        for key in entries.keys where key.id == id {
            entries.removeValue(forKey: key)
        }
        inactiveOrder.removeAll { $0.id == id }
        manuallyScrolled = manuallyScrolled.filter { $0.id != id }
    }

    package func evictInactive(excluding active: Set<WidgetStateKey>) {
        manuallyScrolled.formIntersection(active)
        let stored = Set(entries.keys)
        inactiveOrder.removeAll { active.contains($0) || !stored.contains($0) }
        let known = Set(inactiveOrder)
        inactiveOrder.append(contentsOf: stored.subtracting(active).subtracting(known).sorted { ($0.retentionOrder, $0.id) < ($1.retentionOrder, $1.id) })
        while inactiveOrder.count > inactiveLimit {
            entries.removeValue(forKey: inactiveOrder.removeFirst())
        }
    }
}
