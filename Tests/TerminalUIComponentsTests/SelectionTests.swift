@testable import TerminalUI
import TerminalUIEngine
import TerminalUIBridge
import Testing

@MainActor
private final class SelectionProbe {
    var list: Binding<String?>?
    var table: Binding<String>?
    var tabs: Binding<String?>?
}

@TerminalComponent
private struct Selections: TerminalView {
    @State private var list: String? = "a"
    @State private var table = "a"
    @State private var tabs: String? = "a"
    let probe: SelectionProbe
    var body: some TerminalView {
        probe.list = $list; probe.table = $table; probe.tabs = $tabs
        return Column {
            TerminalUI.List(id: "list", rows: [ListRow(id: "a", title: "Alpha"), ListRow(id: "b", title: "Beta")], selection: $list).height(.fixed(2))
            TerminalUI.Table(
                id: "table",
                columns: [TableColumn("Title")],
                rows: [TableRow(id: "a", cells: ["Alpha"]), TableRow(id: "b", cells: ["Beta"])],
                selection: $table,
            ).height(.fixed(3))
            TerminalUI.SegmentedPicker(id: "tabs", tabs: [Tab(id: "a", title: "Alpha"), Tab(id: "b", title: "Beta")], selection: $tabs)
        }
    }
}

@TerminalComponent
private struct MultiSelections: TerminalView {
    @State private var selected: Set<String> = ["a"]
    let axis: TerminalUI.StackLayout.Axis

    var body: some TerminalView {
        Column {
            TerminalUI.MultiSelectList(id: "choices", rows: [
                ListRow(id: "a", title: "Alpha"),
                ListRow(id: "b", title: "Beta"),
                ListRow(id: "locked", title: "Locked", isEnabled: false),
            ], selection: $selected, axis: axis)
            Text("Selected \(selected.sorted().joined(separator: ","))")
        }
    }
}

@MainActor
struct SelectionTests {
    @Test(arguments: [TerminalUI.StackLayout.Axis.vertical, .horizontal])
    func `multi-select bindings update from space and mouse in either orientation`(axis: TerminalUI.StackLayout.Axis) {
        let app = ApplicationHarness(root: MultiSelections(axis: axis), configuration: .init(mouseEnabled: true))
        let forward: KeyEvent = axis == .vertical ? .down : .right
        #expect(app.preview().first?.contains("> [x] Alpha") == true)

        app.send(forward)
        let moved = app.preview()
        #expect(moved.contains { $0.contains("> [ ] Beta") })
        #expect(moved.contains { $0.hasPrefix("Selected a") })

        app.send(.character(" "))
        #expect(app.preview().contains { $0.hasPrefix("Selected a,b") })
        app.send(forward)
        app.send(.character(" "))
        #expect(app.preview().contains { $0.hasPrefix("Selected a,b") })

        app.send(.mouse(.init(.press, column: 3, row: 0)))
        app.send(.mouse(.init(.release, column: 3, row: 0)))
        #expect(app.preview().contains { $0.hasPrefix("Selected b") })
    }

    @Test func `multi-select lists retain local selection across previews`() {
        let app = ApplicationHarness(root: TerminalUI.MultiSelectList(id: "choices", rows: [
            ListRow(id: "a", title: "Alpha"), ListRow(id: "b", title: "Beta"),
        ], initialSelection: ["b"]))
        #expect(app.preview()[1].contains("[x] Beta"))
        app.send(.character(" "))
        #expect(app.preview()[0].contains("[x] Alpha"))
        #expect(app.preview()[1].contains("[x] Beta"))
        app.send(.down)
        app.send(.character(" "))
        #expect(app.preview()[1].contains("> [ ] Beta"))
    }

    @Test func `host invalidation preserves a drag in a declarative no-wrap paragraph`() {
        let source = ViewPresentation(root: Column {
            TerminalUI.Paragraph("abcdefghij\nsecond").wrapping(false).textSelection()
        })
        let host = TerminalHost(configuration: .init(mouseEnabled: true, copyOnSelect: true))
        #expect(host.preview(source, width: 6, height: 2) == ["abcdef", "second"])
        host.handleInput(.mouse(.init(.press, column: 2, row: 0)), source: source)
        host.handleInput(.mouse(.init(.drag, column: 5, row: 0)), source: source)
        let revision = source.revision
        host.invalidate()
        _ = host.preview(source, width: 6, height: 2)
        #expect(source.revision != revision)
        var copies: [String] = []
        host.handleInput(.mouse(.init(.release, column: 5, row: 0)), source: source) { copies.append($0) }
        #expect(copies == ["cdefghij"])
    }

    @Test(arguments: [false, true])
    func `text selection requires both host and view opt in`(copyOnSelect: Bool) {
        let source = ViewPresentation(root: Column {
            Text("selectable").textSelection()
            Text("disabled").textSelection().textSelection(false)
        })
        let host = TerminalHost(configuration: .init(mouseEnabled: true, copyOnSelect: copyOnSelect))
        _ = host.preview(source, width: 20, height: 2)
        var copies: [String] = []
        for row in 0 ... 1 {
            host.handleInput(.mouse(.init(.press, column: 0, row: row)), source: source)
            host.handleInput(.mouse(.init(.release, column: 2, row: row)), source: source) { copies.append($0) }
        }
        #expect(copies == (copyOnSelect ? ["sel"] : []))
    }

    @Test func `list table and segmented picker use existing routers and typed bindings`() throws {
        let probe = SelectionProbe()
        let app = ComponentApplication(root: Selections(probe: probe), schedule: { _ in })
        let engine = UIEngine()
        for (id, key) in [("list", KeyEvent.down), ("table", .down), ("tabs", .right)] {
            let target = try #require(app.focusTarget(id: id))
            #expect(engine.focus(target.engineID, in: app.resolve()))
            try app.handle(#require(engine.handle(key, in: app.resolve())))
            _ = app.resolve()
        }
        #expect(probe.list?.wrappedValue == "b")
        #expect(probe.table?.wrappedValue == "b")
        #expect(probe.tabs?.wrappedValue == "b")
    }
}
