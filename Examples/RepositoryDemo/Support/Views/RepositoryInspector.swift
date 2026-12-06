import TerminalUI
import TerminalUIBridge

struct RepositoryInspector: TerminalView {
    let title: String
    let output: String
    let revision: Int
    let showsCommit: Bool
    let commitLoad: RepositoryViewModel.CommitLoad?
    let hasNewer: Bool
    let hasOlder: Bool
    let newer: () -> Void
    let older: () -> Void
    let finishCommit: (RepositoryViewModel.CommitRequest, Result<String, Error>) -> Void

    var body: some TerminalView {
        Panel("Inspect · \(title)") {
            Column {
                if showsCommit {
                    Row(spacing: 1) {
                        Button("Newer").enabled(hasNewer).onActivate { newer() }
                        Button("Older").enabled(hasOlder).onActivate { older() }
                    }
                }
                switch commitLoad {
                case .pending(let request):
                    Column(alignment: .center) {
                        Spacer()
                        PendingCommit(request: request, finish: finishCommit).id(request.id)
                        Spacer()
                    }
                    .height(.fill())
                case .failed(let message):
                    Paragraph(message).role(.error).height(.fill())
                case nil:
                    RepositoryOutput(output: output)
                        .id(revision)
                        .height(.fill())
                }
            }
        }
    }
}

private struct PendingCommit: TerminalView {
    let request: RepositoryViewModel.CommitRequest
    let finish: (RepositoryViewModel.CommitRequest, Result<String, Error>) -> Void

    mutating func _installState(_ installation: StateInstallation) {
        let request = request
        let finish = finish
        installation.context.startTask(key: "git show") {
            let result: Result<String, Error>
            do {
                result = .success(try await request.repository.loadCommit(request.hash))
            } catch {
                result = .failure(error)
            }
            if !Task.isCancelled { finish(request, result) }
        }
    }

    var body: some TerminalView {
        ActivityIndicator(label: "Loading commit \(request.hash.prefix(7))…")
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
