import TerminalUIEngine
@testable import TerminalUIRuntime
import Testing

@MainActor
struct MouseHostTests {
    @Test func `panel resize reports one committed size with clipboard copying disabled`() throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: true, mouseDragEnabled: true))
        let app = MouseTestApplication()
        var saves: [Int] = []
        app.makeView = {
            .row([
                .panel(title: "Files", content: .text("files")).layoutSizing(height: .flexible())
                    .resizable(id: "files", edge: .trailing, minimum: 8, preferredSize: saves.last ?? 10) { saves.append($0) },
                .scrollView(id: "details", content: .text("Details")),
            ])
        }
        let size = TerminalSize(columns: 30, rows: 6)
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.handleInput(.mouse(.init(.press, column: 9, row: 2)), application: app)
        host.handleInput(.mouse(.init(.drag, column: 12, row: 2)), application: app)
        #expect(saves.isEmpty)
        #expect(app.viewCalls == 1)
        host.handleInput(.mouse(.init(.release, column: 14, row: 2)), application: app)
        #expect(saves == [15])
        let frame = try #require(host.renderIfNeeded(app, size: size))
        #expect(Array(frame.lines[0]).firstIndex(of: "┐") == 14)
        #expect(app.actions.isEmpty)
    }

    @Test func `resize before click uses new dimensions before output is painted`() throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: true))
        let app = MouseTestApplication()
        app.makeView = {
            .row([.button("L", id: "left").width(.fill()), .button("R", id: "right").width(.fill())])
        }
        _ = try #require(host.renderIfNeeded(app, size: .init(columns: 20, rows: 1)))
        host.deliver(.resized(.init(columns: 10, rows: 1)), to: app)
        host.handleInput(.mouse(.init(.press, column: 7, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 7, row: 0)), application: app)
        #expect(app.actions == [.resized(.init(columns: 10, rows: 1)), .activated("right")])
        #expect(host.focusedID == "right")
        #expect(try #require(host.renderIfNeeded(app, size: .init(columns: 10, rows: 1))).lines[0].contains(">[R]"))
    }

    @Test func `opening modal in batch blocks the old button and does not reuse its press`() throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: true))
        let app = MouseTestApplication()
        var open = false
        app.makeView = {
            Element.column([.button("Open", id: "open"), .button("Under", id: "under")]).overlay(
                open ? .dialog(id: "modal", title: "Modal", content: .button("Close", id: "close")) : nil,
            )
        }
        app.onAction = { if $0 == .activated("open") { open = true } }
        _ = try #require(host.renderIfNeeded(app, size: .init(columns: 20, rows: 5)))
        host.handleInput(.mouse(.init(.press, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 2, row: 1)), application: app)
        #expect(app.actions == [.activated("open")])
        #expect(host.focusedID == "close")
    }

    @Test func `actions rebuild geometry before next mouse in the same batch`() throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: true))
        let app = MouseTestApplication()
        var expanded = false
        var value = "abc"
        app.makeView = {
            .column([
                .text("extra").height(.fixed(2)).visible(expanded),
                .button("Expand", id: "expand"),
                .textField(id: "field", value: value),
            ])
        }
        app.onAction = { action in
            if action == .activated("expand") { expanded = true }
            if case let .textChanged("field", text) = action { value = text }
        }
        let size = TerminalSize(columns: 20, rows: 6)
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.handleInput(.mouse(.init(.press, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.press, column: 0, row: 3)), application: app)
        host.handleInput(.character("!"), application: app)
        let frame = try #require(host.renderIfNeeded(app, size: size))
        #expect(app.actions == [.activated("expand"), .textChanged("field", "!abc")])
        #expect(frame.lines[3].hasPrefix("!abc"))
        #expect(host.focusedID == "field")
    }

    @Test func `wheel then click in same batch uses new viewport and keeps pending output`() throws {
        let host = TerminalHost(configuration: .init(mouseEnabled: true))
        let app = MouseTestApplication()
        app.makeView = {
            .scrollView(id: "scroll", content: .column([
                .paragraph("one\ntwo\nthree"),
                .button("Go", id: "go"),
                .paragraph("five\nsix\nseven\neight"),
            ]))
        }
        let size = TerminalSize(columns: 20, rows: 3)
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.handleInput(.mouse(.init(.scrollDown, column: 2, row: 1)), application: app)
        #expect(app.viewCalls == 1)
        host.handleInput(.mouse(.init(.press, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 2, row: 0)), application: app)
        #expect(app.actions == [.activated("go")])
        #expect(try #require(host.renderIfNeeded(app, size: size)).lines[0].contains("[Go]"))
    }

    @Test(arguments: [false, true])
    func `wheel updates collection hit rows before composing a frame`(table: Bool) throws {
        let engine = UIEngine()
        let host = TerminalHost(configuration: .init(mouseEnabled: true), engine: engine)
        let app = MouseTestApplication()
        app.makeView = {
            if table {
                return .table(id: "items", columns: [.init("Name")],
                              rows: (0 ..< 8).map { .init(id: String($0), cells: ["Item \($0)"]) }, selection: nil)
            }
            return .list(id: "items", rows: (0 ..< 8).map { .init(id: String($0), title: "Item \($0)") }, selection: nil)
        }
        let size = TerminalSize(columns: 20, rows: 3)
        let row = table ? 1 : 0
        let initial = try #require(host.renderIfNeeded(app, size: size))
        let frames = engine.metrics.frames
        host.handleInput(.mouse(.init(.scrollDown, column: 2, row: row)), application: app)
        host.handleInput(.mouse(.init(.release, column: 2, row: row)), application: app)
        #expect(engine.metrics.frames == frames)
        #expect(app.actions.isEmpty)

        let next = try #require(host.renderIfNeeded(app, size: size))
        #expect(next.lines[row].contains("Item 3"))
        #expect(initial.lines[row].contains("Item 0"))

        host.handleInput(.mouse(.init(.scrollDown, column: 2, row: row)), application: app)
        host.handleInput(.mouse(.init(.press, column: 2, row: row)), application: app)
        #expect(engine.metrics.frames == frames + 1)
        #expect(app.actions == [.selectionChanged("items", table ? "6" : "5")])
    }

    @Test func `a pointer can set the caret in an editor scrolled in the same batch`() throws {
        let engine = UIEngine()
        let host = TerminalHost(configuration: .init(mouseEnabled: true), engine: engine)
        let app = MouseTestApplication()
        app.makeView = { .textEditor(id: "editor", value: "aa\nbb\ncc\ndd\nee\nff\ngg\nhh") }
        let size = TerminalSize(columns: 10, rows: 2)
        let initial = try #require(host.renderIfNeeded(app, size: size))
        #expect(initial.lines[0].hasPrefix("gg"))
        let frames = engine.metrics.frames
        host.handleInput(.mouse(.init(.scrollUp, column: 0, row: 0)), application: app)
        host.handleInput(.mouse(.init(.press, column: 0, row: 0)), application: app)
        host.handleInput(.character("!"), application: app)
        #expect(engine.metrics.frames == frames)
        #expect(app.actions == [.textChanged("editor", "aa\nbb\ncc\n!dd\nee\nff\ngg\nhh")])
    }

    @Test func `a batch that scrolls two collections leaves both changes pending for output`() throws {
        let engine = UIEngine()
        let host = TerminalHost(configuration: .init(mouseEnabled: true), engine: engine)
        let app = MouseTestApplication()
        let probe = MouseDrawProbe()
        app.makeView = {
            .row(["left", "right"].map { id in
                .list(id: id, rows: (0 ..< 8).map { .init(id: String($0), title: "\(id) \($0)") }, selection: nil)
                    .width(.fixed(10))
            } + [.retainedSurface(MouseProbeWidget(probe: probe), id: "probe").width(.fixed(10))])
        }
        let size = TerminalSize(columns: 30, rows: 2)
        let initial = try #require(host.renderIfNeeded(app, size: size))
        let drawings = probe.drawings
        let frames = engine.metrics.frames
        host.handleInput(.mouse(.init(.scrollDown, column: 2, row: 0)), application: app)
        host.handleInput(.mouse(.init(.scrollDown, column: 12, row: 0)), application: app)
        host.handleInput(.mouse(.init(.release, column: 12, row: 0)), application: app)
        #expect(engine.metrics.frames == frames)
        let next = try #require(host.renderIfNeeded(app, size: size))
        #expect(next.lines[0].contains("left 3"))
        #expect(next.lines[0].contains("right 3"))
        #expect(initial.lines[0].contains("left 0"))
        #expect(initial.lines[0].contains("right 0"))
        #expect(probe.drawings == drawings)
    }

    @Test func `retained wheel painting preserves unrelated widgets and view calls`() throws {
        let engine = UIEngine()
        let host = TerminalHost(configuration: .init(mouseEnabled: true), engine: engine)
        let probe = MouseDrawProbe()
        let app = MouseTestApplication()
        app.makeView = {
            .row([
                .scrollView(id: "scroll", content: .paragraph("one\ntwo\nthree\nfour\nfive\nsix")).width(.fixed(10)),
                .retainedSurface(MouseProbeWidget(probe: probe), id: "probe").width(.fixed(10)),
            ])
        }
        let size = TerminalSize(columns: 20, rows: 3)
        _ = try #require(host.renderIfNeeded(app, size: size))
        let drawings = probe.drawings
        host.handleInput(.mouse(.init(.scrollDown, column: 2, row: 1)), application: app)
        let frame = try #require(host.renderIfNeeded(app, size: size))
        #expect(frame.lines[0].hasPrefix("four      widget"))
        #expect(app.viewCalls == 1)
        #expect(probe.drawings == drawings)
        #expect(app.actions.isEmpty)
    }

    @Test func `mouse is opt in and retained surface receives clipped local coordinates`() throws {
        let disabledHost = TerminalHost()
        let disabledApp = MouseTestApplication()
        disabledApp.makeView = { .button("Go", id: "go") }
        let size = TerminalSize(columns: 20, rows: 4)
        _ = try #require(disabledHost.renderIfNeeded(disabledApp, size: size))
        disabledHost.handleInput(.mouse(.init(.press, column: 2, row: 0)), application: disabledApp)
        disabledHost.handleInput(.mouse(.init(.release, column: 2, row: 0)), application: disabledApp)
        #expect(disabledApp.actions.isEmpty)
        #expect(disabledHost.renderIfNeeded(disabledApp, size: size) == nil)

        let host = TerminalHost(configuration: .init(mouseEnabled: true))
        let probe = MouseDrawProbe()
        let app = MouseTestApplication()
        app.makeView = { .panel(title: "Panel", content: .retainedSurface(MouseProbeWidget(probe: probe), id: "probe")) }
        _ = try #require(host.renderIfNeeded(app, size: size))
        host.handleInput(.mouse(.init(.press, column: 4, row: 2)), application: app)
        #expect(probe.events == [.init(.press, column: 3, row: 1)])
        #expect(probe.size == .init(width: 18, height: 2))
        #expect(app.actions == [.activated("custom")])
    }
}

@MainActor
private final class MouseTestApplication: TerminalApplication {
    var makeView: () -> Element = { .text("") }
    var onAction: (UIAction) -> Void = { _ in }
    var actions: [UIAction] = []
    var viewCalls = 0

    func view() -> Element {
        viewCalls += 1; return makeView()
    }

    func handle(_ action: UIAction) {
        actions.append(action); onAction(action)
    }
}

private final class MouseDrawProbe {
    var drawings = 0
    var events: [MouseEvent] = []
    var size: WidgetSize?
}

private struct MouseProbeWidget: RetainedSurface, RetainedSurfacePlacement {
    let probe: MouseDrawProbe
    var input: String? { "probe" }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        .init(width: context.width, height: 2)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    static func hit(at mouse: MouseEvent, input: String, context: SurfaceTargetContext) -> SurfaceHit? {
        .init(id: input, matchesRelease: true)
    }

    func draw(in drawing: inout SurfaceDrawing) {
        probe.drawings += 1
        drawing.write("widget", row: 0)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<String>, state: inout Void) -> UIEventResult? {
        guard case let .mouse(mouse) = event else { return nil }
        probe.events.append(mouse)
        probe.size = context.size
        return .rebuild(action: .activated("custom"))
    }
}
