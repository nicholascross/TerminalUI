/// A category and its numeric value in a bar chart.
public struct BarChartEntry: Sendable {
    public let label: String
    public let value: Double

    public init(_ label: String, value: Double) {
        self.label = label
        self.value = value
    }
}
