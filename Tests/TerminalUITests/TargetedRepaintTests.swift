import TerminalUIEngine
@testable import TerminalUIRendering
@testable import TerminalUIRuntime
import Testing

@MainActor
struct TargetedRepaintTests {
    @Test func `overlapping custom children hit in composition order`() {
        let root = Element.layout(OverlapLayout(order: [1, 0]), children: [
            .button("Front", id: "front"),
            .button("Back", id: "back"),
        ])
        let engine = UIEngine()
        #expect(engine.render(root, width: 20, height: 3)[0].contains("[Front]"))
        _ = engine.handleMouseEvent(.init(.press, column: 2, row: 0))
        _ = engine.repaintGrid(width: 20, height: 3)
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 0)).action == .activated("front"))
    }

    @Test func `targeted scroll recomposes overlapping custom siblings`() {
        let root = Element.layout(OverlapLayout(order: [0, 1], secondColumn: 6), children: [
            .scrollView(id: "scroll", content: .paragraph("first line\nsecond line\nthird line\nfourth line\nfifth line")),
            .button("Front", id: "front"),
        ])
        let engine = UIEngine()
        _ = engine.renderGrid(root, width: 24, height: 2)
        _ = engine.handleMouseEvent(.init(.scrollDown, column: 1, row: 0))
        let targeted = engine.repaintGrid(width: 24, height: 2)
        #expect(targeted.lines[0].contains("[Front]"))
        #expect(targeted == engine.renderGrid(root, width: 24, height: 2))
    }

    @Test(arguments: [false, true])
    func `repaint targets keep control kinds with the same ID distinct`(keyboard: Bool) {
        let root = Element.row([
            .textField(id: "shared", value: "field").width(.fixed(8)).enabled(false),
            .scrollView(id: "shared", content: .paragraph("one\ntwo\nthree\nfour")),
        ])
        let engine = UIEngine()
        _ = engine.renderGrid(root, width: 20, height: 2)
        if keyboard {
            #expect(engine.handleEvent(.end, in: root) == .repaint)
        } else {
            _ = engine.handleMouseEvent(.init(.scrollDown, column: 10, row: 0))
        }
        let targeted = engine.repaintGrid(width: 20, height: 2)
        #expect(targeted.lines[0].contains("three"))
        #expect(targeted == engine.renderGrid(root, width: 20, height: 2))
    }

    @Test func `scrolling a wrapped list restores cells vacated by rows`() {
        let rows = ["first\nwrapped\nthird line", "second", "third", "fourth", "last"].enumerated().map {
            ListRow(id: String($0.offset), title: $0.element)
        }
        let root = Element.column([.list(id: "items", rows: rows, selection: nil, lineLimit: 3, rowSpacing: 1)])
            .background(.blue)
        let engine = UIEngine()
        let initial = engine.renderGrid(root, width: 20, height: 4)
        #expect(initial.lines[1].contains("wrapped"))
        _ = engine.handleMouseEvent(.init(.scrollDown, column: 2, row: 0))
        let targeted = engine.repaintGrid(width: 20, height: 4)
        #expect(!targeted.lines[1].contains("wrapped"))
        #expect(targeted == engine.renderGrid(root, width: 20, height: 4))
    }

    @Test func `scrolling preserves unrelated widgets without drawing them again`() throws {
        let probe = RepaintProbe()
        let root = Element.panel(title: "Workspace", content: .row([
            .scrollView(id: "scroll", content: .paragraph("界 first\nsecond\nthird\nfourth\nlast"))
                .width(.fixed(12)),
            .custom(RepaintWidget(probe: probe)).width(.fill()),
        ])).background(.blue)
        let app = RepaintApplication(root)
        let host = TerminalHost()
        let reference = UIEngine()
        let size = TerminalSize(columns: 28, rows: 5)
        let initial = try #require(host.renderIfNeeded(app, size: size))
        #expect(initial == reference.renderGrid(root, width: size.columns, height: size.rows))
        for key in [KeyEvent.up, .down, .pageDown, .end, .down, .pageUp, .home] {
            host.handleInput(key, application: app)
            _ = reference.handle(key, in: root)
            let draws = probe.draws
            let actual = try #require(host.renderIfNeeded(app, size: size))
            #expect(probe.draws == draws)
            #expect(actual == reference.renderGrid(root, width: size.columns, height: size.rows))
        }
        #expect(app.viewCalls == 1)
        #expect(app.actions.isEmpty)
    }

    @Test(arguments: [false, true])
    func `targeted frames match full frames through nesting overlays styles and clipping`(showsScrollbar: Bool) {
        let text = Element.paragraph([
            TextSpan("界 wide\nshort\n\n🙂 emoji\nlast long row", role: .warning),
        ])
        let scroll = Element.scrollView(id: "scroll", content: text, showsScrollbar: showsScrollbar).height(.fixed(3))
        let compact = Element.dialog(id: "compact", title: "Compact", content: scroll, compact: true)
        let views: [Element] = [
            .column([.text("header"), scroll, .text("footer")]).background(.blue),
            .row([.text("left").width(.fixed(6)), scroll.width(.fill())]).padding(.all(1)),
            .panel(title: "Panel", content: scroll.padding(.all(1))).background(.red),
            .panel(title: "Tabbed", content: scroll, header: .panelTabStrip(
                id: "tabs", tabs: [.init(id: "one", title: "One"), .init(id: "two", title: "Two")],
                selection: "one", shortcutHints: [:],
            )),
            .scrollView(id: "outer", content: .column([
                .text("header"), scroll, .paragraph("tail\nmore\nlast"),
            ]), showsScrollbar: showsScrollbar).height(.fixed(4)),
            .text("base content").overlay(.dialog(id: "modal", title: "Dialog", content: scroll)),
            .text("base content").overlay(compact),
            .text("base content").overlay(.column([.text("overlay header"), scroll])),
            .panel(title: "Dividers", content: .scrollView(id: "scroll", content: .column([
                .divider(), .text("one"), .divider(), .text("two"), .divider(),
            ])).height(.fixed(3))),
            .column([.text("header"), scroll, .text("footer")]).height(.fixed(2)),
        ]
        for root in views {
            let engine = UIEngine()
            let reference = UIEngine()
            #expect(engine.focus("scroll", in: root))
            #expect(reference.focus("scroll", in: root))
            #expect(engine.renderGrid(root, width: 18, height: 8) == reference.renderGrid(root, width: 18, height: 8))
            for key in [KeyEvent.down, .pageDown, .end, .down, .pageUp, .home, .up] {
                #expect(engine.handleEvent(key, in: root) == .repaint)
                _ = reference.handleEvent(key, in: root)
                #expect(engine.repaintGrid(width: 18, height: 8) == reference.renderGrid(root, width: 18, height: 8))
            }
        }
    }

    @Test func `batched scrolling resize and invalidation preserve complete frames`() {
        let probe = RepaintProbe()
        let app = RepaintApplication(.column([
            .scrollView(id: "scroll", content: .paragraph("one\ntwo\nthree\nfour\nfive")).height(.fixed(2)),
            .custom(RepaintWidget(probe: probe)),
        ]))
        let host = TerminalHost()
        let reference = UIEngine()
        var size = TerminalSize(columns: 16, rows: 4)
        _ = host.renderIfNeeded(app, size: size)
        _ = reference.renderGrid(app.root, width: size.columns, height: size.rows)
        for key in [KeyEvent.down, .down, .up] {
            host.handleInput(key, application: app)
            _ = reference.handle(key, in: app.root)
        }
        #expect(host.renderIfNeeded(app, size: size) == reference.renderGrid(app.root, width: size.columns, height: size.rows))
        // Changing dimensions requires a complete repaint even without application invalidation.
        host.handleInput(.down, application: app)
        _ = reference.handle(.down, in: app.root)
        size = TerminalSize(columns: 20, rows: 5)
        let draws = probe.draws
        #expect(host.renderIfNeeded(app, size: size) == reference.renderGrid(app.root, width: size.columns, height: size.rows))
        #expect(probe.draws == draws + 2)
        app.root = .column([
            .scrollView(id: "scroll", content: .paragraph("changed\nlast")).height(.fixed(2)),
            .text("updated sibling"),
        ])
        host.invalidate()
        host.handleInput(.home, application: app)
        _ = reference.handle(.home, in: app.root)
        #expect(host.renderIfNeeded(app, size: size) == reference.renderGrid(app.root, width: size.columns, height: size.rows))
        #expect(app.viewCalls == 2)
        #expect(app.actions.isEmpty)
    }

    @Test(arguments: ["theme", "visibility", "reset", "focus"])
    func `engine state changes recompose the affected regions`(_ change: String) {
        let probe = RepaintProbe()
        let root = Element.column([
            .scrollView(id: "scroll", content: .paragraph("one\ntwo\nthree\nfour").id("tail")).height(.fixed(2)),
            .custom(RepaintWidget(probe: probe)),
        ])
        let engine = UIEngine()
        let reference = UIEngine()
        _ = engine.renderGrid(root, width: 20, height: 4)
        _ = reference.renderGrid(root, width: 20, height: 4)
        for value in [engine, reference] {
            _ = value.handleEvent(.down, in: root)
            switch change {
            case "theme": value.theme = .dark
            case "visibility": value.keepVisible("tail")
            case "reset": value.resetState(for: "scroll")
            default: #expect(value.focus("scroll", in: root))
            }
        }
        let draws = probe.draws
        let actual = engine.repaintGrid(width: 20, height: 4)
        #expect(probe.draws == draws + (change == "focus" ? 0 : 1))
        #expect(actual == reference.renderGrid(root, width: 20, height: 4))
    }

    @Test func `a decorated layout can own modal input and repaint a nested viewport`() {
        let items = Element.list(id: "items", rows: (0 ..< 12).map {
            ListRow(id: String($0), title: "Item \($0)")
        }, selection: nil).height(.fixed(2))
        let viewport = Element.scrollView(id: "viewport", content: .column([
            .text("Heading"),
            items,
            .paragraph("Extra\nExtra\nExtra\nExtra"),
        ]))
        let modal = Element.container(.init(layout: .custom(InsetLayout()), children: [viewport],
                                            modalID: "custom-modal", decoration: .init(widget: EdgeMarker()))).width(.fill())
        let root = Element.row([.button("Back", id: "background").width(.fixed(8)), modal])
        let engine = UIEngine()
        let reference = UIEngine()
        for value in [engine, reference] {
            #expect(value.focus("items", in: root))
        }
        let first = engine.renderGrid(root, width: 24, height: 7)
        #expect(first == reference.renderGrid(root, width: 24, height: 7))
        #expect(first.lines[0].contains("~"))
        #expect(first.lines[2].contains("Item 0"))

        let scroll = MouseEvent(.scrollDown, column: 11, row: 2)
        #expect(engine.handleMouseEvent(scroll) == .repaint)
        #expect(reference.handleMouseEvent(scroll) == .repaint)
        let targeted = engine.repaintGrid(width: 24, height: 7)
        #expect(targeted == reference.renderGrid(root, width: 24, height: 7))
        #expect(targeted.lines[2].contains("Item 3"))

        let click = MouseEvent(.press, column: 11, row: 2)
        #expect(engine.handleMouseEvent(click).action == .selectionChanged("items", "3"))
        #expect(reference.handleMouseEvent(click).action == .selectionChanged("items", "3"))
        #expect(engine.handle(.escape, in: root) == .dismissRequested("custom-modal"))
        #expect(!engine.focus("background", in: root))
    }

    @Test func `an unplaced child loses its previous hit target on resize`() {
        let root = Element.layout(InsetLayout(minimumWidth: 12), children: [.button("Action", id: "child")])
        let engine = UIEngine()
        let press = MouseEvent(.press, column: 2, row: 1)
        let release = MouseEvent(.release, column: 2, row: 1)
        _ = engine.renderGrid(root, width: 14, height: 4)
        _ = engine.handleMouseEvent(press)
        _ = engine.repaintGrid(width: 14, height: 4)
        #expect(engine.handleMouseEvent(release).action == .activated("child"))

        _ = engine.repaintGrid(width: 10, height: 4)
        _ = engine.handleMouseEvent(press)
        #expect(engine.handleMouseEvent(release).action == nil)
    }
}

