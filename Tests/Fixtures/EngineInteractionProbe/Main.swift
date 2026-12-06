import Foundation
import TerminalUIEngine

/// Private PTY fixture for engine interactions that do not belong in the application examples.
@MainActor
final class EngineInteractionProbe: TerminalApplication {
    let host: TerminalHost
    let resizeProbe: Bool
    var field = "Click to place caret: 界 café"
    var editor = "Editable scratchpad\nPaste multiple lines here."
    var status = "Probe ready"
    var savedWidth: Int?

    init(host: TerminalHost, resizeProbe: Bool) {
        self.host = host
        self.resizeProbe = resizeProbe
    }

    func view() -> Element {
        if resizeProbe {
            return .column([
                .row(spacing: 1, [
                    .panel(title: "Files", content: .text("File list"))
                        .layoutSizing(height: .flexible())
                        .resizable(id: "files", edge: .trailing, minimum: 12, maximum: 30, preferredSize: 18) { self.savedWidth = $0 },
                    .panel(title: "Details", content: .paragraph("Fill the remaining cells"))
                        .layoutSizing(width: .flexible(minimum: 22), height: .flexible()),
                ]).height(.fill()),
                .statusBar("Saved width: \(savedWidth.map(String.init) ?? "pending")"),
            ])
        }
        return .column(
            spacing: 1,
            [
                .text("Engine interaction probe").role(.heading),
                .button("Change theme", id: "theme"),
                .scrollView(
                    id: "outer",
                    content: .column(
                        spacing: 1,
                        [
                            .textField(id: "field", value: field),
                            .textEditor(id: "editor", value: editor).height(.fixed(4)),
                            .textField(id: "disabled", value: "Disabled field").enabled(false),
                            .panel(
                                title: "Nested scrolling",
                                content: .scrollView(
                                    id: "nested",
                                    content:
                                        .column((0..<20).map { .text("Nested row \($0)") })
                                ).height(.fixed(4))),
                            .paragraph([
                                TextSpan("Ready", role: .success), TextSpan(" Modified", role: .warning),
                                TextSpan(" Conflict", role: .error),
                            ]),
                            .column((0..<30).map { .text("Outer row \($0)") }),
                        ])
                ).height(.fill()),
                .statusBar(status),
            ])
    }

    func handle(_ action: UIAction) {
        switch action {
        case .textChanged("field", let value): field = value
        case .textChanged("editor", let value): editor = value
        case .activated("theme"): host.theme = .light
        case .unhandledKey(.altCharacter("x")):
            Task {
                do {
                    try await host.runInTerminal("/dev/null/terminalui-missing-command")
                } catch TerminalCommandError.launchFailed {
                    status = "Launch failed"
                } catch {
                    status = "Unexpected command error"
                }
                host.invalidate()
            }
        case .unhandledKey(.controlC): host.stop()
        default: break
        }
    }
}

@main
struct Main {
    @MainActor static func main() async throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--image-probe" {
            let host = TerminalHost()
            let png = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
            try await host.run(ImagePreviewProbe(host: host, png: png))
            return
        }
        let resizeProbe = CommandLine.arguments.contains("--resize-probe")
        let host = TerminalHost(configuration: .init(colorCapability: .trueColor, mouseEnabled: true, mouseDragEnabled: resizeProbe), theme: .nord())
        try await host.run(EngineInteractionProbe(host: host, resizeProbe: resizeProbe))
    }
}

@MainActor
private final class ImagePreviewProbe: TerminalApplication {
    let host: TerminalHost
    let png: Data
    var moved = false
    var covered = false
    var scrolling = false
    var fillsImage = false
    var status = "Ready"

    init(host: TerminalHost, png: Data) {
        self.host = host
        self.png = png
    }

    func view() -> Element {
        let preview = Element.imagePreview(png: png, altText: "Image fallback", mode: .native, aspectRatio: fillsImage ? .fill : .fit)
            .width(.fixed(moved ? 22 : 20))
            .height(.fixed(5))
        let content = scrolling ? Element.scrollView(id: "image-scroll", content: preview) : preview
        let pane = Element.column([
            .text(status),
            .row(moved ? [.text("  ").width(.fixed(2)), content] : [content]),
        ])
        return pane.overlay(covered ? .dialog(id: "cover", title: "Covered", content: .text("Dialog")) : nil)
    }

    func handle(_ action: UIAction) {
        switch action {
        case .unhandledKey(.character("f")): fillsImage.toggle()
        case .unhandledKey(.character("m")): moved.toggle()
        case .unhandledKey(.character("o")): covered.toggle()
        case .unhandledKey(.character("s")): scrolling.toggle()
        case .unhandledKey(.character("x")):
            Task {
                do {
                    try await host.runInTerminal("true")
                    status = "Resumed"
                } catch {
                    status = "Launch failed"
                }
                host.invalidate()
            }
        case .unhandledKey(.controlC): host.stop()
        default: break
        }
    }
}
