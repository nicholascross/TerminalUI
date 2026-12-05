import TerminalUI
import TerminalUIBridge

struct RepositoryInspector: TerminalView {
    let title: String
    let output: String
    let revision: Int
    let showsCommit: Bool
    let hasNewer: Bool
    let hasOlder: Bool
    let newer: () -> Void
    let older: () -> Void

    var body: some TerminalView {
        Panel("Inspect · \(title)") {
            Column {
                if showsCommit {
                    Row(spacing: 1) {
                        Button("Newer").enabled(hasNewer).onActivate { newer() }
                        Button("Older").enabled(hasOlder).onActivate { older() }
                    }
                }
                RepositoryOutput(output: output)
                    .id(revision)
                    .height(.fill())
            }
        }
    }
}

private struct RepositoryOutput: EquatableTerminalView, Equatable {
    let output: String

    var body: some TerminalView {
        EngineContent(.retainedSurface(RepositoryOutputSurface(output), id: "output", focusable: true, scrollable: true))
            .focusTarget(RepositoryPane.inspector)
            .shortcutHints("↑/↓ scroll · PgUp/PgDn page · Home/End jump")
    }
}
