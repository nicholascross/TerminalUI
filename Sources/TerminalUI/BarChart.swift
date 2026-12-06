import TerminalUICore

/// A bar chart with a shared zero-based scale and an optional legend below the plot.
public struct BarChart: BuiltinView {
    public typealias Body = Never

    private enum Content {
        case entries([BarChartEntry], StackLayout.Axis, String?, ChartLegend)
        case chart(Chart)
    }

    private var content: Content

    package var makeElement: () -> Element {
        switch content {
        case let .entries(entries, axis, label, visibility):
            { .barChart(entries, axis: axis, legend: visibility == .automatic ? label : nil) }
        case let .chart(chart): chart.makeElement
        }
    }

    public init(_ entries: [BarChartEntry], axis: StackLayout.Axis = .horizontal, legend: String? = nil) {
        content = .entries(entries, axis, legend, .automatic)
    }

    public init(
        orientation: StackLayout.Axis = .horizontal, arrangement: BarArrangement = .grouped,
        @ChartSeriesBuilder<BarSeries> content: () -> [BarSeries],
    ) {
        self.content = .chart(Chart { BarPlot(orientation: orientation, arrangement: arrangement, content: content) })
    }

    public func xAxis(domain: ClosedRange<Double>? = nil, ticks: ChartTicks = .automatic, label: String? = nil) -> Self {
        configuringChart { $0.xAxis(domain: domain, ticks: ticks, label: label) }
    }

    public func yAxis(domain: ClosedRange<Double>? = nil, ticks: ChartTicks = .automatic, label: String? = nil) -> Self {
        configuringChart { $0.yAxis(domain: domain, ticks: ticks, label: label) }
    }

    public func legend(_ visibility: ChartLegend) -> Self {
        switch content {
        case let .entries(entries, axis, label, _):
            var copy = self
            copy.content = .entries(entries, axis, label, visibility)
            return copy
        case .chart:
            return configuringChart { $0.legend(visibility) }
        }
    }

    private func configuringChart(_ configure: (Chart) -> Chart) -> Self {
        let chart: Chart
        switch content {
        case let .chart(existing):
            chart = existing
        case let .entries(entries, axis, legend, visibility):
            chart = Chart {
                BarPlot(orientation: axis) {
                    BarSeries(legend ?? "", entries, category: \.label, value: \.value)
                }
            }.legend(visibility)
        }
        var copy = self
        copy.content = .chart(configure(chart))
        return copy
    }
}
