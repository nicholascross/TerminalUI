import TerminalUI
import TerminalUIEngine
import Testing

struct BarChartTests {
    @Test func `signed values share a scale and redraw when data or width changes`() {
        let engine = UIEngine()
        func render(loss: Double, width: Int) -> [String] {
            engine.render(.barChart([
                .init("Loss", value: loss), .init("Gain", value: 8), .init("Zero", value: 0),
            ]), width: width, height: 3)
        }

        #expect(render(loss: -4, width: 20) == [
            "Loss ████│        -4",
            "Gain     │███████  8",
            "Zero     │         0",
        ])
        #expect(render(loss: -8, width: 20)[0] == "Loss ██████│      -8")
        #expect(render(loss: -4, width: 4) == ["… -4", "…  8", "…  0"])
    }

    @Test func `wide labels and extreme values stay within their columns`() {
        let entries: [BarChartEntry] = [
            .init("東京駅\nIgnored", value: -Double.greatestFiniteMagnitude),
            .init("New York", value: Double.greatestFiniteMagnitude),
            .init("Missing", value: .infinity),
            .init("Unavailable", value: .nan),
        ]
        let lines = UIEngine().render(.barChart(entries), width: 37, height: 4)
        let axes = lines.compactMap { line in
            line.firstIndex(of: "│").map { CellWidth.length(of: String(line[..<$0])) }
        }
        #expect(axes.count == 4)
        #expect(Set(axes).count == 1)
        #expect(lines[0].hasPrefix("東京… "))
        #expect(lines[0].contains("█│"))
        #expect(lines[1].contains("│█"))
        #expect(lines[2].hasSuffix("—"))
        #expect(lines[3].hasSuffix("—"))
        #expect(!lines[2].contains("█"))
        #expect(!lines[3].contains("█"))
    }

    @MainActor
    @Test func `legend uses the bar style and takes one content row`() {
        let entries: [BarChartEntry] = [.init("Build", value: 2.5)]
        let app = TerminalApp(root: TerminalUI.Column {
            TerminalUI.BarChart(entries, legend: "Seconds")
            TerminalUI.Text("Footer")
        })
        #expect(app.preview(width: 20, height: 4) == [
            "Build │█████████ 2.5",
            "█ Seconds           ",
            "Footer              ",
            "                    ",
        ])

        let chart = TerminalUIEngine.BarChart(entries, legend: "Seconds").role(.success)
        let grid = UIEngine().renderGrid(chart, width: 20, height: 2)
        #expect(grid[7, 0]?.style == grid[0, 1]?.style)
        #expect(grid[7, 0]?.style != grid[2, 1]?.style)
    }

    @Test func `legend can be added or omitted when there are no entries`() {
        let engine = UIEngine()
        func render(legend: String?) -> [String] {
            engine.render(.column([
                .barChart([], legend: legend), .text("End"),
            ]), width: 10, height: 2)
        }

        #expect(render(legend: nil) == ["End       ", "          "])
        #expect(render(legend: "Seconds") == ["█ Seconds ", "End       "])
        #expect(render(legend: "") == ["End       ", "          "])
    }

    @Test func `vertical bars share a baseline with labels and values below the plot`() {
        let chart = TerminalUIEngine.BarChart([
            .init("Loss", value: -4), .init("Gain", value: 8), .init("Zero", value: 0),
        ], axis: .vertical, legend: "Seconds")
        let engine = UIEngine()
        let grid = engine.renderGrid(chart, width: 17, height: 8)

        #expect(grid.lines == [
            "       ███       ",
            "       ███       ",
            "       ███       ",
            "─────────────────",
            " ███             ",
            "Loss  Gain  Zero ",
            " -4     8     0  ",
            "█ Seconds        ",
        ])
        #expect(grid[7, 0]?.style == grid[0, 7]?.style)
        #expect(engine.render(chart, width: 17, height: 3) == [
            "Loss  Gain  Zero ",
            " -4     8     0  ",
            "█ Seconds        ",
        ])
    }

    @MainActor
    @Test func `vertical charts have a measured height and show when categories overflow`() {
        let entries: [BarChartEntry] = [.init("A", value: 1), .init("B", value: 2), .init("C", value: 3)]
        let app = TerminalApp(root: TerminalUI.Column {
            TerminalUI.BarChart(entries, axis: .vertical)
            TerminalUI.Text("Footer")
        })
        let lines = app.preview(width: 12, height: 12)
        #expect(lines[7].contains("─"))
        #expect(lines[8].contains("C"))
        #expect(lines[9].contains("3"))
        #expect(lines[10].hasPrefix("Footer"))

        let narrow = UIEngine().render(.barChart(entries, axis: .vertical), width: 2, height: 4)
        #expect(narrow[2] == "A…")
        #expect(narrow[3] == "1 ")
    }
}