private struct OverlapLayout: ElementLayout {
    let order: [Int]
    var secondColumn = 0

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        .init(width: proposal.width ?? 20, height: proposal.height ?? 3)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        order.map { index in
            let column = index == 0 ? 0 : secondColumn
            return .init(index: index, x: column, y: 0, size: .init(width: size.width - column, height: size.height))
        }
    }
}

private struct InsetLayout: ElementLayout {
    var minimumWidth = 0

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        .init(width: proposal.width ?? 12, height: proposal.height ?? 7)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        guard size.width >= max(2, minimumWidth), size.height >= 2 else { return [] }
        return [.init(index: 0, x: 1, y: 1, size: .init(width: size.width - 2, height: size.height - 2))]
    }
}

private struct EdgeMarker: CustomWidget {
    let id: String? = nil

    func draw(in canvas: inout Canvas, context: WidgetDrawContext) {
        canvas.write("~", x: 0, y: 0, style: context.style)
    }
}

@MainActor
private final class RepaintApplication: TerminalApplication {
    var root: Element
    var viewCalls = 0
    var actions: [UIAction] = []

    init(_ root: Element) {
        self.root = root
    }

    func view() -> Element {
        viewCalls += 1; return root
    }

    func handle(_ action: UIAction) {
        actions.append(action)
    }
}

private final class RepaintProbe {
    var draws = 0
}

private struct RepaintWidget: CustomWidget {
    let id: String? = nil
    let probe: RepaintProbe

    func measure(width: Int) -> WidgetSize {
        WidgetSize(width: width, height: 1)
    }

    func draw(in canvas: inout Canvas, focused _: Bool) {
        probe.draws += 1
        canvas.write("unchanged 界", x: 0, y: 0)
    }
}
