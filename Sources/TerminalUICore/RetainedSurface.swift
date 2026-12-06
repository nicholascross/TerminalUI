import Foundation

/// Provisional authoring contract for leaves. Measurement and placement must leave application values unchanged.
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

public extension RetainedSurface where State == Void {
    func makeState() {}
}

/// One allocation supplies drawing and the compact input data that can outlive composition.
public protocol RetainedSurfacePlacement {
    associatedtype Input
    var input: Input? { get }
    var viewport: ResolvedViewport? { get }
    static func hit(at mouse: MouseEvent, input: Input, context: SurfaceTargetContext) -> SurfaceHit?
    func draw(in drawing: inout SurfaceDrawing)
}

public extension RetainedSurfacePlacement {
    var viewport: ResolvedViewport? { nil }
    static func hit(at mouse: MouseEvent, input: Input, context: SurfaceTargetContext) -> SurfaceHit? { nil }
}

public extension RetainedSurfacePlacement where Input == Void {
    var input: Void? { nil }
}

/// Local appearance and allocation available when identifying a pointer target.
public struct SurfaceTargetContext {
    public let size: WidgetSize
    public let focused: Bool
    public let theme: Theme

    package init(size: WidgetSize, focused: Bool, theme: Theme) {
        self.size = size
        self.focused = focused
        self.theme = theme
    }
}

public struct SurfaceMeasurement {
    public let width: Int
    public let theme: Theme
    public let enabled: Bool
    public let resources: SurfaceResources
    public let tracksTextSource: Bool
}

public struct SurfaceAllocation {
    public let size: WidgetSize
    public let theme: Theme
    /// Offset requested by input, or the last resolved offset if there is no request.
    public let viewportOffset: Int
    public let revealsContent: Bool
    public let resources: SurfaceResources
    public let tracksTextSource: Bool
}

public struct SurfaceInput<Geometry> {
    public let id: String
    public let focused: Bool
    public let theme: Theme
    public let submitAction: UIAction?
    public let hit: SurfaceHit?
    public let size: WidgetSize?
    public let geometry: Geometry?
    public let resources: SurfaceResources
    public let viewportOffset: Int
    public let viewport: ResolvedViewport?
    fileprivate let context: SurfaceEventContext
    fileprivate let stateType: Any.Type

    public func activation(_ id: String) -> UIAction { activation(id, fallback: id) }

    package func activation(_ id: String, fallback: String) -> UIAction {
        .activated(context.actionID(for: id, fallback: fallback))
    }
    public func invalidateLayout() { context.invalidateLayout() }

    /// Supplies an offset in the units used by this surface's placement.
    public func scroll(to offset: Int) { context.scroll(to: offset) }

    /// Requests primary-button capture during the press callback.
    @discardableResult
    public func capturePointer<State>(_ capture: SurfacePointerCapture<State, Geometry>) -> Bool {
        stateType == State.self && context.capturePointer(capture.erase())
    }
}

/// Changes to retained state can affect a later allocation or viewport.
public struct SurfaceEffects {
    fileprivate let base: SurfaceInputEffects

    public func invalidateLayout() { base.invalidateLayout() }
    public func scroll(to offset: Int) { base.requestedOffset = max(0, offset) }
}

/// Bounds and geometry apply to the current allocation. The clip is in content-local coordinates.
public struct SurfaceCaptureContext<Geometry> {
    public let size: WidgetSize
    public let clip: MouseRect
    public let geometry: Geometry?
    private let scroll: (Int) -> Bool

    fileprivate init(_ placement: CapturedPointerPlacement) {
        size = placement.bounds.size
        clip = placement.clip.translated(column: -placement.bounds.column, row: -placement.bounds.row)
        geometry = placement.geometry?.value as? Geometry
        scroll = placement.scrollEnclosingViewport(by:)
    }

    @discardableResult
    public func scrollEnclosingViewport(by rows: Int) -> Bool { scroll(rows) }
}

