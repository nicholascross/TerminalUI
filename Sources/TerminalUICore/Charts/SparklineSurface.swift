struct SparklineSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    private static let glyphs = Array("▁▂▃▄▅▆▇█")
    private let values: [Double]
    private let domain: ClosedRange<Double>?

    init(_ values: [Double]) {
        self.values = values
        let finite = values.lazy.filter(\.isFinite)
        if let low = finite.min(), let high = finite.max() { domain = low ... high } else { domain = nil }
    }

    var measurementKey: AnyHashable? { values.count }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: min(values.count, context.width), height: values.isEmpty ? 0 : 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        let count = min(values.count, drawing.size.width)
        guard count > 0, drawing.visibleRows.contains(0), let domain else { return }
        let parts = (0 ..< count).map { column -> Character in
            let index = count == 1 ? values.count - 1
                : Int((Double(column) / Double(count - 1) * Double(values.count - 1)).rounded())
            let value = values[index]
            guard value.isFinite else { return " " }
            let fraction = domain.lowerBound == domain.upperBound ? 0.5 : ChartScale.fraction(value, in: domain)
            return Self.glyphs[Int((7 * fraction).rounded())]
        }
        drawing.write(String(parts), row: 0)
    }
}

public extension Element {
    static func sparkline<Values: Sequence>(_ values: Values) -> Self where Values.Element: ChartNumber {
        .sparkline(samples: values.map(\.chartNumber))
    }

    package static func sparkline(samples: [Double]) -> Self {
        .surface(SparklineSurface(samples)).role(.accent)
    }
}
