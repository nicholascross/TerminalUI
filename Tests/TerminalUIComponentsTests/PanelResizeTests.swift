import TerminalUI
import Testing

@MainActor
struct ComponentPanelResizeTests {
    @Test(arguments: [true, false])
    func `component instances resize independently with visible or hidden handles`(showsHandle: Bool) {
        let harness = ApplicationHarness(root: Column {
            PanelPair(title: "First", showsHandle: showsHandle)
            PanelPair(title: "Second", showsHandle: showsHandle)
        }, configuration: .init(mouseEnabled: true, mouseDragEnabled: true))

        let border: Character = showsHandle ? "┼" : "│"
        func expectFrame(firstEdge: Int) {
            let frame = harness.preview(width: 32, height: 8)
            let edges = [0, 4].map { Array(frame[$0]).firstIndex(of: "┐") }
            #expect(edges == [firstEdge, 11])
            #expect(Array(frame[2])[firstEdge] == border)
        }

        expectFrame(firstEdge: 11)
        harness.send(.mouse(.init(.press, column: 11, row: 2)))
        harness.send(.mouse(.init(.drag, column: 13, row: 2)))
        expectFrame(firstEdge: 13)
        harness.send(.mouse(.init(.release, column: 15, row: 2)))
        expectFrame(firstEdge: 15)
        harness.invalidate()
        expectFrame(firstEdge: 15)
    }
}

@TerminalComponent
private struct PanelPair: TerminalView {
    let title: String
    let showsHandle: Bool

    var body: some TerminalView {
        Row {
            WrappedPanel(title: title)
                .resizable(id: "files", edge: .trailing, minimum: 8, preferredSize: 12, showsHandle: showsHandle)
            Text("Details").layoutSizing(width: .flexible(minimum: 8))
        }.height(.fixed(4))
    }
}

@TerminalComponent
private struct WrappedPanel: TerminalView {
    let title: String

    var body: some TerminalView {
        Panel(title) { Text("files") }.layoutSizing(height: .flexible())
    }
}
