import TerminalUIEngine
import TerminalUILayoutEngine
@testable import TerminalUIInteraction
@testable import TerminalUIRendering
import Testing

struct PlacementTraversalTests {
    @Test(arguments: [100, 4_000, 16_000])
    func `scroll queries retained placements and retire geometry that leaves the viewport`(count: Int) throws {
        let states = WidgetStateStore()
        let renderer = FrameRenderer(states: states, tree: ElementTree(), measurement: LayoutMeasurer())
        let rows = [.column([.text("Row 0")])] + (1 ..< count).map { Element.text("Row \($0)") }
        let document = Element.scrollView(id: "document", content: .column(rows))
        let root = renderer.updateTree(document)
        let environment = RenderEnvironment(theme: .init(), focusedID: nil)
        _ = renderer.renderGrid(width: 20, height: 5, environment: environment)
        let column = try #require(root.children.first)
        let first = try #require(column.children.first)
        let firstLeaf = try #require(first.children.first)
        #expect(firstLeaf.mouse?.bounds.row == 0)
        let before = renderer.renderingMetrics

        let key = try #require(document.scrollStateKey)
        states.requestScroll(to: 90, in: key)
        renderer.repaint(.node(root))
        let frame = renderer.renderGrid(width: 20, height: 5, environment: environment)
        #expect(frame.lines[0].hasPrefix("Row 90 "))
        #expect(first.mouse == nil)
        #expect(firstLeaf.mouse == nil)
        let scene = try #require(renderer.geometry)
        let path = scene.hitPath(at: .init(.press, column: 3, row: 0))
        #expect(path.last === column.children[90])
        let after = renderer.renderingMetrics
        #expect(after.measurements == before.measurements)
        #expect(after.placementBuilds == before.placementBuilds)
        #expect(after.paints - before.paints == 7)
        #expect(after.paintPlacementChecks - before.paintPlacementChecks < 30)
        #expect(after.hitPlacementChecks - before.hitPlacementChecks < 25)
    }

    @Test func `unordered spatial placements preserve overlap order and reveal outside the viewport`() {
        let engine = UIEngine()
        var lines = (0 ..< 128).map { Element.button("Row \($0)", id: "row.\($0)", focusable: $0 == 70) }
        lines.append(.button("Top", id: "top", focusable: false))
        let document = Element.scrollView(id: "document", content: .layout(ReverseRows(), children: lines))
        _ = engine.renderGrid(document, width: 20, height: 4)
        #expect(engine.focus("row.70", in: document))
        let revealed = engine.repaintGrid(width: 20, height: 4)
        #expect(revealed.lines[3].contains("[Top]"))

        #expect(engine.handleMouseEvent(.init(.scrollDown, column: 1, row: 0)) == .repaint)
        let scrolled = engine.repaintGrid(width: 20, height: 4)
        #expect(scrolled.lines[0].contains("[Top]"))
        #expect(scrolled.lines[3].contains("[Row 73]"))

        let press = MouseEvent(.press, column: 2, row: 0)
        let release = MouseEvent(.release, column: 2, row: 0)
        let before = engine.metrics
        _ = engine.handleMouseEvent(press)
        _ = engine.repaintGrid(width: 20, height: 4)
        #expect(engine.handleMouseEvent(release).action == .activated("top"))
        #expect(engine.metrics.hitPlacementChecks - before.hitPlacementChecks < 65)
    }
}

private struct ReverseRows: ElementLayout {
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        WidgetSize(width: proposal.width ?? 20, height: subviews.count - 1)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        let rowSize = WidgetSize(width: size.width, height: 1)
        let top = subviews.count - 1
        return (0 ..< top).reversed().map { LayoutPlacement(index: $0, x: 0, y: $0, size: rowSize) }
            + [LayoutPlacement(index: top, x: 0, y: 70, size: rowSize)]
    }
}
