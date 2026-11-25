import TerminalUI
import Testing

@TerminalComponent
private struct ShortcutWorkspace: TerminalView {
    @State private var firstAvailable = true
    @State private var modalOpen = false
    @State private var filter = ""

    let record: @MainActor (String) -> Void

    var body: some TerminalView {
        Column {
            Button("First", id: "first")
                .initialFocus()
                .focusedShortcut(.character("x"), "run first", enabled: firstAvailable) {
                    record("first")
                    firstAvailable = false
                }
                .focusedShortcut(.character("m"), "open dialog") { modalOpen = true }
            Button("Second", id: "second")
                .focusedShortcut(.character("x"), "run second") { record("second") }
                .focusedShortcut(.character("x"), "duplicate binding") { record("duplicate") }
            TextField(id: "filter", text: $filter)
                .shortcutHints("Type to filter")
            ShortcutBar(fallback: "Tab next control")
        }
        .overlay {
            if modalOpen {
                Dialog(id: "modal", title: "Modal", compact: true) {
                    Button("Confirm")
                        .focusedShortcut(.character("x"), "confirm") { record("modal") }
                }
                .onDismiss { modalOpen = false }
            }
        }
    }
}

@MainActor
struct ShortcutTests {
    @Test func `shortcuts and hints follow keyboard pointer and programmatic focus`() throws {
        var actions: [String] = []
        let app = ApplicationHarness(
            root: ShortcutWorkspace { actions.append($0) }, configuration: .init(mouseEnabled: true)
        )
        let initial = app.preview()
        #expect(initial.contains { $0.contains("x run first") })
        app.send(.tab)
        let second = app.preview().joined(separator: "\n")
        #expect(second.contains("x run second"))
        #expect(!second.contains("x run first"))
        #expect(!second.contains("duplicate binding"))
        app.send(.character("x"))
        #expect(actions == ["second"])

        let filter = try #require(app.context.focusTarget(id: "filter"))
        #expect(app.context.focus(filter))
        app.send(.character("x"))
        app.send(.paste("yz"))
        let editing = app.preview().joined(separator: "\n")
        #expect(editing.contains("Type to filter"))
        #expect(editing.contains("xyz"))
        #expect(actions == ["second"])

        let row = try #require(initial.firstIndex { $0.contains("First") })
        let first = try #require(initial[row].range(of: "First"))
        let column = initial[row].distance(from: initial[row].startIndex, to: first.lowerBound)
        app.send(.mouse(.init(.press, column: column, row: row)))
        #expect(app.preview().contains { $0.contains("x run first") })
        app.send(.character("x"))
        #expect(!app.preview().contains { $0.contains("x run first") })
        app.send(.character("x"))
        #expect(actions == ["second", "first"])
    }

    @Test func `dialog shortcuts replace and restore workspace shortcuts`() {
        var actions: [String] = []
        let app = ApplicationHarness(root: ShortcutWorkspace { actions.append($0) })
        app.send(.character("m"))
        let dialog = app.preview().joined(separator: "\n")
        #expect(dialog.contains("x confirm"))
        #expect(!dialog.contains("x run first"))
        app.send(.character("x"))
        app.send(.escape)
        let workspace = app.preview().joined(separator: "\n")
        #expect(workspace.contains("x run first"))
        #expect(!workspace.contains("x confirm"))
        app.send(.character("x"))
        #expect(actions == ["modal", "first"])
    }
}
