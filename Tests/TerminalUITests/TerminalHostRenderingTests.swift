import TerminalUIEngine
@testable import TerminalUIRendering
@testable import TerminalUIRuntime
import Testing

@MainActor
struct TerminalHostRenderingTests {
    private let size = TerminalSize(columns: 20, rows: 2)

    @Test func `scroll keys repaint without view calls or new measurements including at limits`() throws {
        let engine = UIEngine()
        let host = TerminalHost(engine: engine)
        let probe = HostWidgetProbe()
        let root = Element.scrollView(id: "scroll", content: .column([
            .retainedSurface(HostMeasuredWidget(probe: probe), id: "widget", focusable: true),
            .paragraph("one\ntwo\nthree\nfour\nfive"),
        ]))
        let app = HostTestApplication { root }
        let initial = try #require(host.renderIfNeeded(app, size: size))
        #expect(app.viewCalls == 1)
        let measurements = probe.measurements
        let layouts = engine.textLayoutCount
        let cases: [(KeyEvent, [String])] = [
            (.up, ["widget", "one"]), (.home, ["widget", "one"]), (.down, ["one", "two"]),
            (.pageDown, ["three", "four"]), (.end, ["four", "five"]), (.down, ["four", "five"]),
            (.pageUp, ["two", "three"]), (.up, ["one", "two"]), (.home, ["widget", "one"]),
        ]
        for (key, lines) in cases {
            host.handleInput(key, application: app)
            let frame = try #require(host.renderIfNeeded(app, size: size))
            #expect(frame.lines == lines.map { $0 + String(repeating: " ", count: size.columns - $0.count) })
            #expect(app.viewCalls == 1)
            #expect(app.actions.isEmpty)
            #expect(probe.measurements == measurements)
            #expect(engine.textLayoutCount == layouts)
            #expect(host.renderIfNeeded(app, size: size) == nil)
        }
        #expect(host.renderIfNeeded(app, size: size) == nil)
        host.handleInput(.home, application: app)
        #expect(host.renderIfNeeded(app, size: size) == initial)
        host.handleInput(.down, application: app)
        host.handleInput(.down, application: app)
        #expect(try #require(host.renderIfNeeded(app, size: size)).lines[0].hasPrefix("two"))
        #expect(app.viewCalls == 1)
    }

    @Test func `actions and focus rebuild before the next event in a batch`() throws {
        let host = TerminalHost()
        let app = HostTestApplication { .textField(id: "draft", value: "") }
        app.makeView = { .textField(id: "draft", value: app.value) }
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.handleInput(.character("a"), application: app)
        host.handleInput(.character("b"), application: app)
        let frame = try #require(host.renderIfNeeded(app, size: size))
        #expect(app.actions == [.textChanged("draft", "a"), .textChanged("draft", "ab")])
        #expect(frame.lines[0].hasPrefix("ab"))
        #expect(app.viewCalls == 3)

        let focused = HostTestApplication { .text("unused") }
        focused.onFocus = { if $0 == "button" { host.invalidate() } }
        focused.makeView = {
            .column([
                .scrollView(id: "scroll", content: .paragraph("one\ntwo\nthree\nfour")).height(.fixed(2)),
                .button(host.focusedID ?? "none", id: "button"),
            ])
        }
        host.invalidate()
        _ = host.renderIfNeeded(focused, size: TerminalSize(columns: 20, rows: 3))
        host.handleInput(.tab, application: focused)
        host.handleInput(.enter, application: focused)
        let focusedFrame = try #require(host.renderIfNeeded(focused, size: TerminalSize(columns: 20, rows: 3)))
        #expect(focused.actions == [.activated("button")])
        #expect(host.focusedID == "button")
        #expect(focusedFrame.lines[2].hasPrefix(">[button]"))
        #expect(focused.viewCalls == 3)
    }

