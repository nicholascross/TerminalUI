struct ButtonSurface: ElementSurface, ResolvedSurface, SurfaceInputGeometry {
    let title: String

    var measurementKey: AnyHashable? { title }

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        WidgetSize(width: CellWidth.length(of: title) + 3 + (context.enabled ? 0 : 11), height: 1)
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface { self }

    var input: (any SurfaceInputGeometry)? { self }

    func hit(at mouse: MouseEvent) -> SurfaceHit? { SurfaceHit(id: "", matchesRelease: true) }

    func respond(
        to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        switch event {
        case .key(.enter), .key(.character(" ")):
            return .rebuild(action: .activated(context.id))
        case let .mouse(mouse) where mouse.kind == .release:
            return .rebuild(action: .activated(context.id))
        default:
            return nil
        }
    }

    func draw(in canvas: inout Canvas, context: ElementPaintContext) {
        let role: TextRole = context.element.textRole == .normal ? .action : context.element.textRole
        let focused = context.focusedID == context.element.controlID
        let text = "\(focused ? ">" : " ")[\(title)]\(context.active ? "" : " (disabled)")"
        context.write(text, row: 0, style: context.resolved(role, state: focused ? .focused : nil), canvas: &canvas)
    }
}
