import TerminalUI

@TerminalComponent
struct RepositoryFiles: TerminalView {
    let files: [GitRepository.File]
    @Binding var selection: String?
    let inspect: () -> Void
    let inspectStaged: @MainActor () -> Void
    let openEditor: @MainActor () -> Void
    @State private var filter = ""

    private var filteredFiles: [GitRepository.File] {
        files.filter { filter.isEmpty || $0.path.localizedCaseInsensitiveContains(filter) }
    }

    var body: some TerminalView {
        Panel("Files · \(files.count) changed") {
            Column {
                TextField(id: "filter", text: $filter, placeholder: "Filter files")
                    .shortcutHints("Type to filter files · Tab file list")
                List(
                    id: "files", rows: filteredFiles.map { ListRow(id: $0.path, title: "\($0.status) \($0.path)") },
                    selection: $selection
                )
                .focusTarget(RepositoryPane.files)
                .initialFocus()
                .shortcutHints("↑/↓ select a file")
                .focusedShortcut(.character("e"), "open in editor", enabled: selection != nil, perform: openEditor)
                .focusedShortcut(.character("s"), "staged diff", enabled: selection != nil, perform: inspectStaged)
                .onSubmit { inspect() }
                .height(.fill())
            }
        }
    }
}
