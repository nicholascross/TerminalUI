import Foundation
import TerminalUIEngine

private struct BuildComparison {
    let platform: String
    let before: Int
    let after: Int
}

private struct BuildSample {
    let number: Int
    let seconds: Int
    let average: Int
}

private struct LoadSample {
    let second: Int
    let percentage: Int
}

/// A small raw-engine application: values live here; the host retains focus and scrolling by control ID.
@MainActor
final class EngineApplication: TerminalApplication {
    let host: TerminalHost
    let screenshot: Data
    var selection = "layout"
    var imageMode = ImagePreviewMode.auto
    var chartSelection = "horizontal"
    var note = "Edit this in-memory note."
    var selectedFormats: Set<String> = ["json"]
    let topics = [
        ListRow(id: "layout", title: "Layout"), ListRow(id: "input", title: "Input"),
        ListRow(id: "state", title: "State"), ListRow(id: "images", title: "Images"),
        ListRow(id: "charts", title: "Charts"),
    ]
    let formats = [
        ListRow(id: "json", title: "JSON"), ListRow(id: "csv", title: "CSV"), ListRow(id: "html", title: "HTML"),
    ]
    private let comparisons = [
        BuildComparison(platform: "Linux", before: 34, after: 26),
        BuildComparison(platform: "macOS", before: 39, after: 31),
        BuildComparison(platform: "Windows", before: 44, after: 36),
    ]
    private let builds = [
        BuildSample(number: 101, seconds: 34, average: 34),
        BuildSample(number: 102, seconds: 28, average: 31),
        BuildSample(number: 103, seconds: 31, average: 31),
        BuildSample(number: 104, seconds: 24, average: 28),
    ]
    private let cpuLoad = [
        LoadSample(second: 0, percentage: 20),
        LoadSample(second: 7, percentage: 20),
        LoadSample(second: 8, percentage: 95),
        LoadSample(second: 9, percentage: 20),
        LoadSample(second: 16, percentage: 20),
    ]

    init(host: TerminalHost, screenshot: Data) {
        self.host = host
        self.screenshot = screenshot
    }

    func view() -> Element {
        .column(
            spacing: 1,
            [
                .text("TerminalUI Engine").role(.heading),
                .row(
                    spacing: 1,
                    [
                        .panel(title: "Topics", content: .list(id: "topics", rows: topics, selection: selection))
                            .width(.fixed(18)),
                        .panel(title: "Details", content: .column([
                            SegmentedPicker(
                                id: "topic-picker", tabs: topics.map { Tab(id: $0.id, title: $0.title) }, selection: selection,
                            ),
                            details,
                        ])).width(.fill()),
                    ]
                ).height(.fill()),
                .textField(id: "note", value: note),
                .row(spacing: 1, [
                    .panel(title: "Formats ↑/↓", content: MultiSelectList(
                        id: "formats-vertical", rows: formats, selection: selectedFormats,
                    )).width(.fixed(18)),
                    .panel(title: "Formats ←/→", content: MultiSelectList(
                        id: "formats-horizontal", rows: formats, selection: selectedFormats, axis: .horizontal, spacing: 1,
                    )).width(.fill()),
                ]).height(.fixed(formats.count + 2)),
                .button("Quit", id: "quit"),
                .statusBar("Tab focus · Arrows move · Space toggles formats · Ctrl-C quit"),
            ])
    }

    private var details: Element {
        if selection == "charts" {
            return .column([
                .segmentedPicker(id: "chart-picker", tabs: [
                    Tab(id: "horizontal", title: "Horizontal"), Tab(id: "vertical", title: "Vertical"),
                    Tab(id: "grouped", title: "Grouped"), Tab(id: "share", title: "Capacity"), Tab(id: "trend", title: "Trend"),
                    Tab(id: "line", title: "Line"), Tab(id: "spike", title: "Spike"),
                ], selection: chartSelection),
                chartDetails,
            ]).height(.fill())
        }
        if selection == "images" {
            return .column([
                .segmentedPicker(id: "image-mode", tabs: [
                    Tab(id: ImagePreviewMode.auto.rawValue, title: "Auto"),
                    Tab(id: ImagePreviewMode.native.rawValue, title: "Native"),
                    Tab(id: ImagePreviewMode.sampled.rawValue, title: "Sampled"),
                ], selection: imageMode.rawValue),
                .imagePreview(png: screenshot, altText: "Screenshot of the Layout demo’s command menu", mode: imageMode),
            ]).height(.fill())
        }
        return .scrollView(id: "details", content: .paragraph(description)).height(.fill())
    }

