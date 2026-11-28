/// Provisional contract for a leaf with component-owned state and local input.
/// Measurement and placement are synchronous and must leave application values unchanged.
public protocol RetainedSurface {
    associatedtype State
    associatedtype Placement: RetainedSurfacePlacement

    /// Equal keys allow intrinsic measurements to survive a declaration update.
    var measurementKey: AnyHashable? { get }
    func layoutPreference(vertical: Bool) -> LayoutPreference
    func makeState() -> State
    func measure(_ context: SurfaceMeasurement, state: State) -> WidgetSize
    func place(in context: SurfaceAllocation, state: inout State) -> Placement
    /// Nil leaves the event available to the engine. A repaint reuses the current declaration.
    func respond(to event: TerminalEvent, context: SurfaceInput<Placement.Input>, state: inout State) -> UIEventResult?
}

public extension RetainedSurface {
    var measurementKey: AnyHashable? { nil }
    func layoutPreference(vertical: Bool) -> LayoutPreference { .content }
    func respond(to event: TerminalEvent, context: SurfaceInput<Placement.Input>, state: inout State) -> UIEventResult? { nil }
}

/// One allocation supplies clipped drawing and the small amount of data needed by later input.
public protocol RetainedSurfacePlacement {
    associatedtype Input
    var input: Input? { get }
    var viewport: ResolvedViewport? { get }
    func draw(in drawing: inout SurfaceDrawing)
}

public extension RetainedSurfacePlacement {
    var viewport: ResolvedViewport? { nil }
}

public struct SurfaceMeasurement {
    public let width: Int
    public let theme: Theme
    public let enabled: Bool
    public let resources: SurfaceResources
}

public struct SurfaceAllocation {
    public let size: WidgetSize
    public let theme: Theme
    /// Offset requested by input, or the last resolved offset if there is no request.
    public let viewportOffset: Int
    /// False after manual scrolling. A focus or keyboard operation can resume reveal.
    public let revealsContent: Bool
    public let resources: SurfaceResources
}

public struct SurfaceInput<Geometry> {
    public let id: String
    public let focused: Bool
    public let theme: Theme
    public let submitAction: UIAction?
    /// Data from the most recent matching pointer placement, in the surface's own representation.
    public let geometry: Geometry?
    public let resources: SurfaceResources
    let effects: SurfaceEventContext

    /// Recompute measurement and allocation after a change to retained state.
    public func invalidateLayout() { effects.invalidateLayout() }
}

/// Draws in content-local cells with the resolved appearance and clip of this allocation.
public struct SurfaceDrawing: ~Copyable {
    fileprivate var canvas: Canvas
    fileprivate let context: ElementPaintContext

    public var size: WidgetSize { context.content.size }
    public var focused: Bool { context.focusedID == context.element.controlID }
    public var role: TextRole { context.element.textRole }

    public func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
        context.resolved(role, state: state)
    }

    public mutating func write(_ text: String, row: Int, column: Int = 0, style: TextStyle? = nil) {
        context.write(text, row: row, column: column, style: style, canvas: &canvas)
    }
}

extension Element {
    /// Installs a retained leaf through the provisional surface contract. IDs scope state to a control.
    public static func retainedSurface(
        _ surface: some RetainedSurface, id: String, focusable: Bool = false, scrollable: Bool = false,
        stateVariant: AnyHashable? = nil,
    ) -> Self {
        .surface(RetainedSurfaceAdapter(content: surface), id: id, focusable: focusable, scrollable: scrollable,
                 retainsState: true, stateVariant: stateVariant)
    }
}

private struct RetainedSurfaceAdapter<Surface: RetainedSurface>: ElementSurface {
    let content: Surface

    var measurementKey: AnyHashable? { content.measurementKey }

    func layoutPreference(vertical: Bool) -> LayoutPreference { content.layoutPreference(vertical: vertical) }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        let measurement = SurfaceMeasurement(width: context.width, theme: context.theme, enabled: context.enabled,
                                             resources: context.resources)
        return content.measure(measurement, state: context.state[Surface.State.self] ?? content.makeState())
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        let allocation = SurfaceAllocation(size: context.size, theme: context.theme, viewportOffset: state.viewport.offset,
                                           revealsContent: context.revealsContent, resources: context.resources)
        var typedState = state[Surface.State.self] ?? content.makeState()
        let placement = content.place(in: allocation, state: &typedState)
        state[Surface.State.self] = typedState
        return RetainedPlacementAdapter(placement: placement)
    }

    func respond(to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext,
                 state: inout SurfaceState) -> UIEventResult? {
        let geometry = (context.geometry as? RetainedInput<Surface.Placement.Input>)?.value
        let input = SurfaceInput(id: context.id, focused: context.focused, theme: context.theme,
                                 submitAction: context.submitID.map(UIAction.activated), geometry: geometry,
                                 resources: context.resources, effects: context)
        var typedState = state[Surface.State.self] ?? content.makeState()
        let result = content.respond(to: event, context: input, state: &typedState)
        state[Surface.State.self] = typedState
        return result
    }
}

private struct RetainedInput<Value>: SurfaceInputGeometry {
    let value: Value
}

private struct RetainedPlacementAdapter<Placement: RetainedSurfacePlacement>: ResolvedSurface {
    let placement: Placement
    var viewport: ResolvedViewport? { placement.viewport }
    var input: (any SurfaceInputGeometry)? { placement.input.map { RetainedInput(value: $0) } }

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        var drawing = SurfaceDrawing(canvas: consume canvas, context: context)
        placement.draw(in: &drawing)
        canvas = drawing.canvas
    }
}
