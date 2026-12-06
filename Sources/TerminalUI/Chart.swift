import TerminalUICore

/// A chart whose plots share axes and a legend.
public struct Chart: BuiltinView {
    public typealias Body = Never
    private let contents: [ChartContent]
    private var horizontal = ChartAxis()
    private var vertical = ChartAxis()
    private var legendVisibility = ChartLegend.automatic

    public init(@ChartContentBuilder content: () -> [ChartContent]) {
        contents = content()
    }

    package var makeElement: () -> Element {
        { .chart(contents, xAxis: horizontal, yAxis: vertical, legend: legendVisibility) }
    }

    public func xAxis(domain: ClosedRange<Double>? = nil, ticks: ChartTicks = .automatic, label: String? = nil) -> Self {
        var copy = self
        copy.horizontal = ChartAxis(domain: domain, ticks: ticks, label: label)
        return copy
    }

    public func yAxis(domain: ClosedRange<Double>? = nil, ticks: ChartTicks = .automatic, label: String? = nil) -> Self {
        var copy = self
        copy.vertical = ChartAxis(domain: domain, ticks: ticks, label: label)
        return copy
    }

    public func legend(_ visibility: ChartLegend) -> Self {
        var copy = self
        copy.legendVisibility = visibility
        return copy
    }
}

/// A standalone line plot with the standard chart axes and legend.
@MainActor
public func LineChart(@ChartSeriesBuilder<LineSeries> content: () -> [LineSeries]) -> Chart {
    Chart { LinePlot(content: content) }
}

/// A one-row trend display.
public struct Sparkline: BuiltinView {
    public typealias Body = Never
    package let makeElement: () -> Element

    public init<Values: Sequence>(_ values: Values) where Values.Element: ChartNumber {
        let samples = values.map(\.chartNumber)
        makeElement = { .sparkline(samples: samples) }
    }
}
