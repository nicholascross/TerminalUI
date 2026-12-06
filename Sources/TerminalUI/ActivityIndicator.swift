/// An animated indicator for work of indeterminate duration.
public struct ActivityIndicator: TerminalView {
    private static let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]
    private let label: String

    public init(label: String = "Loading…") {
        self.label = label
    }

    public var body: some TerminalView {
        TimelineView(every: .milliseconds(100)) { sample in
            let glyph = Self.frames[sample.step % Self.frames.count]
            Paragraph([TextSpan(glyph, role: .accent), TextSpan("  \(label)")])
                .wrapping(false)
                .height(.fixed(1))
        }
    }
}
