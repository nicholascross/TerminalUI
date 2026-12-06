struct BarChartSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    private struct Row {
        let label: String
        let value: Double
        let text: String

        init(_ entry: BarChartEntry) {
            label = TextContent.firstLine(of: entry.label)
            value = entry.value.isFinite ? entry.value : 0
            if !entry.value.isFinite {
                text = "—"
            } else if value == 0 {
                text = "0"
            } else {
                let number = String(value)
                text = number.hasSuffix(".0") ? String(number.dropLast(2)) : number
            }
        }
    }

    private struct Measurement: Hashable {
        let labelWidth: Int
        let valueWidth: Int
        let legendWidth: Int
        let entryCount: Int
        let axis: StackLayout.Axis

        var legendHeight: Int { legendWidth > 0 ? 1 : 0 }

        var size: WidgetSize {
            guard entryCount > 0 else { return WidgetSize(width: legendWidth, height: legendHeight) }
            switch axis {
            case .horizontal:
                let width = labelWidth + max(12, labelWidth) + valueWidth + 2
                return WidgetSize(width: max(width, legendWidth), height: entryCount + legendHeight)
            case .vertical:
                let columnWidth = max(labelWidth, valueWidth, 3)
                let width = min(entryCount, 4096) * (columnWidth + 1) - 1
                return WidgetSize(width: max(width, legendWidth), height: 10 + legendHeight)
            }
        }
    }

    private let rows: [Row]
    private let legend: String
    private let measurement: Measurement
    private let magnitude: Double
    private let minimum: Double
    private let maximum: Double

    init(_ entries: [BarChartEntry], axis: StackLayout.Axis, legend: String?) {
        let rows = entries.map(Row.init)
        self.rows = rows
        let legend = TextContent.firstLine(of: legend ?? "")
        self.legend = legend
        measurement = Measurement(labelWidth: rows.lazy.map { CellWidth.length(of: $0.label) }.max() ?? 0,
                                  valueWidth: rows.lazy.map { $0.text.count }.max() ?? 0,
                                  legendWidth: legend.isEmpty ? 0 : CellWidth.length(of: legend) + 2,
                                  entryCount: rows.count, axis: axis)
        minimum = min(0, rows.lazy.map(\.value).min() ?? 0)
        maximum = max(0, rows.lazy.map(\.value).max() ?? 0)
        let largest = max(-minimum, maximum)
        magnitude = largest == 0 ? 1 : largest
    }

    var measurementKey: AnyHashable? { measurement }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        let size = measurement.size
        return WidgetSize(width: min(context.width, size.width), height: size.height)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    private func cells(for value: Double, within available: Int) -> Int {
        // Normalizing before adding the extents keeps the scale finite for any finite input.
        let extent = (-minimum / magnitude) + (maximum / magnitude)
        guard extent > 0 else { return 0 }
        return Int((abs(value) / magnitude * (Double(available) / extent)).rounded())
    }

    func draw(in drawing: inout SurfaceDrawing) {
        guard !rows.isEmpty else {
            drawLegend(at: 0, in: &drawing)
            return
        }
        switch measurement.axis {
        case .horizontal:
            drawHorizontal(in: &drawing)
            drawLegend(at: rows.count, in: &drawing)
        case .vertical:
            let showsLegend = !legend.isEmpty && drawing.size.height > 2
            let contentHeight = drawing.size.height - (showsLegend ? 1 : 0)
            drawVertical(height: contentHeight, in: &drawing)
            if showsLegend { drawLegend(at: contentHeight, in: &drawing) }
        }
    }

    private func drawHorizontal(in drawing: inout SurfaceDrawing) {
        let width = drawing.size.width
        let valueWidth = min(width, measurement.valueWidth)
        let available = width - valueWidth
        let showsBars = available >= 5
        let labelBudget = showsBars ? (available - 2) / 2 : max(0, available - 1)
        let labelWidth = min(measurement.labelWidth, labelBudget)
        let plotStart = labelWidth == 0 ? 0 : labelWidth + 1
        let barWidth = max(0, available - plotStart - 2) // Leave a cell each for zero and the gap before values.
        let leftWidth = cells(for: minimum, within: barWidth)
        let zero = plotStart + leftWidth
        let textStyle = drawing.resolved(.normal)
        let axisStyle = drawing.resolved(.secondary)
        let barStyle = drawing.resolved(drawing.role)

        for index in drawing.visibleRows.clamped(to: rows.indices) {
            let row = rows[index]
            drawing.write(CellWidth.truncate(row.label, width: labelWidth), row: index, style: textStyle, width: labelWidth)
            let text = CellWidth.truncate(row.text, width: valueWidth)
            drawing.write(text, row: index, column: width - CellWidth.length(of: text), style: textStyle)
            guard showsBars else { continue }

            drawing.write("│", row: index, column: zero, style: axisStyle)
            let length = cells(for: row.value, within: barWidth)
            let isNegative = row.value < 0
            let count = min(length, isNegative ? leftWidth : barWidth - leftWidth)
            let start = isNegative ? zero - count : zero + 1
            if count > 0 {
                drawing.write(String(repeating: "█", count: count), row: index, column: start, style: barStyle)
            }
        }
    }

    private func drawVertical(height: Int, in drawing: inout SurfaceDrawing) {
        let width = drawing.size.width
        guard width > 0, height > 0 else { return }
        let plotHeight = height >= 4 ? height - 2 : 0
        let labelRow = plotHeight
        let valueRow = labelRow + 1
        let overflow = rows.count > width
        let available = width - (overflow ? 1 : 0)
        let count = min(rows.count, available)
        if overflow { drawing.write("…", row: labelRow, column: available) }
        guard count > 0 else { return }
        let gap = available >= 3 * count - 1 ? 1 : 0
        let columnWidth = (available - gap * (count - 1)) / count
        let stride = columnWidth + gap

        let barHeight = max(0, plotHeight - 1)
        let zero = cells(for: maximum, within: barHeight)
        if plotHeight > 0, drawing.visibleRows.contains(zero) {
            let line = String(repeating: "─", count: stride * count - gap)
            drawing.write(line, row: zero, style: drawing.resolved(.secondary))
        }

        let barWidth = min(3, max(1, columnWidth - (gap == 0 ? 1 : 0)))
        let glyphs = String(repeating: "█", count: barWidth)
        let barStyle = drawing.resolved(drawing.role)
        let visibleRows = drawing.visibleRows
        for index in 0 ..< count {
            let entry = rows[index]
            let column = index * stride
            if visibleRows.contains(labelRow) {
                drawCentered(entry.label, row: labelRow, column: column, width: columnWidth, in: &drawing)
            }
            if valueRow < height, visibleRows.contains(valueRow) {
                drawCentered(entry.text, row: valueRow, column: column, width: columnWidth, in: &drawing)
            }
            let length = cells(for: entry.value, within: barHeight)
            let range = entry.value < 0 ? (zero + 1) ..< (zero + 1 + length) : (zero - length) ..< zero
            let barRows = range.clamped(to: 0 ..< plotHeight).clamped(to: visibleRows)
            for row in barRows {
                drawing.write(glyphs, row: row, column: column + (columnWidth - barWidth) / 2, style: barStyle)
            }
        }
    }

    private func drawCentered(_ text: String, row: Int, column: Int, width: Int, in drawing: inout SurfaceDrawing) {
        let clipped = CellWidth.truncate(text, width: width)
        let offset = (width - CellWidth.length(of: clipped)) / 2
        drawing.write(clipped, row: row, column: column + offset, style: drawing.resolved(.normal), width: width - offset)
    }

    private func drawLegend(at row: Int, in drawing: inout SurfaceDrawing) {
        guard !legend.isEmpty, drawing.visibleRows.contains(row) else { return }
        let width = drawing.size.width
        let textStart = width >= 3 ? 2 : 0
        if textStart > 0 { drawing.write("█", row: row, style: drawing.resolved(drawing.role)) }
        let text = CellWidth.truncate(legend, width: width - textStart)
        drawing.write(text, row: row, column: textStart, style: drawing.resolved(.normal))
    }
}

public extension Element {
    /// A passive bar chart with flexible width and an optional legend below the plot.
    static func barChart(_ entries: [BarChartEntry], axis: StackLayout.Axis = .horizontal, legend: String? = nil) -> Self {
        .surface(BarChartSurface(entries, axis: axis, legend: legend)).width(.fill()).role(.accent)
    }
}
