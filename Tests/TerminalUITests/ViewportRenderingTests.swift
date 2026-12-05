import TerminalUIEngine
@testable import TerminalUIRendering
import Testing

struct ViewportRenderingTests {
    @Test func `scrollbar tracks offset and clears when content fits`() {
        var theme = Theme()
        theme.borders = .ascii
        let engine = UIEngine(theme: theme)
        let view = Element.scrollView(id: "history", content: .paragraph("a\nb\nc\nd\ne\nf\ng\nh"), showsScrollbar: true)
        #expect(engine.render(view, width: 4, height: 4) == ["a  #", "b  #", "c  |", "d  |"])

        _ = engine.handleEvent(.down, in: view)
        #expect(engine.repaintGrid(width: 4, height: 4).lines == ["b  |", "c  #", "d  #", "e  |"])
        #expect(engine.handleMouseEvent(.init(.scrollDown, column: 3, row: 1)) == .repaint)
        #expect(engine.repaintGrid(width: 4, height: 4).lines == ["e  |", "f  |", "g  #", "h  #"])

        let resized = engine.render(view, width: 4, height: 8)
        #expect(resized.count == 8 && resized.last == "h   ")
        #expect(resized.allSatisfy { $0.last == " " })
        #expect(engine.render(view, width: 1, height: 1) == ["a"])
    }

    @Test func `clipped canvas uses content coordinates and preserves wide glyphs`() {
        var canvas = Canvas(width: 6, height: 20, viewport: 10 ..< 12)
        let style = TextStyle(foreground: .red, background: .blue)
        canvas.write("hidden", x: 0, y: 9)
        canvas.write("界ab", x: 0, y: 10)
        canvas.fill(x: 1, y: 10, width: 2, height: 1, style: style)
        canvas.write("🙂", x: 0, y: 11)
        #expect(canvas.grid.lines == ["   b  ", "🙂    "])
        #expect(canvas.grid[0, 0]?.style == TextStyle())
        #expect(canvas.grid[1, 0]?.style == style && canvas.grid[2, 0]?.style == style)
        #expect(canvas.grid[0, 1]?.width == 2 && canvas.grid[1, 1]?.width == 0)
        canvas.clear(x: 1, y: 11, width: 1, height: 1)
        #expect(canvas.grid.lines == ["   b  ", "      "])
        #expect(canvas.cell(atX: 3, y: 10)?.grapheme == "b")
    }

    @Test func `fill erases wide glyphs crossing either boundary`() {
        var canvas = Canvas(width: 8, height: 1)
        canvas.write("界ab界cd", x: 0, y: 0)
        let style = TextStyle(background: .blue)
        canvas.fill(x: 1, y: 0, width: 4, height: 1, style: style)
        #expect(canvas.grid.lines == ["      cd"])
        for column in 0 ..< 8 {
            #expect(canvas.grid[column, 0]?.width == 1)
            #expect(canvas.grid[column, 0]?.style == ((1 ... 4).contains(column) ? style : TextStyle()))
        }
    }

    @Test func `scroll reveals offscreen focus and passive targets`() {
        let engine = UIEngine()
        let view = Element.scrollView(id: "history", content: .column([
            .panel(title: "Start", content: .paragraph("one\ntwo\n界 three")),
            .paragraph("four\nfive\nsix\nseven"),
            .text("passive target").id("target"),
            .button("last", id: "last"),
        ]))
        #expect(engine.render(view, width: 20, height: 3).joined().contains("Start"))
        #expect(engine.focus("last", in: view))
        let focused = engine.render(view, width: 20, height: 3)
        #expect(focused[2].hasPrefix(">[last]"))
        #expect(engine.handle(.enter, in: view) == .activated("last"))
        #expect(engine.focus("history", in: view))
        _ = engine.handle(.home, in: view)
        #expect(engine.render(view, width: 20, height: 3).joined().contains("Start"))
        engine.keepVisible("target")
        #expect(engine.render(view, width: 20, height: 3)[2].hasPrefix("passive target"))
        #expect(engine.render(view, width: 12, height: 4).joined().contains("passive"))
    }