    @Test(arguments: [false, true], [false, true])
    func `focus repaints controls and lets raw apps request a rebuild`(usesMouse: Bool, requestsRebuild: Bool) throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: usesMouse))
        let size = TerminalSize(columns: 20, rows: 3)
        var caption = "none"
        var notifications: [String?] = []
        let app = HostTestApplication {
            .column([.button("First", id: "first"), .button("Second", id: "second"), .text("Focus: \(caption)")])
        }
        app.onFocus = { id in
            notifications.append(id)
            guard requestsRebuild, let id, id != caption else { return }
            caption = id
            host.invalidate()
        }
        let initial = try #require(host.renderIfNeeded(app, size: size))
        #expect(initial.lines[0].hasPrefix(">[First]"))
        #expect(initial.lines[2].hasPrefix(requestsRebuild ? "Focus: first" : "Focus: none"))
        if usesMouse {
            host.handleInput(.mouse(.init(.press, column: 2, row: 1)), application: app)
        } else {
            host.handleInput(.tab, application: app)
        }
        let frame = try #require(host.renderIfNeeded(app, size: size))
        #expect(frame.lines[0].hasPrefix(" [First]"))
        #expect(frame.lines[1].hasPrefix(">[Second]"))
        #expect(frame.lines[2].hasPrefix(requestsRebuild ? "Focus: second" : "Focus: none"))
        #expect(notifications == ["first", "second"])
        #expect(app.viewCalls == (requestsRebuild ? 3 : 1))
        #expect(app.actions.isEmpty)
    }

    @Test func `invalidation resize theme visibility and reset rebuild and coalesce`() throws {
        let host = TerminalHost()
        let root = Element.scrollView(id: "scroll", content: .paragraph("one\ntwo\nthree\nfour").id("tail"))
        let app = HostTestApplication { root }
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.invalidate()
        host.invalidate()
        host.handleInput(.down, application: app)
        #expect(host.renderIfNeeded(app, size: size)?.lines[0].hasPrefix("two") == true)
        #expect(app.viewCalls == 2)
        let larger = TerminalSize(columns: 24, rows: 3)
        host.deliver(.resized(larger), to: app)
        #expect(host.renderIfNeeded(app, size: larger)?.lines.count == 3)
        #expect(app.viewCalls == 3)
        #expect(app.actions == [.resized(larger)])
        host.theme = .dark
        _ = try #require(host.renderIfNeeded(app, size: larger))
        #expect(app.viewCalls == 4)
        #expect(host.focus("scroll", in: root))
        _ = try #require(host.renderIfNeeded(app, size: larger))
        #expect(app.viewCalls == 4)
        host.keepVisible("tail")
        _ = try #require(host.renderIfNeeded(app, size: larger))
        #expect(app.viewCalls == 5)
        host.resetState(for: "scroll")
        _ = try #require(host.renderIfNeeded(app, size: larger))
        #expect(app.viewCalls == 6)
    }

    @Test func `zero terminal dimensions defer invalidation without losing it`() throws {
        let host = TerminalHost()
        let app = HostTestApplication { .text("ready") }
        #expect(host.renderIfNeeded(app, size: .init(columns: 0, rows: 2)) == nil)
        #expect(host.renderIfNeeded(app, size: .init(columns: 20, rows: 0)) == nil)
        #expect(app.viewCalls == 0)
        #expect(try #require(host.renderIfNeeded(app, size: size)).lines[0].hasPrefix("ready"))
        #expect(app.viewCalls == 1)
    }

    @Test(arguments: [UIEventResult?.some(.rebuild(action: nil)), nil, .rebuild(action: .activated("widget"))])
    func `surface input can rebuild declarations and measurements`(_ response: UIEventResult?) throws {
        let host = TerminalHost()
        let probe = HostWidgetProbe()
        let app = HostTestApplication {
            .column([
                .retainedSurface(HostMeasuredWidget(probe: probe, response: response), id: "widget", focusable: true),
                .text("tail"),
            ])
        }
        let large = TerminalSize(columns: 20, rows: 5)
        #expect(try #require(host.renderIfNeeded(app, size: large)).lines[1].hasPrefix("tail"))
        let measurements = probe.measurements
        host.handleInput(.down, application: app)
        #expect(try #require(host.renderIfNeeded(app, size: large)).lines[3].hasPrefix("tail"))
        #expect(probe.height == 3)
        #expect(probe.measurements > measurements)
        #expect(app.viewCalls == 2)
        if let response {
            #expect(app.actions == response.action.map { [$0] } ?? [])
        } else {
            #expect(app.actions == [.unhandledKey(.down)])
        }
    }
}

@MainActor
private final class HostTestApplication: TerminalApplication {
    var makeView: () -> Element
    var viewCalls = 0
    var actions: [UIAction] = []
    var value = ""
    var onFocus: (String?) -> Void = { _ in }

    init(_ makeView: @escaping () -> Element) { self.makeView = makeView }

    func view() -> Element {
        viewCalls += 1
        return makeView()
    }

    func handle(_ action: UIAction) {
        actions.append(action)
        if case .textChanged(_, let value) = action { self.value = value }
    }

    func focusDidChange(_ id: String?) { onFocus(id) }
}

private final class HostWidgetProbe {
    var height = 1
    var measurements = 0
}

private struct HostMeasuredWidget: RetainedSurface, RetainedSurfacePlacement {
    let probe: HostWidgetProbe
    var response: UIEventResult? = .rebuild(action: nil)

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        probe.measurements += 1
        return WidgetSize(width: context.width, height: probe.height)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        drawing.write("widget", row: 0)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<Void>, state: inout Void) -> UIEventResult? {
        guard case .key = event else { return nil }
        probe.height = 3
        return response
    }
}
