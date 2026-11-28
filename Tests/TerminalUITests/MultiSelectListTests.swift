import TerminalUIEngine
import Testing

struct MultiSelectListTests {
    @Test func `list paging uses the last capacity allocated for its own axis`() {
        let engine = UIEngine()
        let rows = (0 ..< 8).map { ListRow(id: String($0), title: String($0)) }
        let vertical = Element.multiSelectList(id: "choices", rows: rows, selection: [])
        let horizontal = Element.multiSelectList(id: "choices", rows: rows, selection: [], axis: .horizontal)
        _ = engine.render(vertical, width: 32, height: 2)
        _ = engine.render(horizontal, width: 32, height: 2)
        #expect(engine.handleEvent(.pageDown, in: vertical) == .repaint)
        #expect(engine.handle(.character(" "), in: vertical) == .selectionChanged("choices", "2"))
    }

    @Test func `horizontal viewport reveals the cursor and keeps mouse targets aligned`() {
        let rows = [
            ListRow(id: "a", title: "A"), ListRow(id: "b", title: "B"),
            ListRow(id: "c", title: "Longer"), ListRow(id: "d", title: "D"),
        ]
        let list = MultiSelectList(id: "choices", rows: rows, selection: ["b"], axis: .horizontal, spacing: 1)
            .onSubmit("confirm")
        let engine = UIEngine()
        let initial = engine.render(list, width: 17, height: 1)[0]
        #expect(initial.contains("> [ ] A"))
        #expect(initial.contains("[x] B"))

        #expect(engine.handleEvent(.pageDown, in: list) == .repaint)
        let nextPage = engine.repaintGrid(width: 17, height: 1).lines[0]
        #expect(nextPage.hasPrefix("> [ ] Longer"))
        #expect(!nextPage.contains("[x] B"))
        #expect(engine.handle(.enter, in: list) == .activated("confirm"))
        #expect(engine.handle(.character(" "), in: list) == .selectionChanged("choices", "c"))

        #expect(engine.handleEvent(.end, in: list) == .repaint)
        #expect(engine.repaintGrid(width: 17, height: 1).lines[0].hasPrefix("> [ ] D"))
        #expect(engine.handleMouseEvent(.init(.scrollUp, column: 2, row: 0)) == .repaint)
        #expect(engine.repaintGrid(width: 17, height: 1).lines[0].contains("[x] B"))
        #expect(engine.handleMouseEvent(.init(.press, column: 10, row: 0)).action == .selectionChanged("choices", "b"))
    }
}