    private var chartDetails: Element {
        switch chartSelection {
        case "grouped":
            BarChart(xAxis: .init(label: "Build time (s)")) {
                BarSeries("Before", comparisons, category: \.platform, value: \.before)
                BarSeries("After", comparisons, category: \.platform, value: \.after)
            }.height(.fill())
        case "share":
            BarChart(arrangement: .normalized) {
                BarSeries("Used", [BarChartEntry("Runner A", value: 72), .init("Runner B", value: 36)],
                          category: \.label, value: \.value)
                BarSeries("Free", [BarChartEntry("Runner A", value: 48), .init("Runner B", value: 54)],
                          category: \.label, value: \.value)
            }.height(.fill())
        case "trend":
            .column([
                .row(spacing: 1, [.text("Recent builds (s)"), .sparkline(builds.map(\.seconds))]),
                Chart(xAxis: .init(ticks: .every(1)), yAxis: .init(domain: 0 ... 40, ticks: .every(10))) {
                    BarPlot {
                        BarSeries("Build time", builds, x: \.number, y: \.seconds)
                    }
                    LinePlot {
                        LineSeries("Rolling average", builds, x: \.number, y: \.average)
                    }
                    Rule(y: 30, label: "Target")
                }.height(.fill()),
            ]).height(.fill())
        case "line":
            LineChart(xAxis: .init(label: "Build number"), yAxis: .init(domain: 20 ... 40, ticks: .every(5), label: "Seconds")) {
                LineSeries("Build time", builds, x: \.number, y: \.seconds)
            }.height(.fill())
        case "spike":
            LineChart(xAxis: .init(ticks: .every(4), label: "Seconds"),
                      yAxis: .init(domain: 0 ... 100, ticks: .every(25), label: "Load (%)")) {
                LineSeries("CPU load", cpuLoad, x: \.second, y: \.percentage)
            }.height(.fill())
        default:
            .barChart([
                .init("Linux", value: -4), .init("macOS", value: 2.5), .init("Windows", value: 8),
            ], axis: chartSelection == "vertical" ? .vertical : .horizontal, legend: "Build time change (s)")
                .height(chartSelection == "vertical" ? .fill() : .content)
        }
    }

    private var description: String {
        switch selection {
        case "input": "TerminalHost decodes input, routes it to the focused control and sends application actions to handle(_:)."
        case "state":
            "The application applies text and selection changes to its own values. Stable control IDs preserve engine-owned focus, caret and viewport state."
        default: "Compose raw Element values into rows, columns and panels. The engine measures and renders the tree for the available terminal size."
        }
    }

    func handle(_ action: UIAction) {
        switch action {
        case .selectionChanged("topics", let id), .selectionChanged("topic-picker", let id): selection = id
        case .selectionChanged("image-mode", let id):
            if let mode = ImagePreviewMode(rawValue: id) { imageMode = mode }
        case .selectionChanged("chart-picker", let id): chartSelection = id
        case .selectionChanged("formats-vertical", let id), .selectionChanged("formats-horizontal", let id):
            if !selectedFormats.insert(id).inserted { selectedFormats.remove(id) }
        case .textChanged("note", let value): note = value
        case .activated("quit"), .unhandledKey(.controlC): host.stop()
        default: break
        }
    }
}

@main
struct EngineDemo {
    @MainActor static func main() async throws {
        let arguments = CommandLine.arguments
        let host = TerminalHost(configuration: .init(mouseEnabled: !arguments.contains("--no-mouse")), theme: .nord())
        guard let screenshotURL = Bundle.module.url(forResource: "layout-commands", withExtension: "png") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let app = EngineApplication(host: host, screenshot: try Data(contentsOf: screenshotURL))
        if arguments.contains("--preview") {
            for line in host.preview(RawApplicationPresentation(app)) { print(line) }
        } else {
            try await host.run(app)
        }
    }
}
