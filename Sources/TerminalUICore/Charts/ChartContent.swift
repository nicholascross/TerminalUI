import Foundation

/// Values that can be assigned a position on a chart axis.
public enum ChartValue: Hashable, Sendable {
    case category(String)
    case number(Double)
    case date(Date)
}

public protocol ChartPlottable {
    var chartValue: ChartValue { get }
}

public protocol ChartNumber: ChartPlottable {
    var chartNumber: Double { get }
}

public extension ChartNumber {
    var chartValue: ChartValue { .number(chartNumber) }
}

public extension ChartNumber where Self: BinaryInteger {
    var chartNumber: Double { Double(self) }
}

public extension ChartNumber where Self: BinaryFloatingPoint {
    var chartNumber: Double { Double(self) }
}

extension String: ChartPlottable {
    public var chartValue: ChartValue { .category(self) }
}

extension Date: ChartPlottable {
    public var chartValue: ChartValue { .date(self) }
}

extension Int: ChartNumber {}
extension UInt: ChartNumber {}
extension Int8: ChartNumber {}
extension Int16: ChartNumber {}
extension Int32: ChartNumber {}
extension Int64: ChartNumber {}
extension UInt8: ChartNumber {}
extension UInt16: ChartNumber {}
extension UInt32: ChartNumber {}
extension UInt64: ChartNumber {}
extension Float: ChartNumber {}
extension Double: ChartNumber {}

public enum BarArrangement: Sendable {
    case grouped, stacked, normalized
}

public enum ChartTicks: Sendable {
    case automatic
    /// Tick spacing in axis units, or seconds on a date axis.
    case every(Double)
    case hidden
}

public enum ChartLegend: Sendable {
    case automatic, hidden
}

public struct ChartAxis: Sendable {
    /// For date axes, bounds are seconds since 1970. Categorical axes infer their order from the data.
    public var domain: ClosedRange<Double>?
    public var ticks: ChartTicks
    public var label: String?

    public init(domain: ClosedRange<Double>? = nil, ticks: ChartTicks = .automatic, label: String? = nil) {
        self.domain = domain
        self.ticks = ticks
        self.label = label
    }
}

struct ChartSample: Sendable {
    let x: ChartValue
    let y: Double
}

public struct BarSeries: Sendable {
    let name: String
    let samples: [ChartSample]

    public init<Data: Sequence, Value: ChartNumber>(
        _ name: String, _ data: Data, category: KeyPath<Data.Element, String>, value: KeyPath<Data.Element, Value>,
    ) {
        self.init(name, data, x: category, y: value)
    }

    public init<Data: Sequence, X: ChartPlottable, Y: ChartNumber>(
        _ name: String, _ data: Data, x: KeyPath<Data.Element, X>, y: KeyPath<Data.Element, Y>,
    ) {
        self.name = name
        samples = data.map { ChartSample(x: $0[keyPath: x].chartValue, y: $0[keyPath: y].chartNumber) }
    }
}

public struct LineSeries: Sendable {
    let name: String
    let samples: [ChartSample]

    public init<Data: Sequence, X: ChartPlottable, Y: ChartNumber>(
        _ name: String, _ data: Data, x: KeyPath<Data.Element, X>, y: KeyPath<Data.Element, Y>,
    ) {
        self.name = name
        samples = data.map { ChartSample(x: $0[keyPath: x].chartValue, y: $0[keyPath: y].chartNumber) }
    }
}

@resultBuilder
public enum ChartSeriesBuilder<Series> {
    public static func buildExpression(_ series: Series) -> [Series] { [series] }
    public static func buildBlock(_ parts: [Series]...) -> [Series] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [Series]?) -> [Series] { part ?? [] }
    public static func buildEither(first: [Series]) -> [Series] { first }
    public static func buildEither(second: [Series]) -> [Series] { second }
    public static func buildArray(_ parts: [[Series]]) -> [Series] { parts.flatMap { $0 } }
}

public struct BarPlot: Sendable {
    let orientation: StackLayout.Axis
    let arrangement: BarArrangement
    let series: [BarSeries]

    public init(
        orientation: StackLayout.Axis = .vertical, arrangement: BarArrangement = .grouped,
        @ChartSeriesBuilder<BarSeries> content: () -> [BarSeries],
    ) {
        self.orientation = orientation
        self.arrangement = arrangement
        series = content()
    }
}

public struct LinePlot: Sendable {
    let series: [LineSeries]

    public init(@ChartSeriesBuilder<LineSeries> content: () -> [LineSeries]) {
        series = content()
    }
}

public struct Rule: Sendable {
    let axis: StackLayout.Axis
    let value: Double
    let label: String?

    public init<Value: ChartNumber>(x: Value, label: String? = nil) {
        axis = .horizontal
        value = x.chartNumber
        self.label = label
    }

    public init<Value: ChartNumber>(y: Value, label: String? = nil) {
        axis = .vertical
        value = y.chartNumber
        self.label = label
    }
}

public enum ChartContent: Sendable {
    case bars(BarPlot)
    case lines(LinePlot)
    case rule(Rule)
}

@resultBuilder
public enum ChartContentBuilder {
    public static func buildExpression(_ plot: BarPlot) -> [ChartContent] { [.bars(plot)] }
    public static func buildExpression(_ plot: LinePlot) -> [ChartContent] { [.lines(plot)] }
    public static func buildExpression(_ rule: Rule) -> [ChartContent] { [.rule(rule)] }
    public static func buildBlock(_ parts: [ChartContent]...) -> [ChartContent] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [ChartContent]?) -> [ChartContent] { part ?? [] }
    public static func buildEither(first: [ChartContent]) -> [ChartContent] { first }
    public static func buildEither(second: [ChartContent]) -> [ChartContent] { second }
    public static func buildArray(_ parts: [[ChartContent]]) -> [ChartContent] { parts.flatMap { $0 } }
}
