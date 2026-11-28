import TerminalUIEngine
@testable import TerminalUIRendering
import Testing

struct MouseInteractionTests {
    @Test func `missing geometry cannot leave A stale press for A later release`() {
        let engine = UIEngine()
        let root = Element.button("Go", id: "go")
        #expect(engine.handleMouseEvent(.init(.press, column: 1, row: 0)).action == nil)
        _ = engine.render(root, width: 10, height: 1)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        // The direct engine API requires a render after focus/geometry-changing input.
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 0)).action == nil)
        _ = engine.render(root, width: 10, height: 1)
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 0)).action == nil)
    }

    @Test func `button click focuses and activates exactly once with matching release`() {
        let engine = UIEngine()
        let root = Element.column([.textField(id: "field", value: ""), .button("Go", id: "go")])
        _ = engine.render(root, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 1)).action == nil)
        #expect(engine.handleMouseEvent(.init(.press, column: 2, row: 1)).action == nil)
        #expect(engine.focusedID == "go")
        _ = engine.render(root, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 1)).action == .activated("go"))
        _ = engine.render(root, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 1)).action == nil)
        #expect(engine.handleMouseEvent(.init(.press, column: 2, row: 1)).action == nil)
        _ = engine.render(root, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 0)).action == nil)
    }

    @Test func `a different control kind cannot inherit a press with the same ID`() {
        let engine = UIEngine()
        _ = engine.renderGrid(.textField(id: "shared", value: "text"), width: 12, height: 1)
        _ = engine.handleMouseEvent(.init(.press, column: 2, row: 0))
        _ = engine.renderGrid(.button("Go", id: "shared"), width: 12, height: 1)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 0)).action == nil)
    }

    @Test func `same control address cannot inherit a press after being moved into a replacement slot`() {
        let engine = UIEngine()
        let button = Element.button("Open", id: "open", focusable: false)
        _ = engine.renderGrid(.column([button]), width: 16, height: 3)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        _ = engine.renderGrid(.column([.text("Heading"), button]), width: 16, height: 3)
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 1)).action == nil)
    }

    @Test func `matching release requires the current list item to be the same available item`() {
        let engine = UIEngine()
        func render(_ row: ListRow) {
            _ = engine.renderGrid(.list(id: "list", rows: [row], selection: row.id), width: 16, height: 3)
        }
        let press = MouseEvent(.press, column: 1, row: 0)
        let release = MouseEvent(.release, column: 1, row: 0)
        let original = ListRow(id: "a", title: "Item", activationID: "open-a")
        render(original)
        _ = engine.handleMouseEvent(press)
        render(.init(id: "b", title: "Item", activationID: "open-b"))
        #expect(engine.handleMouseEvent(release).action == nil)

        render(original)
        _ = engine.handleMouseEvent(press)
        render(.init(id: "a", title: "Item", isEnabled: false, activationID: "open-a"))
        #expect(engine.handleMouseEvent(release).action == nil)
    }

    @Test func `button that opts out of focus passes focus to its successor and stays clickable`() {
        let engine = UIEngine()
        func root(focusable: Bool) -> Element {
            .column([Button("Refresh", id: "refresh", focusable: focusable), .textField(id: "field", value: "")])
        }

        _ = engine.render(root(focusable: true), width: 20, height: 4)
        #expect(engine.focusedID == "refresh")

        let updated = root(focusable: false)
        _ = engine.render(updated, width: 20, height: 4)
        #expect(engine.focusedID == "field")
        #expect(!engine.focus("refresh", in: updated))
        #expect(engine.handleMouseEvent(.init(.press, column: 2, row: 0)).action == nil)
        _ = engine.render(updated, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 0)).action == .activated("refresh"))
        #expect(engine.focusedID == "field")
    }

    @Test func `disabled hidden removed and resized targets cannot activate`() {
        let engine = UIEngine()
        let root = Element.column([
            .button("Hidden", id: "hidden").visible(false),
            .button("Disabled", id: "disabled").enabled(false),
            .button("Live", id: "live"),
        ])
        _ = engine.render(root, width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.press, column: 1, row: 0)).action == nil)
        #expect(engine.focusedID == "live")
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 0)).action == nil)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        _ = engine.render(.text("gone"), width: 20, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 1)).action == nil)
        _ = engine.render(root, width: 20, height: 4)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        _ = engine.render(root, width: 21, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 1)).action == nil)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1, button: .secondary))
        #expect(engine.handleMouseEvent(.init(.release, column: 1, row: 1)).action == nil)
    }

    @Test func `field clicks place caret using horizontal clipping and wide characters`() {
        let engine = UIEngine()
        let root = Element.textField(id: "field", value: "ab界cd").width(.fixed(4))
        _ = engine.render(root, width: 4, height: 1)
        // The end caret makes the visible content start at cell 3 (the second cell of 界).
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        #expect(engine.handle(.character("!"), in: root) == .textChanged("field", "ab界!cd"))
        let wide = Element.textField(id: "wide", value: "界a").width(.fixed(10))
        _ = engine.render(wide, width: 10, height: 1)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 0))
        #expect(engine.handle(.character("!"), in: wide) == .textChanged("wide", "!界a"))
    }

    @Test func `editor click uses wrapped rows and clears selection`() {
        let engine = UIEngine()
        let root = Element.textEditor(id: "editor", value: "abcdef\n界x").height(.fixed(3))
        _ = engine.render(root, width: 4, height: 3)
        _ = engine.handle(.shiftLeft, in: root)
        _ = engine.render(root, width: 4, height: 3)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        #expect(engine.handle(.character("!"), in: root) == .textChanged("editor", "abcde!f\n界x"))
        let empty = Element.textField(id: "empty", value: "", placeholder: "Enter text")
        _ = engine.render(empty, width: 12, height: 1)
        _ = engine.handleMouseEvent(.init(.press, column: 10, row: 0))
        #expect(engine.handle(.character("x"), in: empty) == .textChanged("empty", "x"))
    }

    @Test func `editor caret mapping keeps the first position when wrapped carets tie`() {
        let engine = UIEngine()
        let root = Element.textEditor(id: "editor", value: "abcd\n界x")
        _ = engine.renderGrid(root, width: 4, height: 3)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        #expect(engine.handle(.character("!"), in: root) == .textChanged("editor", "abcd!\n界x"))
    }

    @Test func `panel border focuses its content and modal blocks underlying clicks`() {
        let engine = UIEngine()
        let root = Element.column([
            .textField(id: "outside", value: ""),
            .panel(title: "Window", content: .column([.textField(id: "inside", value: ""), .button("Go", id: "go")]))
                .height(.fixed(5)),
        ])
        _ = engine.render(root, width: 24, height: 6)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        #expect(engine.focusedID == "inside")
        _ = engine.render(root, width: 24, height: 6)
        _ = engine.handleMouseEvent(.init(.press, column: 2, row: 3))
        #expect(engine.focusedID == "go")
        _ = engine.render(root, width: 24, height: 6)
        _ = engine.handleMouseEvent(.init(.press, column: 1, row: 1))
        #expect(engine.focusedID == "go")
        let modal = root.overlay(.dialog(id: "modal", title: "Modal", content: .button("Close", id: "close"))
            .width(.fixed(12)).height(.fixed(3)))
        _ = engine.render(modal, width: 24, height: 6)
        _ = engine.handleMouseEvent(.init(.press, column: 15, row: 3))
        #expect(engine.focusedID == "close")
        #expect(engine.handleMouseEvent(.init(.release, column: 15, row: 3)).action == nil)
        _ = engine.render(root, width: 24, height: 6)
        #expect(engine.focusedID == "go")
    }

    @Test func `padding alignment and scroll clipping determine clickable cells`() {
        let engine = UIEngine()
        let root = Element.scrollView(id: "scroll", content: .column([
            .text("top").height(.fixed(3)),
            .button("Go", id: "go").width(.fixed(6)),
            .text("bottom").height(.fixed(3)),
        ]).alignment(.trailing)).padding(.init(top: 1, leading: 2, bottom: 1, trailing: 2))
        _ = engine.render(root, width: 16, height: 5)
        _ = engine.handleMouseEvent(.init(.press, column: 9, row: 4))
        #expect(engine.focusedID == "scroll")
        _ = engine.repaintGrid(width: 16, height: 5)
        #expect(engine.handleMouseEvent(.init(.scrollDown, column: 9, row: 2)) == .repaint)
        _ = engine.repaintGrid(width: 16, height: 5)
        _ = engine.handleMouseEvent(.init(.press, column: 9, row: 1))
        #expect(engine.focusedID == "go")
        _ = engine.render(root, width: 16, height: 5)
        #expect(engine.handleMouseEvent(.init(.release, column: 9, row: 1)).action == .activated("go"))
    }

    @Test func `nonmodal overlay background does not pass clicks through`() {
        let engine = UIEngine()
        let root = Element.button("Under", id: "under").overlay(.text("Cover").width(.fixed(5)))
        _ = engine.render(root, width: 20, height: 2)
        _ = engine.handleMouseEvent(.init(.press, column: 10, row: 0))
        #expect(engine.handleMouseEvent(.init(.release, column: 10, row: 0)).action == nil)
    }
}
