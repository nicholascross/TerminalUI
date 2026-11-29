import TerminalUICore
import TerminalUIEngine
import Testing

struct IncrementalLayoutTests {
    @Test func toolbarWidthChangeKeepsTheInspectorAllocation() {
        let work = LayoutWork()
        let inspector = Element.layout(ObservedColumn(work: work), children: [
            .paragraph("one two three four five six seven eight nine ten"),
            .button("Inspect", id: "inspect"),
        ]).width(.fixed(22))
        func root(_ title: String) -> Element {
            .row([.row([.button(title, id: "toolbar")]).width(.fixed(18)), inspector])
        }

        let engine = UIEngine()
        _ = engine.renderGrid(root("A"), width: 40, height: 6)
        let previous = work.sample
        let updated = root("Wider button")
        let frame = engine.renderGrid(updated, width: 40, height: 6)
        #expect(frame.lines[0].contains("Wider button"))
        #expect(work.sample == previous)
        #expect(frame == UIEngine().renderGrid(updated, width: 40, height: 6))
    }

    @Test func movingAnAllocationKeepsItsLocalPlanAndMovesHitTargets() {
        let work = LayoutWork()
        let panel = Element.layout(ObservedColumn(work: work), children: [.button("Open", id: "open")])
        func root(_ column: Int) -> Element { .layout(ShiftedLayout(column: column), children: [panel]) }

        let engine = UIEngine()
        _ = engine.renderGrid(root(0), width: 32, height: 4)
        let before = work.sample
        let refreshed = root(12)
        let frame = engine.renderGrid(refreshed, width: 32, height: 4)
        #expect(work.sample == before)
        #expect(frame == UIEngine().renderGrid(refreshed, width: 32, height: 4))
        #expect(engine.focusedID == "open")
        _ = engine.handleMouseEvent(.init(.press, column: 2, row: 0))
        #expect(engine.handleMouseEvent(.init(.release, column: 2, row: 0)).action == nil)
        _ = engine.handleMouseEvent(.init(.press, column: 14, row: 0))
        _ = engine.repaintGrid(width: 32, height: 4)
        #expect(engine.handleMouseEvent(.init(.release, column: 14, row: 0)).action == .activated("open"))
    }

    @Test func aNewWidthRewrapsOnlyTheBranchWhoseAllocationChanges() {
        let work = LayoutWork()
        let sidebar = Element.layout(ObservedColumn(work: work), children: [.text("Sidebar")]).width(.fixed(10))
        let root = Element.row([sidebar, .paragraph("alpha beta gamma delta epsilon zeta eta theta").width(.fill())])
        let engine = UIEngine()
        let wide = engine.renderGrid(root, width: 35, height: 6)
        let before = work.sample
        let narrow = engine.repaintGrid(width: 20, height: 6)
        #expect(work.places == before.places)
        #expect(narrow.lines[2].contains("delta"))
        #expect(wide.lines[2] != narrow.lines[2])
        #expect(narrow == UIEngine().renderGrid(root, width: 20, height: 6))
    }

    @Test func fixedViewportGrowthUpdatesExtentWithoutAnAncestorAllocation() {
        let work = LayoutWork()
        func root(_ count: Int) -> Element {
            let viewport = Element.scrollView(id: "scroll", content: .column(
                (1...count).map { .text("Line \($0)") }
            )).width(.fixed(12)).height(.fixed(3))
            return .layout(ObservedColumn(work: work), children: [viewport, .button("Below", id: "below")])
        }
        let engine = UIEngine()
        _ = engine.renderGrid(root(3), width: 20, height: 6)
        let before = work.sample
        let grown = root(8)
        _ = engine.renderGrid(grown, width: 20, height: 6)
        #expect(work.sample == before)
        #expect(engine.handleEvent(.end, in: grown) == .repaint)
        let frame = engine.repaintGrid(width: 20, height: 6)
        #expect(frame.lines[2].hasPrefix("Line 8"))
        #expect(frame.lines[3].contains("Below"))
        let fresh = UIEngine()
        _ = fresh.renderGrid(grown, width: 20, height: 6)
        _ = fresh.handleEvent(.end, in: grown)
        #expect(frame == fresh.repaintGrid(width: 20, height: 6))
    }

    @Test func anAlignmentChangeReusesIntrinsicSizesAndEqualSpatialAssignments() {
        func root(_ alignment: Alignment, _ fillsWidth: Bool) -> Element {
            .layout(StackLayout(axis: .vertical, alignment: alignment), children: [
                .button("Open", id: "open").width(fillsWidth ? .fill() : .content),
            ])
        }
        for fillsWidth in [false, true] {
            let engine = UIEngine()
            let initial = engine.renderGrid(root(.leading, fillsWidth), width: 24, height: 3)
            let before = engine.metrics
            let next = root(.trailing, fillsWidth)
            let updated = engine.renderGrid(next, width: 24, height: 3)
            let after = engine.metrics
            #expect(after.measurements == before.measurements)
            #expect(after.placementBuilds - before.placementBuilds == 1)
            #expect(after.spatialIndexBuilds - before.spatialIndexBuilds == (fillsWidth ? 0 : 1))
            #expect((updated == initial) == fillsWidth)
            #expect(updated == UIEngine().renderGrid(next, width: 24, height: 3))
        }
    }

    @Test func reorderedBoundariesKeepTheirSizesAndFollowDeclarationOrder() {
        func child(_ id: String) -> Element {
            Element.spacer().resolvedBoundary(.init(identity: id, revision: 1), body: .button(id, id: id))
        }
        let first = child("First"), second = child("Second")
        func root(_ children: [Element]) -> Element { .layout(StackLayout(axis: .vertical, spacing: 1), children: children) }
        let engine = UIEngine()
        _ = engine.renderGrid(root([first, second]), width: 24, height: 6)
        let before = engine.metrics
        let updated = root([second, first])
        let frame = engine.renderGrid(updated, width: 24, height: 6)
        #expect(engine.metrics.measurements == before.measurements)
        #expect(frame.lines[0].contains("[Second]"))
        #expect(frame.lines[2].contains(">[First]"))
        #expect(engine.handle(.tab, in: updated) == nil)
        #expect(engine.focusedID == "Second")
        #expect(engine.repaintGrid(width: 24, height: 6) == UIEngine().renderGrid(updated, width: 24, height: 6))
    }
}

private final class LayoutWork {
    var measures = 0
    var places = 0
    var sample: Sample { Sample(measures: measures, places: places) }

    struct Sample: Equatable {
        let measures: Int
        let places: Int
    }
}

private struct ObservedColumn: ElementLayout {
    let work: LayoutWork
    private let layout = StackLayout(axis: .vertical)
    var measurementKey: AnyHashable? { 0 }
    var placementKey: AnyHashable? { 0 }

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        work.measures += 1
        return layout.sizeThatFits(proposal, subviews: subviews)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        work.places += 1
        return layout.placeSubviews(in: size, subviews: subviews)
    }
}

private struct ShiftedLayout: ElementLayout {
    let column: Int
    var measurementKey: AnyHashable? { 0 }
    var placementKey: AnyHashable? { column }

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        WidgetSize(width: 20, height: 3)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        [LayoutPlacement(index: 0, x: column, y: 0, size: WidgetSize(width: 14, height: 3))]
    }
}
