@testable import TerminalUI
import TerminalUIBridge
import TerminalUICore
@testable import TerminalUIRuntime
import Testing

@MainActor
struct TimelineTests {
    @Test func `engine bridge prepares typed timeline frames`() async throws {
        let probe = TimelineProbe()
        let presentation = ViewPresentation(root: TimelineScreen(probe: probe))
        let host = TerminalHost()
        _ = host.preview(presentation)
        try await waitForFrame(presentation)
        _ = host.preview(presentation)
        #expect(probe.steps.count == 2)
        #expect(probe.steps.last ?? 0 >= 1)
    }

    @Test func `sampling keeps absolute deadlines`() {
        let exact = TimelineSample.at(.milliseconds(125), every: .milliseconds(125))
        #expect(exact.sample.step == 1)
        #expect(exact.untilNext == .milliseconds(125))

        let late = TimelineSample.at(.milliseconds(510), every: .milliseconds(125))
        #expect(late.sample == TimelineSample(elapsed: .milliseconds(510), step: 4))
        #expect(late.untilNext == .milliseconds(115))

        let attosecond = Duration(secondsComponent: 0, attosecondsComponent: 1)
        let early = TimelineSample.at(.milliseconds(125) - attosecond, every: .milliseconds(125))
        #expect(early.sample.step == 0)
        #expect(early.untilNext == attosecond)

        let fractional = TimelineSample.at(.seconds(10), every: attosecond * 3)
        #expect(fractional.sample.step == Int(clamping: 3333333333333333333 as Int64))
        #expect(fractional.untilNext == attosecond * 2)
        let saturated = TimelineSample.at(.seconds(10), every: attosecond)
        #expect(saturated.sample.step == Int.max)
        #expect(saturated.untilNext == attosecond)
    }

    @Test func `stalled frames skip steps and do not drive input resolution`() async throws {
        let probe = TimelineProbe()
        let app = TerminalApp(root: TimelineScreen(probe: probe))
        let size = TerminalSize(columns: 40, rows: 8)
        _ = app.preview(width: size.columns, height: size.rows)
        #expect(probe.steps == [0])

        try await waitForFrame(app.presentation)
        app.host.handleInput(.enter, source: app.presentation)
        try await Task.sleep(for: .milliseconds(100))
        app.host.handleInput(.enter, source: app.presentation)
        #expect(probe.steps == [0])
        #expect(app.presentation.hasPendingFrame)
        let siblingEvaluations = probe.counterEvaluations

        let frame = try #require(app.host.renderIfNeeded(app.presentation, size: size))
        #expect(frame.lines[0].contains("Count 2"))
        #expect(probe.steps.count == 2)
        #expect(probe.steps.last ?? 0 >= 4)
        #expect(probe.counterEvaluations == siblingEvaluations + 1)
        #expect(!app.presentation.hasPendingFrame)

        try await waitForFrame(app.presentation)
        let cleanSibling = probe.counterEvaluations
        _ = app.preview(width: size.columns, height: size.rows)
        #expect(probe.counterEvaluations == cleanSibling)

        try await waitForFrame(app.presentation)
        probe.show = false
        app.invalidate()
        _ = app.presentation.resolve()
        #expect(!app.presentation.hasPendingFrame)
        let steps = probe.steps
        try await Task.sleep(for: .milliseconds(70))
        #expect(!app.presentation.hasPendingFrame)
        _ = app.preview()
        #expect(probe.steps == steps)
    }

    @Test func `reevaluation keeps schedule and child state but changing interval remounts`() async throws {
        let probe = TimelineProbe()
        let app = TerminalApp(root: TimelineScreen(probe: probe))
        _ = app.preview()
        app.host.handleInput(.tab, source: app.presentation)
        app.host.handleInput(.enter, source: app.presentation)
        #expect(app.preview().contains { $0.contains("Child 1") })

        try await waitForFrame(app.presentation)
        app.transaction {
            _ = app.preview()
            #expect(probe.steps == [0])
        }
        _ = app.preview()
        let step = try #require(probe.steps.last)
        #expect(step >= 1)

        probe.label = "new"
        app.invalidate()
        _ = app.presentation.resolve()
        #expect(probe.labels.last == "new")
        #expect(probe.steps.last == step)
        #expect(app.preview().contains { $0.contains("Child 1") })

        probe.interval = .seconds(Int64.max)
        app.invalidate()
        let reset = app.preview()
        #expect(probe.steps.last == 0)
        #expect(reset.contains { $0.contains("Child 0") })
        try await Task.sleep(for: .milliseconds(70))
        #expect(!app.presentation.hasPendingFrame)
    }

    private func waitForFrame(_ presentation: any FramePreparingPresentation) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !presentation.hasPendingFrame, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(presentation.hasPendingFrame)
    }
}

@MainActor
private final class TimelineProbe {
    var show = true
    var interval = Duration.milliseconds(33)
    var label = "initial"
    var steps: [Int] = []
    var labels: [String] = []
    var counterEvaluations = 0

    func observe(_ sample: TimelineSample, label: String) -> Text {
        steps.append(sample.step)
        labels.append(label)
        return Text("\(label) \(sample.step)")
    }
}

private struct TimelineScreen: TerminalView {
    let probe: TimelineProbe

    var body: some TerminalView {
        let label = probe.label
        Column {
            TimelineCounter(label: "Count", probe: probe)
            if probe.show {
                TimelineView(every: probe.interval) { sample in
                    Column {
                        probe.observe(sample, label: label)
                        TimelineCounter(label: "Child")
                    }
                }
            }
        }
    }
}

@TerminalComponent
private struct TimelineCounter: TerminalView {
    let label: String
    var probe: TimelineProbe?
    @State private var count = 0

    var body: some TerminalView {
        probe?.counterEvaluations += 1
        return Button("\(label) \(count)", id: label).onActivate { count += 1 }
    }
}