public struct SurfacePointerCapture<State, Geometry> {
    private let tracksWheel: Bool
    private let onResolved: Bool
    private let wantsTick: ((SurfaceCaptureContext<Geometry>) -> Bool)?
    private let respond: (SurfaceCaptureEvent, SurfaceCaptureContext<Geometry>?, inout State, SurfaceEffects) -> UIEventResult?

    public init(
        tracksWheel: Bool = false, onResolved: Bool = false,
        wantsTick: ((SurfaceCaptureContext<Geometry>) -> Bool)? = nil,
        respond: @escaping (SurfaceCaptureEvent, SurfaceCaptureContext<Geometry>?, inout State, SurfaceEffects) -> UIEventResult?,
    ) {
        self.tracksWheel = tracksWheel
        self.onResolved = onResolved
        self.wantsTick = wantsTick
        self.respond = respond
    }

    fileprivate func erase() -> SurfaceCapture {
        SurfaceCapture(tracksWheel: tracksWheel, onResolved: onResolved, wantsTick: wantsTick.map { predicate in
            { predicate(SurfaceCaptureContext($0)) }
        }) { event, placement, state, effects in
            guard var value = state[State.self] ?? (() as? State) else { return nil }
            let effect = respond(event, placement.map(SurfaceCaptureContext.init), &value, SurfaceEffects(base: effects))
            if State.self != Void.self { state[State.self] = value }
            return effect
        }
    }
}

/// Draws in content-local cells with the resolved appearance and clip of this allocation.
public struct SurfaceDrawing: ~Copyable {
    fileprivate var canvas: Canvas
    fileprivate let context: ElementPaintContext
    public let containsFocus: Bool

    public var size: WidgetSize { context.content.size }
    public var focused: Bool { context.focusedID != nil && context.focusedID == context.element.controlID }
    public var enabled: Bool { context.active }
    public var theme: Theme { context.theme }
    public var role: TextRole { context.element.textRole }
    public var isModal: Bool { context.element.modalID != nil }
    public var alignment: Alignment? { context.element.alignment }
    public var tracksTextSource: Bool { context.selectionOwner != nil }
    public var visibleRows: Range<Int> {
        let lower = min(size.height, max(0, canvas.visibleRows.lowerBound - context.originY))
        let upper = min(size.height, max(lower, canvas.visibleRows.upperBound - context.originY))
        return lower ..< upper
    }

