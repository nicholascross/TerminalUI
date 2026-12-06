import Foundation

struct ChartScale {
    struct Tick {
        let fraction: Double
        let label: String
    }

    let options: ChartAxis
    let domain: ClosedRange<Double>
    let kind: ChartValue.Kind
    private let categories: [ChartValue]
    private let indices: [ChartValue: Int]
    private let percentage: Bool
    private let wholeNumberTicks: Bool

    init(_ values: [ChartValue], options: ChartAxis, percentage: Bool = false, discreteNumbers: Bool = false) {
        self.options = options
        self.percentage = percentage
        kind = values.first?.kind ?? .number
        categories = kind == .category ? values : []
        indices = Dictionary(uniqueKeysWithValues: categories.enumerated().map { ($0.element, $0.offset) })

        let numbers = values.lazy.compactMap(\.coordinate)
        wholeNumberTicks = discreteNumbers && kind == .number && !values.isEmpty && numbers.allSatisfy { $0.rounded() == $0 }
        let inferred = (numbers.min() ?? 0) ... (numbers.max() ?? 1)
        if let fixed = options.domain, fixed.lowerBound.isFinite, fixed.upperBound.isFinite, fixed.lowerBound < fixed.upperBound {
            domain = fixed
        } else if inferred.lowerBound == inferred.upperBound {
            let value = inferred.lowerBound
            let padding = kind == .date ? 60 : max(1, abs(value) * 0.1)
            let limit = Double.greatestFiniteMagnitude
            domain = max(-limit, value - padding) ... min(limit, value + padding)
        } else {
            domain = inferred
        }
    }

    func fraction(_ value: ChartValue) -> Double? {
        guard value.kind == kind else { return nil }
        if let value = value.coordinate, value.isFinite { return fraction(value) }
        if let index = indices[value] { return (Double(index) + 0.5) / Double(categories.count) }
        return nil
    }

    func fraction(_ value: Double) -> Double {
        Self.fraction(value, in: domain)
    }

    /// Maps a value into a nondegenerate numeric domain, even when subtracting the bounds would overflow.
    static func fraction(_ value: Double, in domain: ClosedRange<Double>) -> Double {
        let span = domain.upperBound - domain.lowerBound
        if span.isFinite {
            return (value - domain.lowerBound) / span
        }
        let scale = max(abs(domain.lowerBound), abs(domain.upperBound))
        let lower = domain.lowerBound / scale
        return (value / scale - lower) / (domain.upperBound / scale - lower)
    }

    func ticks(target: Int) -> [Tick] {
        guard case .hidden = options.ticks else {
            return kind == .category ? categoryTicks(target: target) : numericTicks(target: target)
        }
        return []
    }

    private func categoryTicks(target: Int) -> [Tick] {
        let stride = max(1, (categories.count - 1) / max(1, target) + 1)
        return Swift.stride(from: 0, to: categories.count, by: stride).compactMap { index in
            guard case let .category(label) = categories[index] else { return nil }
            return Tick(fraction: (Double(index) + 0.5) / Double(categories.count), label: TextContent.firstLine(of: label))
        }
    }

    private func numericTicks(target: Int) -> [Tick] {
        let span = domain.upperBound - domain.lowerBound
        let desiredStep = span / Double(max(1, target))
        let step: Double
        if case let .every(interval) = options.ticks, interval.isFinite, interval > 0, span / interval <= 1024 {
            step = interval
        } else {
            step = automaticStep(wholeNumberTicks ? max(1, desiredStep) : desiredStep)
        }

        let formatter = kind == .date ? dateFormatter(span: span) : nil
        func tick(_ value: Double) -> Tick {
            let unit = percentage ? 100.0 : 1
            let label = formatter?.string(from: Date(timeIntervalSince1970: value))
                ?? format(value * unit, step: step * unit) + (percentage ? "%" : "")
            return Tick(fraction: min(1, max(0, fraction(value))), label: label)
        }

        guard step.isFinite, step > 0 else { return [tick(domain.lowerBound), tick(domain.upperBound)] }
        let first = ceil(domain.lowerBound / step - 1e-10)
        let last = floor(domain.upperBound / step + 1e-10)
        let count = last - first + 1
        guard count.isFinite, (1 ... 1025).contains(count) else {
            return [tick(domain.lowerBound), tick(domain.upperBound)]
        }
        return (0 ..< Int(count)).compactMap { index in
            let value = (first + Double(index)) * step
            return value.isFinite ? tick(value) : nil
        }
    }

    private func automaticStep(_ desired: Double) -> Double {
        if kind == .date {
            let steps: [Double] = [1, 5, 15, 30, 60, 300, 900, 1800, 3600, 10_800, 21_600, 43_200, 86_400, 604_800]
            if let step = steps.first(where: { $0 >= desired }) { return step }
        }
        guard desired.isFinite, desired > 0 else { return desired }
        let unit = pow(10, floor(log10(desired)))
        let multiplier = [1.0, 2, 5, 10].first { unit * $0 >= desired } ?? 10
        return unit * multiplier
    }

    private func dateFormatter(span: Double) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        if span <= 120 {
            formatter.dateFormat = "HH:mm:ss"
        } else if span <= 86_400 {
            formatter.dateFormat = "HH:mm"
        } else if span <= 86_400 * 31 {
            formatter.dateFormat = "MMM d HH:mm"
        } else {
            formatter.dateFormat = "yyyy-MM-dd"
        }
        return formatter
    }

    private func format(_ value: Double, step: Double) -> String {
        guard value.isFinite else { return "—" }
        if abs(value) >= 1e7 || (value != 0 && abs(value) < 1e-6) {
            return String(format: "%.5g", value)
        }
        let decimals = step.isFinite && step > 0 ? min(10, max(0, Int(-floor(log10(step))) + 2)) : 6
        var text = String(format: "%.*f", decimals, value == 0 ? 0 : value)
        if decimals > 0 {
            while text.last == "0" { text.removeLast() }
            if text.last == "." { text.removeLast() }
        }
        return text
    }
}
