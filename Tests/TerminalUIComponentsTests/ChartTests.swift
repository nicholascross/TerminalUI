import Foundation
import TerminalUI
import TerminalUIEngine
import Testing

struct ChartTests {
    @Test func `grouped bars keep matching categories together and derive legend swatches`() throws {
        let before = [BarChartEntry("Linux", value: 2), .init("Windows", value: 6)]
        let after = [BarChartEntry("Windows", value: 4), .init("macOS", value: 1), .init("Linux", value: 3)]
        let chart = TerminalUIEngine.BarChart {
            BarSeries("Before", before, category: \.label, value: \.value)
            BarSeries("After", after, category: \.label, value: \.value)
        }
        let grid = UIEngine().renderGrid(chart, width: 42, height: 15)
        let labels = grid.lines.enumerated().compactMap { index, row in
            ["Linux", "Windows", "macOS"].first { row.contains($0) }.map { (index, $0) }
        }
        #expect(labels.map(\.1) == ["Linux", "Windows", "macOS"])
        let macOS = try #require(labels.last?.0)
        let macOSBand = grid.lines[(macOS - 2) ... (macOS + 1)].joined()
        #expect(macOSBand.contains("▒"))
        #expect(!macOSBand.contains("█"))
        #expect(grid.lines.last?.hasPrefix("█ Before  ▒ After") == true)

        let compact = UIEngine().render(chart, width: 42, height: 9).dropLast().joined()
        #expect(compact.contains("█"))
        #expect(compact.contains("▒"))
    }

    @Test func `normalized bars fill their band and signed stacks extend on each side of zero`() {
        let hidden = ChartAxis(ticks: .hidden)
        let normalized = TerminalUIEngine.BarChart(arrangement: .normalized, xAxis: hidden, yAxis: hidden) {
            BarSeries("Used", [BarChartEntry("A", value: 60), .init("B", value: 1)], category: \.label, value: \.value)
            BarSeries("Free", [BarChartEntry("B", value: 3), .init("A", value: 40)], category: \.label, value: \.value)
        }
        let normalizedRows = UIEngine().render(normalized, width: 20, height: 10)
        #expect(normalizedRows.contains(String(repeating: "█", count: 12) + String(repeating: "▒", count: 8)))
        #expect(normalizedRows.contains(String(repeating: "█", count: 5) + String(repeating: "▒", count: 15)))

        let domain = ChartAxis(domain: -10 ... 10, ticks: .hidden)
        let stacked = TerminalUIEngine.BarChart(arrangement: .stacked, xAxis: domain, yAxis: hidden) {
            BarSeries("Gain", [BarChartEntry("A", value: 4)], category: \.label, value: \.value)
            BarSeries("Loss", [BarChartEntry("A", value: -6)], category: \.label, value: \.value)
            BarSeries("Bonus", [BarChartEntry("A", value: 2)], category: \.label, value: \.value)
        }
        #expect(UIEngine().render(stacked, width: 20, height: 8).contains("    ▒▒▒▒▒▒████▓▓    "))
    }

    @Test func `combined plots share a fixed scale, and the legend uses plotted styles`() throws {
        struct Sample { let number: Int; let build: Int; let average: Int }
        let data = [Sample(number: 101, build: 34, average: 31), .init(number: 102, build: 24, average: 20)]
        let chart = TerminalUIEngine.Chart(yAxis: .init(domain: 0 ... 40, ticks: .every(10))) {
            BarPlot { BarSeries("Build time", data, x: \.number, y: \.build) }
            LinePlot { LineSeries("Average", data, x: \.number, y: \.average) }
            Rule(y: 20, label: "Target")
        }
        let grid = UIEngine().renderGrid(chart, width: 40, height: 13)
        let target = try #require(grid.lines.firstIndex { $0.hasSuffix("Target") })
        #expect(grid.lines[target].trimmingCharacters(in: .whitespaces).hasPrefix("20┤"))
        #expect(grid.lines[target].contains("◆"))
        #expect(grid.lines.contains { $0.contains("101") && $0.contains("102") })
        #expect(!grid.lines.joined().contains("101.5"))
        let legend = try #require(grid.lines.last)
        #expect(legend.hasPrefix("█ Build time  ◆ Average"))
        let firstLineMark = try #require(grid.lines.firstIndex { $0.contains("◆") })
        let row = grid.lines[firstLineMark]
        let column = try #require(row.firstIndex(of: "◆")).utf16Offset(in: row)
        #expect(grid[column, firstLineMark]?.style == grid[14, 12]?.style)
    }