    public func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
        context.resolved(role, state: state)
    }

    /// Source spans describe the written string in logical source bytes. Composition owns the visible cell map.
    public mutating func write(_ text: String, row: Int, column: Int = 0, style: TextStyle? = nil,
                               width: Int? = nil, source: TextSourceMap? = nil) {
        guard row >= 0, row < size.height, column >= 0, column < size.width else { return }
        let selection = context.selectionOwner.flatMap { owner in source.map { Canvas.SelectionSource(owner: owner, map: $0) } }
        canvas.write(text, x: context.originX + column, y: context.originY + row,
                     style: style ?? resolved(role), clipWidth: min(size.width - column, width ?? size.width),
                     selection: selection)
    }

    /// Associates the last visible source cell with the remaining logical text on this line.
    public mutating func extendSelection(row: Int, through sourceEnd: Int) {
        guard let owner = context.selectionOwner, visibleRows.contains(row) else { return }
        canvas.extendSelection(through: sourceEnd, owner: owner, row: context.originY + row,
                               columns: context.originX ..< context.originX + size.width)
    }

    public mutating func fill(style: TextStyle) {
        canvas.fill(x: context.originX, y: context.originY, width: size.width, height: size.height, style: style)
    }

    mutating func imagePreview(_ preview: ImagePreviewSurface, resources: SurfaceResources) {
        let fittedBounds = WidgetSize(width: min(size.width, preview.size.width), height: min(size.height, preview.size.height))
        guard fittedBounds.width > 0, fittedBounds.height > 0 else { return }
        let bounds = MouseRect(column: context.originX, row: context.originY, width: fittedBounds.width, height: fittedBounds.height)
        let style = resolved(role)
        canvas.fill(x: bounds.column, y: bounds.row, width: bounds.width, height: bounds.height, style: style)
        if preview.mode != .native, resources.samplesImages {
            let cache = resources.shared(SampledImageCache.self, create: SampledImageCache.init)
            if let image = cache.sample(preview.png, within: fittedBounds, cellAspect: resources.imageCellAspect ?? SampledImage.defaultCellAspect) {
                drawSamples(image, background: style.reversed ? style.foreground : style.background)
            } else {
                write(preview.altText, row: bounds.height / 2, style: style, width: bounds.width)
            }
        } else {
            write(preview.altText, row: bounds.height / 2, style: style, width: bounds.width)
        }
        if preview.mode != .sampled, preview.png.hasPNGSignature {
            canvas.registerImage(ImagePlacement(png: preview.png, bounds: bounds, style: style))
        }
    }

    private mutating func drawSamples(_ image: SampledImage, background: TextStyle.Color) {
        let columns = (0 ..< image.size.width).clamped(to: max(0, -context.originX) ..< max(0, canvas.width - context.originX))
        for row in visibleRows.clamped(to: 0 ..< image.size.height) {
            let start = row * 2 * image.size.width
            for column in columns {
                let top = image.pixels[start + column].over(background)
                let bottom = image.pixels[start + image.size.width + column].over(background)
                write("▀", row: row, column: column, style: TextStyle(foreground: top, background: bottom))
            }
        }
    }

    public mutating func horizontalStroke(_ glyph: String, columns: Range<Int>, row: Int, style: TextStyle) {
        let local = columns.clamped(to: 0 ..< size.width)
        guard visibleRows.contains(row), !local.isEmpty, let character = glyph.first,
              CellWidth.isSafe(character), CellWidth.width(of: character) == 1,
              glyph.index(after: glyph.startIndex) == glyph.endIndex else { return }
        canvas.drawHorizontalStroke(glyph, columns: (context.originX + local.lowerBound) ..< (context.originX + local.upperBound),
                                    row: context.originY + row, style: style)
    }

    /// A stroke is joinable only while the requested span remains visible in composition.
    public func horizontalStrokeStyle(columns: Range<Int>, row: Int) -> TextStyle? {
        guard !columns.isEmpty, columns.lowerBound >= 0, columns.upperBound <= size.width, visibleRows.contains(row) else { return nil }
        let translated = (context.originX + columns.lowerBound) ..< (context.originX + columns.upperBound)
        let canvasRow = context.originY + row
        guard canvas.hasHorizontalStroke(columns: translated, row: canvasRow) else { return nil }
        return canvas.cell(atX: translated.lowerBound, y: canvasRow)?.style
    }

    public func background(column: Int, row: Int) -> TextStyle.Color? {
        guard column >= 0, column < size.width, visibleRows.contains(row) else { return nil }
        return canvas.cell(atX: context.originX + column, y: context.originY + row)?.style.background
    }

    package static func draw(in canvas: inout Canvas, context: ElementPaintContext, containsFocus: Bool = false,
                             _ body: (inout SurfaceDrawing) -> Void) {
        var drawing = SurfaceDrawing(canvas: consume canvas, context: context, containsFocus: containsFocus)
        body(&drawing)
        canvas = drawing.canvas
    }
}

extension Element {
    /// Installs a leaf through the provisional shared authoring contract.
    /// A control ID enables retained state and input. A passive leaf can omit it.
    public static func retainedSurface(
        _ surface: some RetainedSurface, id: String? = nil, focusable: Bool = false, scrollable: Bool = false,
        stateVariant: AnyHashable? = nil,
    ) -> Self {
        .surface(surface, id: id, focusable: focusable, scrollable: scrollable,
                 retainsState: true, stateVariant: stateVariant)
    }
}

/// The engine retains component-defined values by control address and surface type.
package struct SurfaceState {
    package var viewport = ViewportState()
    private var value: Any?

    package init() {}

    package var isEmpty: Bool { value == nil && viewport == ViewportState() }

    fileprivate subscript<Value>(type: Value.Type) -> Value? {
        get { value as? Value }
        set { value = newValue }
    }
}

