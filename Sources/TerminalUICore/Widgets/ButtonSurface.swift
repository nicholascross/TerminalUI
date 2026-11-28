struct ButtonSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    let title: String

    var measurementKey: AnyHashable? { title }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: CellWidth.length(of: title) + 3 + (context.enabled ? 0 : 11), height: 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    var input: String? { "" }

    static func hit(at mouse: MouseEvent, input: String, context: SurfaceTargetContext) -> SurfaceHit? {
        SurfaceHit(id: input, matchesRelease: true)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<String>, state: inout Void) -> UIEventResult? {
        switch event {
        case .key(.enter), .key(.character(" ")):
            return .rebuild(action: .activated(context.id))
        case let .mouse(mouse) where mouse.kind == .release:
            return .rebuild(action: .activated(context.id))
        default:
            return nil
        }
    }

    func draw(in drawing: inout SurfaceDrawing) {
        let role = drawing.role == .normal ? .action : drawing.role
        let text = "\(drawing.focused ? ">" : " ")[\(title)]\(drawing.enabled ? "" : " (disabled)")"
        drawing.write(text, row: 0, style: drawing.resolved(role, state: drawing.focused ? .focused : nil))
    }
}