    @Test func `fixed domains clip lines and non-finite values break strokes`() {
        struct Sample { let x: Double; let y: Double }
        let axis = ChartAxis(domain: 0 ... 1, ticks: .hidden)
        let outside = [Sample(x: -1, y: 0.5), .init(x: 2, y: 0.5)]
        let crossing = TerminalUIEngine.LineChart(xAxis: axis, yAxis: axis, legend: .hidden) {
            LineSeries("Crossing", outside, x: \.x, y: \.y)
        }
        let clippedStroke = UIEngine().render(crossing, width: 8, height: 4)[2]
        #expect(clippedStroke.unicodeScalars.filter { (0x2801 ... 0x28ff).contains($0.value) }.count == 8)
        let gap = [Sample(x: 0, y: 0), .init(x: 0.5, y: .nan), .init(x: 1, y: 1)]
        let disconnected = TerminalUIEngine.LineChart(xAxis: axis, yAxis: axis, legend: .hidden) {
            LineSeries("Gap", gap, x: \.x, y: \.y)
        }
        #expect(UIEngine().render(disconnected, width: 8, height: 4) == ["       ●", "        ", "        ", "●       "])
    }

    @Test func `shallow lines retain their slope in a compact chart with ticks and a legend`() {
        struct Sample { let x: Double; let y: Double }
        let axis = ChartAxis(domain: 0 ... 1)
        let points = [Sample(x: 0, y: 0.85), .init(x: 1, y: 0.55)]
        let chart = TerminalUIEngine.LineChart(xAxis: axis, yAxis: .init(domain: 0 ... 1, ticks: .every(0.25))) {
            LineSeries("Trend", points, x: \.x, y: \.y)
        }
        let lines = UIEngine().render(chart, width: 24, height: 4)
        let dots = lines[0].unicodeScalars.filter { (0x2801 ... 0x28ff).contains($0.value) }
        #expect(Set(dots).count > 1)
        #expect(lines[0].trimmingCharacters(in: .whitespaces).hasPrefix("1┤"))
        #expect(lines[1].trimmingCharacters(in: .whitespaces).hasPrefix("0┤"))
        #expect(lines[1].unicodeScalars.allSatisfy { !(0x2801 ... 0x28ff).contains($0.value) })
        #expect(lines[2].contains("0") && lines[2].contains("1"))
        #expect(lines[3].hasPrefix("● Trend"))

        let dense = (0 ..< 20).map { Sample(x: Double($0) / 19, y: 0.75) }
        let denseChart = TerminalUIEngine.LineChart(xAxis: .init(domain: 0 ... 1, ticks: .hidden),
                                                    yAxis: .init(domain: 0 ... 1, ticks: .hidden), legend: .hidden) {
            LineSeries("Trend", dense, x: \.x, y: \.y)
        }
        let stroke = UIEngine().render(denseChart, width: 20, height: 2)[0]
        #expect(stroke.filter { $0 == "●" }.count == 5)
        #expect(stroke.filter { $0 == " " }.isEmpty)
    }

    @MainActor
    @Test func `typed builders support conditional series, date ticks and sparklines`() {
        struct Visit { let time: Date; let count: Int }
        let visits = [Visit(time: Date(timeIntervalSince1970: 0), count: 1),
                      .init(time: Date(timeIntervalSince1970: 60), count: 4)]
        let view = TerminalUI.Column {
            TerminalUI.LineChart {
                for label in ["Visits"] {
                    LineSeries(label, visits, x: \.time, y: \.count)
                }
            }
            .xAxis(ticks: .every(30))
            .yAxis(domain: 0 ... 4, ticks: .every(2), label: "Count")
            .legend(.hidden)
            .height(.fixed(8))
            TerminalUI.Sparkline([1, 4, 2])
        }
        let lines = TerminalApp(root: view).preview(width: 45, height: 10)
        #expect(lines[0].hasPrefix("Count"))
        #expect(lines[7].contains("00:00:00"))
        #expect(lines[7].contains("00:01:00"))
        #expect(lines[8].hasPrefix("▁█▃"))
        #expect(!lines.joined().contains("Visits"))
    }
}