/// Stores arbitrary conforming declarations. Calls open only the type used by each surface.
package struct SurfaceImplementation {
    private let declaration: any RetainedSurface
    let type: ObjectIdentifier

    init<Surface: RetainedSurface>(_ content: Surface) {
        declaration = content
        type = ObjectIdentifier(Surface.self)
    }

    func value<T>(as type: T.Type) -> T? { declaration as? T }

    package func hasSameMeasurement(as other: Self) -> Bool {
        guard type == other.type, let key = declaration.measurementKey else { return false }
        return key == other.declaration.measurementKey
    }

    package func layoutPreference(_ vertical: Bool) -> LayoutPreference { declaration.layoutPreference(vertical: vertical) }

    package func measure(_ context: SurfaceMeasureContext) -> WidgetSize {
        func measure<Surface: RetainedSurface>(_ surface: Surface) -> WidgetSize {
            let measurement = SurfaceMeasurement(width: context.width, theme: context.theme, enabled: context.enabled,
                                                 resources: context.resources, tracksTextSource: context.tracksTextSource)
            return surface.measure(measurement, state: context.state[Surface.State.self] ?? surface.makeState())
        }
        return measure(declaration)
    }

    package func place(_ context: SurfacePlacementContext, _ state: inout SurfaceState) -> ResolvedSurface {
        func place<Surface: RetainedSurface>(_ surface: Surface) -> ResolvedSurface {
            let allocation = SurfaceAllocation(size: context.size, theme: context.theme, viewportOffset: state.viewport.offset,
                                               revealsContent: context.revealsContent, resources: context.resources,
                                               tracksTextSource: context.tracksTextSource)
            var value = state[Surface.State.self] ?? surface.makeState()
            let placement = surface.place(in: allocation, state: &value)
            if Surface.State.self != Void.self { state[Surface.State.self] = value }
            return ResolvedSurface(placement)
        }
        return place(declaration)
    }

    package func respond(to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext,
                         state: inout SurfaceState) -> UIEventResult? {
        func respond<Surface: RetainedSurface>(_ surface: Surface) -> UIEventResult? {
            let input = SurfaceInput(id: context.id, focused: context.focused, theme: context.theme,
                                     submitAction: context.submitID.map(UIAction.activated), hit: hit, size: context.size,
                                     geometry: context.geometry?.value as? Surface.Placement.Input,
                                     resources: context.resources, viewportOffset: state.viewport.offset,
                                     viewport: state.viewport.resolved, context: context, stateType: Surface.State.self)
            var value = state[Surface.State.self] ?? surface.makeState()
            let result = surface.respond(to: event, context: input, state: &value)
            if Surface.State.self != Void.self { state[Surface.State.self] = value }
            return result
        }
        return respond(declaration)
    }
}

package struct SurfaceInputGeometry {
    fileprivate let value: Any
    private let target: (Any, MouseEvent, SurfaceTargetContext) -> SurfaceHit?

    fileprivate init<P: RetainedSurfacePlacement>(_ type: P.Type, input: P.Input) {
        value = input
        target = { value, mouse, context in
            guard let input = value as? P.Input else { return nil }
            return P.hit(at: mouse, input: input, context: context)
        }
    }

    package func hit(at mouse: MouseEvent, context: SurfaceTargetContext) -> SurfaceHit? { target(value, mouse, context) }
}

package struct ResolvedSurface {
    private let placement: any RetainedSurfacePlacement

    fileprivate init(_ placement: any RetainedSurfacePlacement) { self.placement = placement }

    package var viewport: ResolvedViewport? { placement.viewport }
    package var input: SurfaceInputGeometry? {
        func input<P: RetainedSurfacePlacement>(of placement: P) -> SurfaceInputGeometry? {
            placement.input.map { SurfaceInputGeometry(P.self, input: $0) }
        }
        return input(of: placement)
    }

    package func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        SurfaceDrawing.draw(in: &canvas, context: context) { placement.draw(in: &$0) }
    }
}
