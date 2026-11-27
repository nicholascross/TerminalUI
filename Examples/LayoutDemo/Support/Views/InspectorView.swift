import TerminalUI

@TerminalComponent
struct InspectorView: TerminalView {
    @State private var page = "overview"
    let selection: String
    var description: String {
        switch selection {
        case "components": "Struct components retain local state across parent refreshes. The workspace shares the selected topic with the inspector while the command keeps its own draft."
        case "composer": "The command panel grows with wrapped input up to seven rows, then the editor scrolls. Enter submits and clears this in-memory draft; Shift+Enter inserts a newline."
        default: "When the right border of Topics is marked, drag it to resize the sidebar. The inspector wraps at its new width."
        }
    }

    var body: some TerminalView {
        Panel("Inspector", selection: $page) {
            PanelTab("Overview", id: "overview") {
                scrollPage("overview") { Paragraph(description) }
            }
            .keyboardShortcut(.altCharacter("o"))

            PanelTab("Examples", id: "examples") {
                scrollPage("examples") {
                    Column(spacing: 1) {
                        for index in 1 ... 12 {
                            Paragraph(
                                "Example \(index): resize the terminal; the inspector wraps at its assigned width while the sidebar keeps its requested width.",
                            )
                        }
                    }
                }
            }
            .keyboardShortcut(.altCharacter("e"))
        }
    }

    @ViewBuilder
    private func scrollPage<Content: TerminalView>(_ id: String, @ViewBuilder content: () -> Content) -> some TerminalView {
        let scroll = ScrollView(id: id, content: content)
            .shortcutHints("↑/↓ scroll · PgUp/PgDn page · Tab next pane")
        if page == id {
            scroll.focusTarget(Pane.inspector)
        } else {
            scroll
        }
    }
}
