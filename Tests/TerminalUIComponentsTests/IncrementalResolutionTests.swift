@testable import TerminalUI
import TerminalUIBridge
import TerminalUIEngine
@testable import TerminalUIRuntime
import Testing

@MainActor
struct IncrementalResolutionTests {
    @Test func focusReusesTheDocumentBodyAllocationAndVisibleCells() throws {
        let probe = ResolutionProbe()
        let engine = UIEngine()
        let host = TerminalHost(configuration: .init(mouseEnabled: true), engine: engine)
        let app = ComponentApplication(root: RetainedScreen(probe: probe), schedule: { _ in })
        func preview() -> [String] { host.preview(app, width: 52, height: 8) }
        let initial = preview()
        let before = engine.metrics
        let draws = probe.paint.draws
        #expect(draws > 0)
        let bodies = probe.documentBodies
        let right = try #require(app.context.focusTarget(TestPane.right))
        #expect(app.context.focus(right))
        let focused = preview()
        #expect(focused[1].contains("Focus: right"))
        #expect(focused[0].contains(">[Right]"))
        #expect(probe.documentBodies == bodies)
        #expect(probe.paint.draws == draws)
        #expect(engine.metrics.reconciliations - before.reconciliations < 40)
        #expect(engine.metrics.placementBuilds - before.placementBuilds <= 3)
        #expect(engine.metrics.spatialIndexBuilds - before.spatialIndexBuilds <= 2)

        host.handleInput(.key(.altCharacter("r")), source: app)
        let afterFocus = engine.metrics
        #expect(preview() == focused)
        #expect(engine.metrics.paints == afterFocus.paints)
        #expect(engine.metrics.reconciliations == afterFocus.reconciliations)

        let left = try #require(initial[0].range(of: "[Left]"))
        let column = initial[0].distance(from: initial[0].startIndex, to: left.lowerBound)
        host.handleInput(.mouse(.init(.press, column: column, row: 0)), source: app)
        host.handleInput(.mouse(.init(.release, column: column, row: 0)), source: app)
        #expect(preview() == initial)
        #expect(probe.documentBodies == bodies)
        #expect(probe.paint.draws == draws)
    }

    @Test func independentDescendantAndEnvelopeUpdatesKeepTheBodyAndRefreshActions() throws {
        let probe = ResolutionProbe()
        let app = ApplicationHarness(root: RetainedScreen(probe: probe))
        _ = app.preview(width: 52, height: 8)
        let parent = try #require(probe.highlight)
        let child = try #require(probe.counter)
        let caption = try #require(probe.caption)
        let documentBodies = probe.documentBodies
        let childBodies = probe.counterBodies

        app.transaction {
            parent.wrappedValue = true
            child.wrappedValue = 9
        }
        let updated = app.preview(width: 52, height: 8)
        #expect(updated[0].contains("Count 9"))
        #expect(probe.documentBodies == documentBodies)
        #expect(probe.counterBodies == childBodies + 1)

        caption.wrappedValue = "new"
        #expect(app.preview(width: 52, height: 8).joined().contains("Doc new"))
        #expect(probe.documentBodies == documentBodies + 1)
        let action = try #require(app.context.focusTarget(TestPane.doc))
        #expect(app.context.focus(action))
        app.send(.enter)
        #expect(probe.actionCaptures == ["new"])

        app.invalidate()
        _ = app.preview(width: 52, height: 8)
        #expect(probe.documentBodies == documentBodies + 2)
    }
}

private enum TestPane: String { case left, right, doc }

@MainActor
private final class ResolutionProbe {
    var documentBodies = 0
    var counterBodies = 0
    var highlight: Binding<Bool>?
    var counter: Binding<Int>?
    var caption: Binding<String>?
    var actionCaptures: [String] = []
    let paint = PaintWork()
}

@TerminalComponent
private struct RetainedScreen: TerminalView {
    let probe: ResolutionProbe
    @State private var caption = "initial"
    @State private var highlight = false
    @ApplicationContext private var application

    var body: some TerminalView {
        let _ = { probe.caption = $caption; probe.highlight = $highlight }()
        let focus = application.focusedValue(of: TestPane.self) ?? .left
        Row {
            Column {
                Row {
                    Button("Left").focusTarget(TestPane.left).initialFocus().onActivate {}
                    Button("Right").focusTarget(TestPane.right)
                        .onActivate { application.focus(TestPane.right) }
                        .keyboardShortcut(.altCharacter("r"))
                }
                TerminalUI.Text("Focus: \(focus.rawValue)")
            }
            .width(.fixed(24))
            RetainedDocument(caption: caption, probe: probe)
                .bold(highlight)
                .width(.fixed(28))
        }
    }
}

private struct RetainedDocument: EquatableTerminalView {
    let caption: String
    let probe: ResolutionProbe

    func hasSameInputs(as previous: Self) -> Bool { caption == previous.caption && probe === previous.probe }

    var body: some TerminalView {
        let _ = { probe.documentBodies += 1 }()
        Column {
            Counter(probe: probe)
            Button("Doc \(caption)").focusTarget(TestPane.doc).onActivate { probe.actionCaptures.append(caption) }
            ScrollView(id: "document") {
                Column {
                    EngineContent(.retainedSurface(PaintMarker(work: probe.paint)))
                    for index in 0..<1_000 { TerminalUI.Text("Row \(index)") }
                }
            }
        }
    }
}

@TerminalComponent
private struct Counter: TerminalView {
    let probe: ResolutionProbe
    @State private var value = 0

    var body: some TerminalView {
        probe.counter = $value
        probe.counterBodies += 1
        return TerminalUI.Text("Count \(value)")
    }
}

private final class PaintWork { var draws = 0 }

private struct PaintMarker: RetainedSurface, RetainedSurfacePlacement {
    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }
    let work: PaintWork
    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize { WidgetSize(width: 1, height: 1) }
    func draw(in drawing: inout SurfaceDrawing) { work.draws += 1 }
}
