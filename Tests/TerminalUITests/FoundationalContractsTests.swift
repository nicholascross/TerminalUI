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

    @Test func `zero assigned height excludes descendants and modal authority on first render and after resize`() {
        let conditional = Element.layout(WidthDependentLayout(), children: [
            .dialog(id: "dialog", title: "Modal", content: .button("Inside", id: "inside")),
            .button("Available", id: "available"),
        ])
        let root = Element.layout(CollapsingLayout(), children: [
            conditional, .button("Outside", id: "outside"),
        ])
        for priorWidth in [nil, 12, 30] as [Int?] {
            let engine = UIEngine()
            if let priorWidth {
                _ = engine.renderGrid(root, width: priorWidth, height: 6)
                _ = engine.repaintGrid(width: 8, height: 6)
            } else {
                _ = engine.renderGrid(root, width: 8, height: 6)
            }
            #expect(engine.focusedID == "outside")
            #expect(!engine.focus("inside", in: root))
            #expect(!engine.focus("available", in: root))
            #expect(engine.handle(.enter, in: root) == .activated("outside"))
        }
    }

    @Test @MainActor func `host observes allocation-valid focus even after a provisional request`() {
        let engine = TerminalHost()
        let source = FocusPresentation(root: Element.layout(WidthDependentLayout(), children: [
            .button("Conditional", id: "conditional"), .button("Available", id: "available"),
        ]), host: engine)
        engine.connect(source)
        #expect(engine.focus("conditional", in: source.root))
        #expect(source.observations.isEmpty)
        _ = engine.preview(source, width: 12, height: 3)
        #expect(source.observations == ["available"])
    }

    @Test func `a capture invalidated by placement feedback completes rollback before publishing`() {
        let observations = DragObservations()
        observations.resizeOnResolution = true
        let drag = Element.retainedSurface(DragSurface(observations: observations), id: "drag")
        let root = Element.layout(OmitsTallChild(), children: [drag, .button("Below", id: "below")])
        let engine = UIEngine()
        let initial = engine.renderGrid(root, width: 12, height: 3)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        #expect(engine.repaintGrid(width: 12, height: 3) == initial)
        #expect(observations.resolvedHeights == [1])
        #expect(observations.cancelled == 1)
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 0)).action == nil)
    }

    @Test func `captured surfaces can remeasure with retained state and repaint within stable ancestors`() {
        let observations = DragObservations()
        let drag = Element.retainedSurface(DragSurface(observations: observations), id: "drag")
        let unchanged = Element.retainedSurface(PaintCounter(observations: observations)).width(.fixed(8))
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

private struct CollapsingLayout: ElementLayout {
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        .init(width: proposal.width ?? 30, height: proposal.height ?? 6)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        [.init(index: 0, x: 0, y: 0, size: .init(width: size.width, height: size.width < 10 ? 0 : size.height - 1)),
         .init(index: 1, x: 0, y: size.height - 1, size: .init(width: size.width, height: 1))]
    }
}

private struct OmitsTallChild: ElementLayout {
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        .init(width: 12, height: 3)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        let fallback = LayoutPlacement(index: 1, x: 0, y: 2, size: .init(width: size.width, height: 1))
        if subviews[0].sizeThatFits(.init(width: size.width)).height > 1 { return [fallback] }
        return [.init(index: 0, x: 0, y: 0, size: .init(width: size.width, height: 1)), fallback]
    }
}

@MainActor
private final class FocusPresentation: TerminalPresentationSource {
    let root: Element
    private unowned let host: TerminalHost
    private(set) var observations: [String?] = []
    let hasPendingUpdates = false
    let revision: UInt64 = 1

    init(root: Element, host: TerminalHost) {
        self.root = root
        self.host = host
    }

    func connect(_ services: PresentationServices) {}
    func resolve(invalidateRoot: Bool) -> Element { root }
    func handle(_ action: UIAction) {}
    func focusDidChange(_ target: ScopedFocusTarget?) { observations.append(host.focusedID) }
}

private final class DragObservations {
    var resolvedHeights: [Int] = []
    var resizeOnResolution = false
    var siblingPaints = 0
    var cancelled = 0
    var releasedAt: Int?
}

private struct DragSurface: RetainedSurface {
    let observations: DragObservations

    func makeState() -> Int { 1 }

    func measure(_ context: SurfaceMeasurement, state: Int) -> WidgetSize { .init(width: 6, height: state) }

    func place(in context: SurfaceAllocation, state: inout Int) -> Paint { Paint() }

    func respond(to event: TerminalEvent, context: SurfaceInput<Void>, state: inout Int) -> UIEventResult? {
        guard case .mouse(let press) = event, press.kind == .press else { return nil }
        let startingHeight = state
        context.capturePointer(SurfacePointerCapture<Int, Void>(onResolved: true, wantsTick: { $0.size.height == 3 }) {
            event, live, state, effects in
            switch event {
            case let .mouse(mouse) where mouse.kind == .drag:
                state = min(4, max(1, mouse.row + 1))
                effects.invalidateLayout()
                return .repaint
            case let .mouse(mouse) where mouse.kind == .release:
                observations.releasedAt = mouse.column
                return .rebuild(action: .activated("drag"))
            case .cancelled:
                observations.cancelled += 1
                if state != startingHeight {
                    state = startingHeight
                    effects.invalidateLayout()
                }
                return nil
            case .tick:
                return .repaint
            case .resolved:
                if let live { observations.resolvedHeights.append(live.size.height) }
                if observations.resizeOnResolution {
                    state = 2
                    effects.invalidateLayout()
                }
                return nil
            default:
                return nil
            }
        })
        return .repaint
    }

    struct Paint: RetainedSurfacePlacement {
        typealias Input = Void

        func draw(in drawing: inout SurfaceDrawing) {
            drawing.write("drag", row: 0, style: drawing.resolved(.normal))
        }
    }
}

private struct PaintCounter: RetainedSurface, RetainedSurfacePlacement {
    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }
    let observations: DragObservations
    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize { .init(width: 8, height: 1) }
    func draw(in drawing: inout SurfaceDrawing) { observations.siblingPaints += 1 }
}
