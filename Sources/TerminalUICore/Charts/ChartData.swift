import Foundation

struct ChartData {
    struct SeriesStyle {
        let label: String
        let glyph: String
        let index: Int

        func resolve(in drawing: borrowing SurfaceDrawing) -> TextStyle {
            let roles: [TextRole] = [drawing.role, .warning, .success, .syntaxFunction, .error, .syntaxProperty]
            return drawing.resolved(roles[index % roles.count])
        }
    }

    struct Segment {
        let start: Double
        let end: Double
        let slot: Int
        let style: SeriesStyle
    }

    struct Band {
        let position: ChartValue
        let segments: [Segment]
    }

    struct Bars {
        let bands: [Band]
        let slotCount: Int
    }

    struct Line {
        let samples: [ChartSample]
        let style: SeriesStyle
    }

    var bars: [Bars] = []
    var lines: [Line] = []
    var rules: [Rule] = []
    var legend: [SeriesStyle] = []
    var positions: [ChartValue] = []
    var amounts: [Double] = []
    var horizontal = false
    var normalized = false
    var message: String?

    init(_ contents: [ChartContent]) {
        let plots = contents.compactMap { content -> BarPlot? in
            if case let .bars(plot) = content { return plot }
            return nil
        }
        horizontal = plots.first?.orientation == .horizontal
        normalized = plots.first?.arrangement == .normalized
        if !plots.isEmpty { amounts = normalized ? [0, 1] : [0] }
        guard plots.allSatisfy({ ($0.orientation == .horizontal) == horizontal && ($0.arrangement == .normalized) == normalized }) else {
            message = "Bar plots need the same orientation and units."
            return
        }

        var styles: [String: SeriesStyle] = [:]
        var styleCount = 0
        func style(_ name: String, isLine: Bool) -> SeriesStyle {
            let label = TextContent.firstLine(of: name)
            if !label.isEmpty, let existing = styles[label] { return existing }
            let glyphs = isLine ? ["●", "◆", "▲", "■", "○", "◇"] : ["█", "▒", "▓", "░", "▰", "▱"]
            let style = SeriesStyle(label: label, glyph: glyphs[styleCount % glyphs.count], index: styleCount)
            styleCount += 1
            if !label.isEmpty {
                styles[label] = style
                legend.append(style)
            }
            return style
        }

        var seen: Set<ChartValue> = []
        for content in contents {
            switch content {
            case let .bars(plot):
                let seriesStyles = plot.series.map { style($0.name, isLine: false) }
                var order: [ChartValue] = []
                var values: [ChartValue: [Int: Double]] = [:]
                for (index, series) in plot.series.enumerated() {
                    for sample in series.samples where sample.x.isValid {
                        if seen.insert(sample.x).inserted { positions.append(sample.x) }
                        if values[sample.x] == nil { order.append(sample.x) }
                        values[sample.x, default: [:]][index] = sample.y
                    }
                }

                let bands = order.map { position in
                    let entries = values[position, default: [:]].sorted(by: { $0.key < $1.key })
                    let segments = Self.segments(entries, styles: seriesStyles, arrangement: plot.arrangement)
                    amounts += segments.map(\.end)
                    return Band(position: position, segments: segments)
                }
                bars.append(Bars(bands: bands, slotCount: plot.arrangement == .grouped ? seriesStyles.count : 1))
            case let .lines(plot):
                guard !horizontal, !normalized else {
                    message = "Line plots need vertical, unnormalized axes."
                    return
                }
                for series in plot.series {
                    let seriesStyle = style(series.name, isLine: true)
                    for sample in series.samples where sample.x.isValid {
                        if seen.insert(sample.x).inserted { positions.append(sample.x) }
                        if sample.y.isFinite { amounts.append(sample.y) }
                    }
                    lines.append(Line(samples: series.samples, style: seriesStyle))
                }
            case let .rule(rule):
                if rule.value.isFinite { rules.append(rule) }
            }
        }
        if let kind = positions.first?.kind, positions.contains(where: { $0.kind != kind }) {
            message = "Plots need the same category, number, or date axis."
        }
    }

    private static func segments(
        _ entries: [(key: Int, value: Double)], styles: [SeriesStyle], arrangement: BarArrangement,
    ) -> [Segment] {
        let finite = entries.filter { $0.value.isFinite && (arrangement != .normalized || $0.value >= 0) }
        if arrangement == .grouped {
            return finite.map { Segment(start: 0, end: $0.value, slot: $0.key, style: styles[$0.key]) }
        }

        var positive = 0.0
        var negative = 0.0
        let largest = arrangement == .normalized ? (finite.map(\.value).max() ?? 0) : 0
        let sum = largest > 0 ? finite.reduce(0.0) { $0 + $1.value / largest } : 0
        return finite.map { entry in
            let value = arrangement == .normalized ? (sum > 0 ? (entry.value / largest) / sum : 0) : entry.value
            let start = value < 0 ? negative : positive
            let total = start + value
            let end = total.isFinite ? total : (value < 0 ? -Double.greatestFiniteMagnitude : Double.greatestFiniteMagnitude)
            if value < 0 { negative = end } else { positive = end }
            return Segment(start: start, end: end, slot: 0, style: styles[entry.key])
        }
    }
}

extension ChartValue {
    enum Kind { case category, number, date }

    var kind: Kind {
        switch self {
        case .category: .category
        case .number: .number
        case .date: .date
        }
    }

    var coordinate: Double? {
        switch self {
        case .category: nil
        case let .number(value): value
        case let .date(value): value.timeIntervalSince1970
        }
    }

    var isValid: Bool { coordinate?.isFinite ?? true }
}
