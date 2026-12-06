import TerminalUICore

/// Time sampled for a frame of a mounted timeline.
public struct TimelineSample: Equatable, Sendable {
    public let elapsed: Duration
    /// Complete intervals since mount, capped at `Int.max`.
    public let step: Int

    static func at(_ elapsed: Duration, every interval: Duration) -> (sample: Self, untilNext: Duration) {
        // Divide using exact Duration arithmetic so a deadline one attosecond away stays distinct.
        var remaining = elapsed
        var chunk = interval
        var divisions = 0
        while chunk <= remaining - chunk {
            chunk += chunk
            divisions += 1
        }
        var step = 0
        for _ in 0 ... divisions {
            let fits = chunk <= remaining
            if fits { remaining -= chunk }
            step = step <= Int.max / 2 ? step * 2 + (fits ? 1 : 0) : Int.max
            chunk /= 2
        }
        return (Self(elapsed: elapsed, step: step), interval - remaining)
    }
}

/// Builds content from a periodic time sample. Missed intervals are skipped.
public struct TimelineView<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    private let interval: Duration
    private let content: (TimelineSample) -> Content

    /// Creates a timeline with a positive interval. Changing it remounts the content.
    public init(every interval: Duration, @ViewBuilder content: @escaping (TimelineSample) -> Content) {
        precondition(interval > .zero, "TimelineView interval must be positive")
        self.interval = interval
        self.content = content
    }

    package func lower(path: [CompositionAddress]) -> [Element] {
        let view = ScheduledTimeline(interval: interval, content: content)
        var element = Element.component(ViewDescriptor(value: view))
        element.compositionPath = path + [.key(AnyHashable(interval))]
        return [element]
    }
}

private struct ScheduledTimeline<Content: TerminalView>: TerminalView {
    let interval: Duration
    let content: (TimelineSample) -> Content
    @State private var sample = TimelineSample(elapsed: .zero, step: 0)

    mutating func _installState(_ installation: StateInstallation) {
        _sample._install(in: installation, key: "sample")
        let sample = $sample
        let interval = interval
        installation.context.scheduleFrames(after: interval) { elapsed in
            let update = TimelineSample.at(elapsed, every: interval)
            sample.wrappedValue = update.sample
            return update.untilNext
        }
    }

    var body: some TerminalView {
        content(sample)
    }
}
