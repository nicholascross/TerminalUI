import Foundation
import TerminalUIEngine

/// A small raw-engine application: values live here; the host retains focus and scrolling by control ID.
@MainActor
final class EngineApplication: TerminalApplication {
    let host: TerminalHost
    let screenshot: Data
    var selection = "layout"
    var imageMode = ImagePreviewMode.auto
    var note = "Edit this in-memory note."
    var selectedFormats: Set<String> = ["json"]
    let topics = [
        ListRow(id: "layout", title: "Layout"), ListRow(id: "input", title: "Input"),
        ListRow(id: "state", title: "State"), ListRow(id: "images", title: "Images"),
    ]
    let formats = [
        ListRow(id: "json", title: "JSON"), ListRow(id: "csv", title: "CSV"), ListRow(id: "html", title: "HTML"),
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
        if selection == "images" {
            return .column([
                .segmentedPicker(id: "image-mode", tabs: [
                    Tab(id: ImagePreviewMode.auto.rawValue, title: "Auto"),
                    Tab(id: ImagePreviewMode.native.rawValue, title: "Native"),
                    Tab(id: ImagePreviewMode.sampled.rawValue, title: "Sampled"),
                ], selection: imageMode.rawValue),
                .imagePreview(png: screenshot, altText: "Screenshot of the Layout demo’s command menu",
                              width: 48, height: 10, mode: imageMode),
            ])
        }
        return .scrollView(id: "details", content: .paragraph(description)).height(.fill())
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
