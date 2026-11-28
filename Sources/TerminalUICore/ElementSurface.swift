/// Identity and engine policies are attached independently of the surface implementation.
package struct SurfaceElement {
    package var content: any ElementSurface
    package var id: String?
    package let scrollable: Bool
    package let retainsState: Bool
    package let stateVariant: AnyHashable?
    package var actionIDs: [String: String] = [:]

    package var identity: WidgetStateKey? {
        id.map { WidgetStateKey(surface: type(of: content), variant: stateVariant, id: $0) }
    }

    package var stateKey: WidgetStateKey? { retainsState ? identity : nil }
}

/// A leaf that resolves its own content in an assigned rectangle. The engine owns focus,
/// clipping, pointer dispatch and damage propagation around it.
package protocol ElementSurface {
    /// Equal keys let a rebuilt surface reuse intrinsic measurements. Nil requests fresh measurement.
    var measurementKey: AnyHashable? { get }
    func layoutPreference(vertical: Bool) -> LayoutPreference
    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize
    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface
    /// Returning nil lets the engine continue routing the event. A repaint keeps the current element tree.
    func respond(to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext,
                 state: inout SurfaceState) -> UIEventResult?
}

package extension ElementSurface {
    var measurementKey: AnyHashable? { nil }
    func layoutPreference(vertical: Bool) -> LayoutPreference { .content }
    func respond(to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext,
                 state: inout SurfaceState) -> UIEventResult? { nil }
}

/// Per-engine resources, shared across measurement, placement and input. Resources own their eviction policy.
package final class SurfaceResources {
    private var values: [ObjectIdentifier: AnyObject] = [:]

    package let textLayouts: TextLayoutCache
    package let tracksSelectableText: Bool

    package init(textLayouts: TextLayoutCache = TextLayoutCache(), tracksSelectableText: Bool = false) {
        self.textLayouts = textLayouts
        self.tracksSelectableText = tracksSelectableText
    }

    package func shared<Resource: AnyObject>(_ type: Resource.Type, create: () -> Resource) -> Resource {
        let key = ObjectIdentifier(type)
        if let existing = values[key] as? Resource { return existing }
        let resource = create()
        values[key] = resource
        return resource
    }
}

/// The engine retains component-defined values by control address and surface type.
package struct SurfaceState {
    package var viewport = ViewportState()
    private var value: Any?

    package init() {}

    package var isEmpty: Bool { value == nil && viewport == ViewportState() }

    package subscript<Value>(type: Value.Type) -> Value? {
        get { value as? Value }
        set { value = newValue }
    }
}

/// A weak reference to a cached layout. Measurement and placement can reuse it without extending the cache's lifetime.
package struct SurfaceLayoutMemo {
    package weak var value: AnyObject?

    package init() {}
}

package struct SurfaceMeasureContext {
    package let width: Int
    package let theme: Theme
    package let enabled: Bool
    package let resources: SurfaceResources
    package let tracksTextSource: Bool

    package init(width: Int, theme: Theme, enabled: Bool, resources: SurfaceResources, tracksTextSource: Bool) {
        self.width = width
        self.theme = theme
        self.enabled = enabled
        self.resources = resources
        self.tracksTextSource = tracksTextSource
    }
}

package struct SurfacePlacementContext {
    package let size: WidgetSize
    package let theme: Theme
    package let resources: SurfaceResources
    package let tracksTextSource: Bool
    package let revealsContent: Bool

    package init(size: WidgetSize, theme: Theme, resources: SurfaceResources, tracksTextSource: Bool, revealsContent: Bool) {
        self.size = size
        self.theme = theme
        self.resources = resources
        self.tracksTextSource = tracksTextSource
        self.revealsContent = revealsContent
    }
}

/// Painting and hit testing share the same allocation, including when input resolves it before painting.
package protocol ResolvedSurface {
    var viewport: ResolvedViewport? { get }
    var input: (any SurfaceInputGeometry)? { get }
    /// Draw within the assigned content bounds in the supplied canvas coordinates.
    func draw(in canvas: inout Canvas, context: ElementPaintContext)
}

package extension ResolvedSurface {
    var viewport: ResolvedViewport? { nil }
    var input: (any SurfaceInputGeometry)? { nil }
}

/// Only the input data survives composition. Paint data such as wrapped rows can be released.
package protocol SurfaceInputGeometry {
    func hit(at mouse: MouseEvent) -> SurfaceHit?
}

package extension SurfaceInputGeometry {
    func hit(at mouse: MouseEvent) -> SurfaceHit? { nil }
}

package struct SurfaceHitRegion {
    package let id: String
    package let bounds: MouseRect

    package init(id: String, bounds: MouseRect) {
        self.id = id
        self.bounds = bounds
    }
}

package struct SurfaceHitRegions: SurfaceInputGeometry {
    package let regions: [SurfaceHitRegion]
    package let matchesRelease: Bool

    package init(_ regions: [SurfaceHitRegion], matchesRelease: Bool = false) {
        self.regions = regions
        self.matchesRelease = matchesRelease
    }

    package func hit(at mouse: MouseEvent) -> SurfaceHit? {
        regions.first { $0.bounds.contains(mouse) }.map { SurfaceHit(id: $0.id, matchesRelease: matchesRelease) }
    }
}

package struct SurfaceHit {
    package let id: String
    package let matchesRelease: Bool

    package init(id: String, matchesRelease: Bool = false) {
        self.id = id
        self.matchesRelease = matchesRelease
    }
}

package struct SurfaceEventContext {
    package let id: String
    package let focused: Bool
    package let theme: Theme
    package let submitID: String?
    package let geometry: (any SurfaceInputGeometry)?
    package let resources: SurfaceResources
    private let actionIDs: [String: String]

    package init(id: String, focused: Bool, theme: Theme, submitID: String?, geometry: (any SurfaceInputGeometry)?,
                 resources: SurfaceResources, actionIDs: [String: String]) {
        self.id = id
        self.focused = focused
        self.theme = theme
        self.submitID = submitID
        self.geometry = geometry
        self.resources = resources
        self.actionIDs = actionIDs
    }

    package func actionID(for id: String) -> String { actionIDs[id] ?? id }
}
