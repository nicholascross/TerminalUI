import TerminalUICore
import TerminalUILayoutEngine

/// Transient state is keyed by control kind and ID; application values stay in Element.
package struct WidgetState {
    package var surface = SurfaceState()
    package var viewport: ViewportState {
        get { surface.viewport }
        set { surface.viewport = newValue }
    }
    package var preferredLayoutSize: Int?

    package var isEmpty: Bool {
        surface.isEmpty && preferredLayoutSize == nil
    }
}

/// Owns reset and bounded retention for every kind of transient control state.
package final class WidgetStateStore {
    package let resources: SurfaceResources
    package private(set) var manuallyScrolled: Set<WidgetStateKey> = []
    private var entries: [WidgetStateKey: WidgetState] = [:]
    private var inactiveOrder: [WidgetStateKey] = []
    private let inactiveLimit: Int

    package init(inactiveLimit: Int = 256, resources: SurfaceResources = SurfaceResources()) {
        self.resources = resources
        self.inactiveLimit = max(0, inactiveLimit)
    }

    package subscript(id: WidgetStateKey) -> WidgetState {
        get { entries[id] ?? WidgetState() }
        set { entries[id] = newValue.isEmpty ? nil : newValue }
    }

    func respond(
        to event: TerminalEvent, on element: Element, hit: SurfaceHit? = nil, focused: Bool, theme: Theme,
        geometry: (any SurfaceInputGeometry)? = nil, effects: SurfaceInputEffects? = nil,
    ) -> UIEventResult? {
        guard case let .surface(surface) = element.kind, let id = surface.id else { return nil }
        let context = SurfaceEventContext(id: id, focused: focused, theme: theme, submitID: element.submitID,
                                          geometry: geometry, resources: resources, actionIDs: surface.actionIDs, effects: effects)
        if let key = surface.stateKey {
            return surface.content.respond(to: event, hit: hit, context: context, state: &self[key].surface)
        }
        var state = SurfaceState()
        return surface.content.respond(to: event, hit: hit, context: context, state: &state)
    }

    package func resumeAutomaticVisibility() {
        manuallyScrolled.removeAll()
    }

    package func markManuallyScrolled(_ ids: Set<WidgetStateKey>) {
        manuallyScrolled.formUnion(ids)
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