    @Test func `nested scroll reveals focused descendants`() {
        let engine = UIEngine()
        let view = Element.scrollView(id: "outer", content: .column([
            .paragraph("a\nb\nc\nd\ne"),
            .scrollView(id: "inner", content: .column([
                .paragraph("one\ntwo\nthree\nfour"),
                .button("target", id: "target"),
            ])).height(.fixed(3)),
            .text("after"),
        ]))
        _ = engine.render(view, width: 20, height: 4)
        #expect(engine.focus("target", in: view))
        #expect(engine.render(view, width: 20, height: 4).joined().contains(">[target]"))
        #expect(engine.render(view, width: 12, height: 2).joined().contains("target"))
        #expect(engine.handle(.enter, in: view) == .activated("target"))
    }

    @Test func `nested reveal uses the same placement for drawing and pointer input`() {
        let probe = RevealProbe()
        let target = Element.button("target", id: "target").padding(.init(top: 1, leading: 2))
        let inner = Element.scrollView(id: "inner", content: .layout(RevealLayout(probe: probe), children: [
            .retainedSurface(RevealWidget(probe: probe)), target,
        ]), showsScrollbar: true).height(.fixed(3))
        let view = Element.scrollView(id: "outer", content: .column([
            .paragraph("a\nb\nc\nd\ne"), inner, .text("tail"),
        ]), showsScrollbar: true)
        let engine = UIEngine()
        _ = engine.render(view, width: 15, height: 4)
        probe.placements = 0
        probe.draws = 0

        #expect(engine.focus("target", in: view))
        let lines = engine.render(view, width: 15, height: 4)
        #expect(lines[1].hasPrefix("probe"))
        #expect(lines[3].hasPrefix("  >[target]"))
        #expect(probe.placements == 1)
        #expect(probe.draws == 1)
        _ = engine.handleMouseEvent(.init(.press, column: 3, row: 3))
        _ = engine.repaintGrid(width: 15, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 3, row: 3)).action == .activated("target"))
    }

    @Test func `only structural strokes join a panel outline after a scroll repaint`() {
        let engine = UIEngine()
        let view = Element.panel(title: "Lines", content: .scrollView(id: "scroll", content: .column([
            .divider(), .text("────────"), .divider(), .text("last"),
        ])))

        let initial = engine.render(view, width: 10, height: 4)
        #expect(initial[1] == "├────────┤")
        #expect(initial[2] == "│────────│")
        #expect(engine.handleEvent(.down, in: view) == .repaint)
        let scrolled = engine.repaintGrid(width: 10, height: 4).lines
        #expect(scrolled[1] == "│────────│")
        #expect(scrolled[2] == "├────────┤")
    }

    @Test func `cached wrapping tracks text width and theme changes`() {
        let engine = UIEngine()
        for (text, width) in [("one two 界 three", 8), ("changed\n🙂 five", 8), ("changed\n🙂 five", 4), ("one two 界 three", 12)] {
            let view = Element.scrollView(id: "history", content: .paragraph(text).role(.warning))
            #expect(engine.renderGrid(view, width: width, height: 4) == UIEngine().renderGrid(view, width: width, height: 4))
        }
        var theme = Theme()
        theme.warning = TextStyle(foreground: .blue, background: .red)
        engine.theme = theme
        let view = Element.scrollView(id: "history", content: .paragraph("one two 界 three").role(.warning))
        #expect(engine.renderGrid(view, width: 12, height: 4) == UIEngine(theme: theme).renderGrid(view, width: 12, height: 4))
    }
}

private final class RevealProbe {
    var placements = 0
    var draws = 0
}

private struct RevealLayout: ElementLayout {
    let probe: RevealProbe

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        WidgetSize(width: proposal.width ?? 10, height: 5)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        probe.placements += 1
        return [
            LayoutPlacement(index: 0, x: 0, y: 2, size: WidgetSize(width: size.width, height: 1)),
            LayoutPlacement(index: 1, x: 0, y: 3, size: WidgetSize(width: size.width, height: 2)),
        ]
    }
}

private struct RevealWidget: RetainedSurface, RetainedSurfacePlacement {
    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }
    let probe: RevealProbe

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize { .init(width: 0, height: 0) }

    func draw(in drawing: inout SurfaceDrawing) {
        probe.draws += 1
        drawing.write("probe", row: 0)
    }
}
