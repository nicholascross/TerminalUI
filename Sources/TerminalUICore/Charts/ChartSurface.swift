struct ChartSurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    private struct Measurement: Hashable {
        let height: Int
        let hasXLabel: Bool
        let hasYLabel: Bool
        let hasXTicks: Bool
        let legend: [String]
    }

    private struct LegendEntry {
        let style: ChartData.SeriesStyle?
        let label: String
        let column: Int
        let row: Int
    }

    private let data: ChartData
    private let positionScale: ChartScale
    private let amountScale: ChartScale
    private let measurement: Measurement
    private let xLabel: String
    private let yLabel: String

    private var xScale: ChartScale { data.horizontal ? amountScale : positionScale }
    private var yScale: ChartScale { data.horizontal ? positionScale : amountScale }

    init(_ contents: [ChartContent], xAxis: ChartAxis, yAxis: ChartAxis, legend: ChartLegend) {
        let data = ChartData(contents)
        self.data = data
        xLabel = TextContent.firstLine(of: xAxis.label ?? "")
        yLabel = TextContent.firstLine(of: yAxis.label ?? "")
        let positionAxis = data.horizontal ? yAxis : xAxis
        var amountAxis = data.horizontal ? xAxis : yAxis
        if data.normalized, amountAxis.domain == nil { amountAxis.domain = 0 ... 1 }
        let positionDirection: StackLayout.Axis = data.horizontal ? .vertical : .horizontal
        var positions = data.positions
        if positions.first?.kind == nil || positions.first?.kind == .number {
            positions += data.rules.filter { $0.axis == positionDirection }.map { .number($0.value) }
        }
        let amounts = data.amounts + data.rules.filter { $0.axis != positionDirection }.map(\.value)
        positionScale = ChartScale(positions, options: positionAxis, discreteNumbers: true)
        amountScale = ChartScale(amounts.map(ChartValue.number), options: amountAxis, percentage: data.normalized)
        let horizontalRows = data.bars.map { min(20, $0.bands.count) * min(4, $0.slotCount) }.max() ?? 0
        measurement = Measurement(height: data.message == nil ? max(8, min(20, horizontalRows)) : 1,
                                  hasXLabel: !xLabel.isEmpty, hasYLabel: !yLabel.isEmpty,
                                  hasXTicks: Self.showsTicks(xAxis.ticks),
                                  legend: legend == .automatic ? data.legend.map(\.label) : [])
    }

    var measurementKey: AnyHashable? { measurement }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        let height = measurement.height + (measurement.hasXTicks ? 2 : 0)
            + (measurement.hasXLabel ? 1 : 0) + (measurement.hasYLabel ? 1 : 0)
            + legendEntries(width: context.width).height
        return WidgetSize(width: min(48, context.width), height: height)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        if let message = data.message {
            drawing.write(CellWidth.truncate(message, width: drawing.size.width), row: 0, style: drawing.resolved(.warning))
            return
        }
        let width = drawing.size.width
        let height = drawing.size.height
        guard width > 0, height > 0 else { return }

        let minimumLegendRows = !data.lines.isEmpty && height >= 3 ? 1 : 0
        let legend = legendEntries(width: width, maximumRows: max(minimumLegendRows, height - 4))
        let hasYTitle = measurement.hasYLabel && height - legend.height >= 6
        let hasXTitle = measurement.hasXLabel && height - legend.height >= 6
        let top = hasYTitle ? 1 : 0
        let available = height - top - (hasXTitle ? 1 : 0) - legend.height
        let showsXLabels = measurement.hasXTicks && (available >= 4 || (available == 3 && !data.lines.isEmpty))
        let xAxisRows = showsXLabels ? min(2, available - 2) : 0
        let plotHeight = available - xAxisRows
        let yTicks = yScale.ticks(target: max(1, plotHeight / 2))
        let gutter = yTicks.isEmpty || width < 6 ? 0 : min(width / 3, (yTicks.map { CellWidth.length(of: $0.label) }.max() ?? 0) + 2)
        let ruleLabelWidth = data.rules.filter { $0.axis == .vertical && (0 ... 1).contains(yScale.fraction($0.value)) }
            .compactMap { $0.label.map { CellWidth.length(of: TextContent.firstLine(of: $0)) } }.max() ?? 0
        let trailing = yScale.kind == .number && width >= 16 && ruleLabelWidth > 0 ? min(width / 4, ruleLabelWidth + 1) : 0
        let plotWidth = width - gutter - trailing
        let bands = data.bars.map(\.slotCount).max() ?? 0
        let positionCells = data.horizontal ? plotHeight : plotWidth
        let inset = bands > 0 && positionScale.kind != .category
            ? min(max(1, bands), max(0, (positionCells - 3) / 4)) : 0
        let area = ChartArea(column: gutter, row: top, width: plotWidth, height: plotHeight,
                             xInset: data.horizontal ? 0 : inset, yInset: data.horizontal ? inset : 0,
                             xCategorical: xScale.kind == .category, yCategorical: yScale.kind == .category)

        drawAxes(area, yTicks: yTicks, xAxisRows: xAxisRows, in: &drawing)
        if hasYTitle { drawing.write(CellWidth.truncate(yLabel, width: width), row: 0, style: drawing.resolved(.secondary)) }
        if hasXTitle {
            drawing.write(CellWidth.truncate(xLabel, width: plotWidth), row: height - legend.height - 1,
                          column: gutter, style: drawing.resolved(.secondary))
        }
        if !data.bars.isEmpty {
            let zero = amountScale.fraction(0)
            if zero > 0 && zero < 1 {
                drawRule(fraction: zero, vertical: data.horizontal, area: area, in: &drawing)
            }
        }
        for rule in data.rules {
            let vertical = rule.axis == .horizontal
            let scale = vertical ? xScale : yScale
            if scale.kind == .number {
                drawRule(fraction: scale.fraction(rule.value), vertical: vertical, area: area, in: &drawing)
            }
        }
        for bars in data.bars {
            drawBars(bars, area: area, in: &drawing)
        }
        drawLines(in: area, drawing: &drawing)
        for rule in data.rules {
            drawRuleLabel(rule, area: area, in: &drawing)
        }
        for entry in legend.entries {
            let row = height - legend.height + entry.row
            if let style = entry.style {
                drawing.write(style.glyph, row: row, column: entry.column, style: style.resolve(in: drawing))
            }
            drawing.write(entry.label, row: row, column: entry.column + (entry.style == nil ? 0 : 2), style: drawing.resolved(.normal))
        }
    }

    private static func showsTicks(_ ticks: ChartTicks) -> Bool {
        if case .hidden = ticks { return false }
        return true
    }

    private func legendEntries(width: Int, maximumRows: Int = 4096) -> (entries: [LegendEntry], height: Int) {
        guard width >= 3, maximumRows > 0, !measurement.legend.isEmpty else { return ([], 0) }
        var result: [LegendEntry] = []
        var row = 0
        var column = 0
        for style in data.legend {
            let label = CellWidth.truncate(style.label, width: width - 2)
            let length = CellWidth.length(of: label) + 2
            if column + length > width {
                row += 1
                column = 0
            }
            if row >= maximumRows {
                let last = result.removeLast()
                result.append(LegendEntry(style: nil, label: "…", column: last.column, row: last.row))
                break
            }
            result.append(LegendEntry(style: style, label: label, column: column, row: row))
            column += length + 2
        }
        return (result, (result.last?.row ?? -1) + 1)
    }

    private func drawAxes(_ area: ChartArea, yTicks: [ChartScale.Tick], xAxisRows: Int, in drawing: inout SurfaceDrawing) {
        let style = drawing.resolved(.secondary)
        if area.column > 0 {
            let axisX = area.column - 1
            for row in area.rows.clamped(to: drawing.visibleRows) {
                drawing.write("│", row: row, column: axisX, style: style)
            }
            var labels: [Int: (label: String, distance: Double)] = [:]
            for tick in yTicks {
                let row = area.y(tick.fraction)
                let distance = abs(Double(row - area.row) - area.projectedY(tick.fraction))
                if let existing = labels[row], existing.distance <= distance { continue }
                labels[row] = (tick.label, distance)
            }
            for (row, tick) in labels {
                let text = CellWidth.truncate(tick.label, width: axisX)
                drawing.write(text, row: row, column: axisX - CellWidth.length(of: text), style: style)
                drawing.write("┤", row: row, column: axisX, style: style)
            }
        }

        guard xAxisRows > 0 else { return }
        let axisY = area.rows.upperBound
        let showsBaseline = xAxisRows == 2
        if showsBaseline {
            if area.column > 0 { drawing.write("└", row: axisY, column: area.column - 1, style: style) }
            drawing.write(String(repeating: "─", count: area.width), row: axisY, column: area.column, style: style)
        }
        let ticks = xScale.ticks(target: max(1, area.width / (xScale.kind == .date ? 15 : 5)))
        var nextColumn = area.column
        for tick in ticks {
            let tickX = area.x(tick.fraction)
            let text = CellWidth.truncate(tick.label, width: area.width)
            let length = CellWidth.length(of: text)
            let column = min(area.columns.upperBound - length, max(area.column, tickX - length / 2))
            guard column >= nextColumn else { continue }
            if showsBaseline { drawing.write("┬", row: axisY, column: tickX, style: style) }
            drawing.write(text, row: axisY + xAxisRows - 1, column: column, style: style)
            nextColumn = column + length + 1
        }
    }

    private func drawRule(fraction: Double, vertical: Bool, area: ChartArea, in drawing: inout SurfaceDrawing) {
        guard (0 ... 1).contains(fraction) else { return }
        let style = drawing.resolved(.secondary)
        if vertical {
            let column = area.x(fraction)
            for row in area.rows.clamped(to: drawing.visibleRows) {
                drawing.write("┊", row: row, column: column, style: style)
            }
        } else if !data.lines.isEmpty {
            ChartLineRaster.drawGuide(at: fraction, in: area, style: style, drawing: &drawing)
        } else {
            drawing.write(String(repeating: "┄", count: area.width), row: area.y(fraction), column: area.column, style: style)
        }
    }

    private func drawRuleLabel(_ rule: Rule, area: ChartArea, in drawing: inout SurfaceDrawing) {
        guard let label = rule.label else { return }
        let vertical = rule.axis == .horizontal
        let scale = vertical ? xScale : yScale
        let fraction = scale.fraction(rule.value)
        guard scale.kind == .number, (0 ... 1).contains(fraction) else { return }
        let available = vertical ? area.width : drawing.size.width - area.columns.upperBound - 1
        guard available > 0 else { return }
        let text = CellWidth.truncate(TextContent.firstLine(of: label), width: available)
        let length = CellWidth.length(of: text)
        let column = vertical ? min(area.x(fraction), area.columns.upperBound - length) : drawing.size.width - length
        drawing.write(text, row: vertical ? area.row : area.y(fraction), column: column, style: drawing.resolved(.secondary))
    }

    private func drawBars(_ bars: ChartData.Bars, area: ChartArea, in drawing: inout SurfaceDrawing) {
        let cross = data.horizontal ? area.rows : area.columns
        let main = data.horizontal ? area.columns : area.rows
        let positioned = bars.bands.compactMap { band -> (ChartData.Band, Int)? in
            guard let fraction = positionScale.fraction(band.position), (0 ... 1).contains(fraction) else { return nil }
            return (band, data.horizontal ? area.y(fraction) : area.x(fraction))
        }
        let centers = Array(Set(positioned.map { $0.1 })).sorted()
        let spacing = zip(centers, centers.dropFirst()).map { $1 - $0 }.min() ?? cross.count
        let slotCount = max(1, bars.slotCount)
        let room = spacing > slotCount ? spacing - 1 : spacing
        let width = max(1, min(room, slotCount * 2 + 1))
        let slots = min(width, slotCount)
        for (band, center) in positioned {
            let first = max(cross.lowerBound, min(center - width / 2, cross.upperBound - width))
            for segment in band.segments where segment.start != segment.end && segment.slot < slots {
                let low = min(segment.start, segment.end)
                let high = max(segment.start, segment.end)
                let start = min(1, max(0, amountScale.fraction(low)))
                let end = min(1, max(0, amountScale.fraction(high)))
                let lower = Int((start * Double(main.count)).rounded())
                let upper = Int((end * Double(main.count)).rounded())
                guard upper > lower else { continue }
                let slotStart = first + width * segment.slot / slots
                let slotEnd = first + width * (segment.slot + 1) / slots
                guard slotEnd > slotStart else { continue }
                let bandEnd = slotEnd - (slots > 1 && slotEnd - slotStart > 1 ? 1 : 0)
                let style = segment.style.resolve(in: drawing)
                if data.horizontal {
                    let text = String(repeating: segment.style.glyph, count: upper - lower)
                    for row in (slotStart ..< bandEnd).clamped(to: drawing.visibleRows) {
                        drawing.write(text, row: row, column: area.column + lower, style: style)
                    }
                } else {
                    let text = String(repeating: segment.style.glyph, count: bandEnd - slotStart)
                    let rows = (main.upperBound - upper) ..< (main.upperBound - lower)
                    for row in rows.clamped(to: drawing.visibleRows) {
                        drawing.write(text, row: row, column: slotStart, style: style)
                    }
                }
            }
        }
    }

    private func drawLines(in area: ChartArea, drawing: inout SurfaceDrawing) {
        typealias Marker = (column: Int, row: Int)
        let visibleRows = drawing.visibleRows
        guard area.rows.overlaps(visibleRows) else { return }
        var markers: [(String, TextStyle, [Marker])] = []
        for line in data.lines {
            let style = line.style.resolve(in: drawing)
            var raster = ChartLineRaster(area: area, visibleRows: visibleRows)
            var previous: PlotPoint?
            var previousMarker: Marker?
            var seriesMarkers: [Marker] = []
            for sample in line.samples {
                guard sample.y.isFinite, let x = xScale.fraction(sample.x) else {
                    previous = nil
                    previousMarker = nil
                    continue
                }
                let point = PlotPoint(x: x, y: yScale.fraction(sample.y))
                if let (start, end) = previous?.clipped(to: point) {
                    raster.stroke(from: start, to: end)
                }
                previous = point
                guard point.isInside else { continue }
                let marker = (column: area.x(point.x), row: area.y(point.y))
                if let previousMarker, abs(marker.column - previousMarker.column) < 4, abs(marker.row - previousMarker.row) < 2 {
                    continue
                }
                previousMarker = marker
                seriesMarkers.append(marker)
            }
            raster.draw(style: style, in: &drawing)
            markers.append((line.style.glyph, style, seriesMarkers))
        }
        for (glyph, style, seriesMarkers) in markers {
            for marker in seriesMarkers where visibleRows.contains(marker.row) {
                drawing.write(glyph, row: marker.row, column: marker.column, style: style)
            }
        }
    }
}

public extension Element {
    static func chart(
        xAxis: ChartAxis = .init(), yAxis: ChartAxis = .init(), legend: ChartLegend = .automatic,
        @ChartContentBuilder content: () -> [ChartContent],
    ) -> Self {
        .chart(content(), xAxis: xAxis, yAxis: yAxis, legend: legend)
    }

    package static func chart(_ contents: [ChartContent], xAxis: ChartAxis, yAxis: ChartAxis, legend: ChartLegend) -> Self {
        .surface(ChartSurface(contents, xAxis: xAxis, yAxis: yAxis, legend: legend)).width(.fill()).role(.accent)
    }
}
