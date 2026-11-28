/// Identity and engine policies are attached independently of the surface implementation.
package struct SurfaceElement {
    package var content: SurfaceImplementation
    package var id: String?
    package let scrollable: Bool
    package let retainsState: Bool
    package let stateVariant: AnyHashable?
    let receivesUnaddressedInput: Bool
    package var acceptsPointerInput: Bool { id != nil || receivesUnaddressedInput }
    package var actionIDs: [String: String] = [:]

    package var identity: WidgetStateKey? {
        id.map { WidgetStateKey(surface: content.type, variant: stateVariant, id: $0) }
    }

    package var stateKey: WidgetStateKey? { retainsState ? identity : nil }
}

/// Per-engine resources, shared across measurement, placement and input. Resources own their eviction policy.
public final class SurfaceResources {
    private var values: [ObjectIdentifier: AnyObject] = [:]

    package let textLayouts: TextLayoutCache
    package let tracksSelectableText: Bool

    package init(textLayouts: TextLayoutCache = TextLayoutCache(), tracksSelectableText: Bool = false) {
        self.textLayouts = textLayouts
        self.tracksSelectableText = tracksSelectableText
    }

    /// Shares a typed computation resource within one engine. The resource owns its storage budget.
    public func shared<Resource: AnyObject>(_ type: Resource.Type, create: () -> Resource) -> Resource {
        let key = ObjectIdentifier(type)
        if let existing = values[key] as? Resource { return existing }
        let resource = create()
        values[key] = resource
        return resource
    }

    /// Counts rows using the terminal's ordinary text wrapping policy.
    public func wrappedRowCount(_ text: String, width: Int) -> Int {
        textLayouts.layout(text, width: width).lines.count
    }

    public func wrap(_ text: String, width: Int?, tracksSource: Bool = false) -> WrappedText {
        let entry = textLayouts.entry(text, width: width, tracksSource: tracksSource)
        guard case let .plain(layout) = entry.layout else { preconditionFailure("Expected plain text layout") }
        return layout
    }
}

package struct SurfaceMeasureContext {
    package let width: Int
    package let theme: Theme
    package let enabled: Bool
    package let resources: SurfaceResources
    package let tracksTextSource: Bool
    /// Measure from retained input state. Placement must leave measurement inputs stable.
    package let state: SurfaceState

    package init(width: Int, theme: Theme, enabled: Bool, resources: SurfaceResources, tracksTextSource: Bool,
                 state: SurfaceState = SurfaceState()) {
        self.width = width
        self.theme = theme
        self.enabled = enabled
        self.resources = resources
        self.tracksTextSource = tracksTextSource
        self.state = state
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

/// A local item identity. Request matching when activation depends on the same live item at release.
public struct SurfaceHit {
    public let id: String
    public let matchesRelease: Bool

    public init(id: String, matchesRelease: Bool = false) {
        self.id = id
        self.matchesRelease = matchesRelease
    }
}

package struct SurfaceEventContext {
    package let id: String
    package let focused: Bool
    package let size: WidgetSize?
    package let theme: Theme
    package let submitID: String?
    package let geometry: SurfaceInputGeometry?
    package let resources: SurfaceResources
    private let actionIDs: [String: String]
    private let effects: SurfaceInputEffects

    package init(id: String, focused: Bool, size: WidgetSize?, theme: Theme, submitID: String?, geometry: SurfaceInputGeometry?,
                 resources: SurfaceResources, actionIDs: [String: String], effects: SurfaceInputEffects) {
        self.id = id
        self.focused = focused
        self.size = size
        self.theme = theme
        self.submitID = submitID
        self.geometry = geometry
        self.resources = resources
        self.actionIDs = actionIDs
        self.effects = effects
    }

    func actionID(for id: String, fallback: String) -> String { actionIDs[id] ?? fallback }

    /// Request capture from a primary press. The session starts after this response returns.
    func capturePointer(_ capture: SurfaceCapture) -> Bool { effects.capturePointer(capture) }

    /// The response changed a retained value used in measurement or child allocation.
    func invalidateLayout() { effects.invalidateLayout() }

    func scroll(to offset: Int) { effects.requestedOffset = max(0, offset) }
}

/// Synchronous effects collected separately from the legacy action/repaint response.
package final class SurfaceInputEffects {
    package private(set) var capture: SurfaceCapture?
    package private(set) var needsLayout = false
    package var requestedOffset: Int?
    private let acceptsCapture: Bool

    package init(acceptsCapture: Bool = false) { self.acceptsCapture = acceptsCapture }

    fileprivate func capturePointer(_ capture: SurfaceCapture) -> Bool {
        guard acceptsCapture else { return false }
        self.capture = capture
        return true
    }

    package func invalidateLayout() { needsLayout = true }
}

public enum SurfaceCaptureEvent {
    case mouse(MouseEvent)
    case tick
    case resolved
    case cancelled
}

/// Bounds and geometry are borrowed for this callback. Mouse reports are local to the
/// current bounds, including reports outside the clip.
package struct CapturedPointerPlacement {
    package let bounds: MouseRect
    package let clip: MouseRect
    package let geometry: SurfaceInputGeometry?
    private let scroll: (Int) -> Bool

    package init(bounds: MouseRect, clip: MouseRect, geometry: SurfaceInputGeometry?,
                 scroll: @escaping (Int) -> Bool) {
        self.bounds = bounds
        self.clip = clip
        self.geometry = geometry
        self.scroll = scroll
    }

    /// Request a step in the innermost enclosing viewport that can move in this direction.
    @discardableResult
    package func scrollEnclosingViewport(by rows: Int) -> Bool { scroll(rows) }
}

/// A primary-button session owned by a surface. Capture survives pointer exit. The
/// component owns drag interpretation, rollback and any choice to request periodic ticks.
/// Mouse and tick callbacks can send actions. Resolution and cancellation can request
/// layout or repaint. Cancellation is delivered without a live placement.
package struct SurfaceCapture {
    package let tracksWheel: Bool
    package let onResolved: Bool
    package let wantsTick: ((CapturedPointerPlacement) -> Bool)?
    package let respond: (SurfaceCaptureEvent, CapturedPointerPlacement?, inout SurfaceState, SurfaceInputEffects)
        -> UIEventResult?

    package init(
        tracksWheel: Bool = false, onResolved: Bool = false, wantsTick: ((CapturedPointerPlacement) -> Bool)? = nil,
        respond: @escaping (SurfaceCaptureEvent, CapturedPointerPlacement?, inout SurfaceState, SurfaceInputEffects) -> UIEventResult?,
    ) {
        self.tracksWheel = tracksWheel
        self.onResolved = onResolved
        self.wantsTick = wantsTick
        self.respond = respond
    }
}
