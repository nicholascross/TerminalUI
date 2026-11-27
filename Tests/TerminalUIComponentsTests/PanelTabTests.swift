import TerminalUI
import Testing

@MainActor
struct PanelTabTests {
    @Test func `header switches pages and preserves mounted state with an untracked binding`() throws {
        let selection = PanelSelection()
        let harness = ApplicationHarness(root: Column {
            Panel("Inspector", selection: selection.binding) {
                PanelTab("Details", id: "details") { DraftPage() }
                    .keyboardShortcut(.altCharacter("1"))
                PanelTab("History", id: "history") { Text("Past changes") }
                    .keyboardShortcut(.altCharacter("2"))
            }
            .height(.fixed(3))
            Button("Outside", id: "outside")
        }, configuration: .init(mouseEnabled: true))

        let first = harness.preview(width: 50, height: 5)
        #expect(first[0].contains("Inspector"))
        #expect(first[0].contains("Details Alt+1"))
        #expect(!first[0].contains("["))
        #expect(first[1].contains("draft"))
        let draftFocus = try #require(harness.focusedTarget)
        let outsideFocus = try #require(harness.context.focusTarget(id: "outside"))
        harness.send(.tab)
        #expect(harness.focusedTarget == outsideFocus)
        harness.send(.backTab)
        #expect(harness.focusedTarget == draftFocus)
        harness.send(.character("x"))

        harness.send(.altCharacter("2"))
        let history = harness.preview(width: 50, height: 5)
        #expect(selection.value == "history")
        #expect(history[0].contains(" History Alt+2"))
        #expect(history[0].contains(">Inspector"))
        #expect(history[1].contains("Past changes"))

        let details = try #require(Array(history[0]).firstIndex(of: "D"))
        harness.send(.mouse(.init(.press, column: details, row: 0)))
        let restored = harness.preview(width: 50, height: 5)
        #expect(selection.value == "details")
        #expect(restored[1].contains("draftx"))
        #expect(harness.focusedTarget == draftFocus)

        let narrow = harness.preview(width: 13, height: 5)
        #expect(narrow[0].contains("Details"))
        #expect(!narrow[0].contains("Alt"))
        harness.send(.right)
        #expect(selection.value == "details")

        harness.send(.altCharacter("2"))
        #expect(selection.value == "history")
        harness.send(.left)
        #expect(selection.value == "details")

        harness.send(.tab)
        harness.send(.altCharacter("2"))
        let outside = harness.preview(width: 50, height: 5)
        #expect(selection.value == "history")
        #expect(outside[3].contains(">[Outside]"))
    }

    @Test func `tab clicks and a top resize handle share the border`() throws {
        let selection = PanelSelection()
        let harness = ApplicationHarness(root: Column(spacing: 1) {
            Panel("Top") { Text("First panel") }
                .layoutSizing(width: .flexible(), height: .flexible(minimum: 6, maximum: 15))
            Panel("Bottom", selection: selection.binding) {
                PanelTab("Details", id: "details") { Text("A") }
                PanelTab("History", id: "history") { Text("B") }
            }
            .layoutSizing(width: .flexible(), height: .flexible(minimum: 4, maximum: 12))
            .resizable(id: "bottom", edge: .top, preferredSize: 6)
        }, configuration: .init(mouseEnabled: true, mouseDragEnabled: true))

        let initial = harness.preview(width: 45, height: 20)
        let row = try #require(initial.firstIndex { $0.contains("Bottom") })
        let history = try #require(Array(initial[row]).firstIndex(of: "H"))
        let handle = try #require(Array(initial[row]).firstIndex(of: "┼"))
        harness.send(.mouse(.init(.press, column: history, row: row)))
        #expect(selection.value == "history")
        #expect(harness.preview(width: 45, height: 20)[row + 1].contains("B"))

        harness.send(.mouse(.init(.press, column: handle, row: row)))
        harness.send(.mouse(.init(.release, column: handle, row: row - 2)))
        #expect(harness.preview(width: 45, height: 20)[row - 2].contains("Bottom"))
    }
}

@MainActor
private final class PanelSelection {
    var value = "details"
    var binding: Binding<String> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

@TerminalComponent
private struct DraftPage: TerminalView {
    @State private var text = "draft"

    var body: some TerminalView {
        TextField(id: "draft", text: $text).initialFocus()
    }
}
