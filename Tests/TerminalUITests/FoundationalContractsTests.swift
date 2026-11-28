import TerminalUICore
import TerminalUIEngine
import Testing

struct FoundationalContractsTests {
    @Test func `allocation omission removes focus and shortcuts while viewport clipping preserves focus`() {
        var omitted = Element.button("Conditional", id: "conditional")
        omitted.scopeKeyActions = [(.altCharacter("x"), .activated("conditional"))]
        let root = Element.layout(WidthDependentLayout(), children: [
            omitted, .button("Available", id: "available"),
        ])
        let engine = UIEngine()
        #expect(engine.render(root, width: 12, height: 3)[0].contains("Available"))
        #expect(engine.focusedID == "available")
        #expect(!engine.focus("conditional", in: root))
        #expect(engine.handle(.altCharacter("x"), in: root) == .unhandledKey(.altCharacter("x")))
        _ = engine.handle(.tab, in: root)
        #expect(engine.focusedID == "available")

        _ = engine.repaintGrid(width: 30, height: 3)
        #expect(engine.focus("conditional", in: root))
        #expect(engine.handle(.altCharacter("x"), in: root) == .activated("conditional"))
        _ = engine.repaintGrid(width: 12, height: 3)
        #expect(engine.focusedID == "available")

        let nested = Element.scrollView(id: "nested", content: .column([
            .paragraph(String(repeating: "Header\n", count: 6)),
            root.height(.fixed(3)),
        ]))
        _ = engine.render(nested, width: 12, height: 2)
        #expect(!engine.focus("conditional", in: nested))
        #expect(engine.focus("available", in: nested))
        #expect(engine.repaintGrid(width: 12, height: 2).lines.joined().contains(">[Available]"))

        let document = Element.scrollView(id: "scroll", content: .column(
            (0 ..< 10).map { .button("Entry \($0)", id: "entry\($0)") }
        ))
        _ = engine.render(document, width: 20, height: 2)
        #expect(engine.focus("entry9", in: document))
        #expect(engine.repaintGrid(width: 20, height: 2).lines.last?.contains(">[Entry 9]") == true)
    }

    @Test func `an omitted modal releases scope and takes it again when placed`() {
        let root = Element.layout(WidthDependentLayout(), children: [
            .dialog(id: "dialog", title: "Modal", content: .button("Inside", id: "inside")),
            .button("Base", id: "base"),
        ])
        let engine = UIEngine()
        _ = engine.render(root, width: 12, height: 5)
        #expect(engine.focusedID == "base")
        #expect(engine.handle(.enter, in: root) == .activated("base"))
        _ = engine.repaintGrid(width: 30, height: 5)
        #expect(engine.focusedID == "inside")
        #expect(engine.handle(.escape, in: root) == .dismissRequested("dialog"))
        _ = engine.repaintGrid(width: 12, height: 5)
        #expect(engine.focusedID == "base")
    }

    @Test func `captured surfaces can remeasure with retained state and repaint within stable ancestors`() {
        let observations = DragObservations()
        let drag = Element.surface(DragSurface(observations: observations), id: "drag", retainsState: true)
        let unchanged = Element.custom(PaintCounter(observations: observations)).width(.fixed(8))
        let root = Element.row([.column([drag, .text("below")]).width(.fixed(8)), unchanged])
        let engine = UIEngine()
        let size = WidgetSize(width: 24, height: 6)
        let initial = engine.renderGrid(root, width: size.width, height: size.height)
        let oldPaints = observations.siblingPaints

        #expect(engine.handleMouseEvent(.init(.press, column: 1, row: 0)) == .repaint)
        engine.prepareMouseInput(width: size.width, height: size.height)
        #expect(engine.handleMouseEvent(.init(.drag, column: 18, row: 2)) == .repaint)
        engine.prepareMouseInput(width: size.width, height: size.height)
        #expect(engine.wantsPointerTick)
        #expect(observations.resolvedHeights.last == 3)
        #expect(engine.tickPointer() == .repaint)
        let moved = engine.repaintGrid(width: size.width, height: size.height)
        #expect(moved.lines[3].hasPrefix("below"))
        #expect(observations.siblingPaints == oldPaints)
        #expect(engine.handle(.escape, in: root) == nil)
        #expect(observations.cancelled == 1)
        #expect(engine.repaintGrid(width: size.width, height: size.height) == initial)
        #expect(!engine.wantsPointerTick)

        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        engine.prepareMouseInput(width: size.width, height: size.height)
        let release = engine.handleMouseEvent(.init(.release, column: Int.max, row: 5))
        #expect(release.action == .activated("drag"))
        #expect(observations.releasedAt == Int.max)
    }
}

private struct WidthDependentLayout: ElementLayout {
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        .init(width: proposal.width ?? 30, height: proposal.height ?? 5)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        if size.width >= 20 {
            return [.init(index: 1, x: 0, y: 0, size: .init(width: 12, height: 1)),
                    .init(index: 0, x: 12, y: 0, size: .init(width: size.width - 12, height: size.height))]
        }
        return [.init(index: 1, x: 0, y: 0, size: size)]
    }
}

private final class DragObservations {
    var resolvedHeights: [Int] = []
    var siblingPaints = 0
    var cancelled = 0
    var releasedAt: Int?
}

private struct DragSurface: ElementSurface {
    let observations: DragObservations

    func measure(_ context: SurfaceMeasureContext, memo: inout SurfaceLayoutMemo) -> WidgetSize {
        .init(width: 6, height: context.state[Int.self] ?? 1)
    }

    func place(in context: SurfacePlacementContext, state: inout SurfaceState, memo: inout SurfaceLayoutMemo) -> any ResolvedSurface {
        Paint()
    }

    func respond(
        to event: TerminalEvent, hit: SurfaceHit?, context: SurfaceEventContext, state: inout SurfaceState,
    ) -> UIEventResult? {
        guard case .mouse(let press) = event, press.kind == .press else { return nil }
        let startingHeight = state[Int.self]
        context.capturePointer(.init(onResolved: true, wantsTick: { $0.bounds.height == 3 }) { event, live, state, effects in
            switch event {
            case let .mouse(mouse) where mouse.kind == .drag:
                state[Int.self] = min(4, max(1, mouse.row + 1))
                effects.invalidateLayout()
                return .repaint
            case let .mouse(mouse) where mouse.kind == .release:
                observations.releasedAt = mouse.column
                return .rebuild(action: .activated("drag"))
            case .cancelled:
                observations.cancelled += 1
                if state[Int.self] != startingHeight {
                    state[Int.self] = startingHeight
                    effects.invalidateLayout()
                }
                return nil
            case .tick:
                return .repaint
            case .resolved:
                if let live { observations.resolvedHeights.append(live.bounds.height) }
                return nil
            default:
                return nil
            }
        })
        return .repaint
    }

    private struct Paint: ResolvedSurface {
        func draw(in canvas: inout Canvas, context: ElementPaintContext) {
            context.write("drag", row: 0, style: context.resolved(.normal), canvas: &canvas)
        }
    }
}

private struct PaintCounter: CustomWidget {
    let observations: DragObservations
    var id: String? { nil }
    var isFocusable: Bool { false }
    func measure(context: WidgetMeasureContext) -> WidgetSize { .init(width: 8, height: 1) }
    func draw(in canvas: inout Canvas, context: WidgetDrawContext) { observations.siblingPaints += 1 }
}
