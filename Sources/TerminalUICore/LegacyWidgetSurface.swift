/// Compatibility with the widget's writable local canvas and conservative event responses.
struct LegacyWidgetSurface: RetainedSurface {
    typealias State = Void

    let widget: any CustomWidget

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        widget.measure(context: WidgetMeasureContext(width: context.width, theme: context.theme))
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Placement {
        Placement(widget: widget)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<any CustomWidget>, state: inout Void) -> UIEventResult? {
        let response: WidgetResponse
        switch event {
        case let .key(key):
            response = widget.respond(to: key, context: .init(focused: context.focused, theme: context.theme))
        case let .mouse(mouse):
            guard let size = context.size else { return nil }
            if mouse.kind == .press, context.hit == nil { return .rebuild(action: nil) }
            response = widget.respond(to: mouse, context: .init(size: size, focused: context.focused, theme: context.theme))
        }
        switch response {
        case .unhandled: return nil
        case .consumed: return .rebuild(action: nil)
        case let .action(action):
            guard let oldID = widget.id else { return .rebuild(action: action) }
            let translated: UIAction = switch action {
            case let .selectionChanged(control, value) where control == oldID: .selectionChanged(context.id, value)
            case let .textChanged(control, value) where control == oldID: .textChanged(context.id, value)
            case let .activated(id):
                context.activation(id, fallback: id == oldID ? context.id : id)
            default: action
            }
            return .rebuild(action: translated)
        }
    }

    struct Placement: RetainedSurfacePlacement {
        let widget: any CustomWidget
        var input: (any CustomWidget)? { widget }

        static func hit(at mouse: MouseEvent, input: any CustomWidget, context: SurfaceTargetContext) -> SurfaceHit? {
            input.mouseTarget(at: mouse, context: .init(size: context.size, focused: context.focused, theme: context.theme))
                .map { SurfaceHit(id: $0, matchesRelease: true) }
        }

        func draw(in drawing: inout SurfaceDrawing) { drawing.drawLegacyWidget(widget) }
    }
}
