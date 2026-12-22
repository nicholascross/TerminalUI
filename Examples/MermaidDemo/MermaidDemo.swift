import TerminalUI
import TerminalUIMermaid

@main
@TerminalApplication
struct MermaidDemo {
    var root: some TerminalView {
        DiagramEditor()
    }

    var theme: Theme {
        .nord()
    }

    var configuration: TerminalConfiguration {
        .init(mouseEnabled: true)
    }
}

private let workflow = """
flowchart LR
    A(Edit) --> B{Valid?}
    B -->|Yes| C[Save]
    B -->|No| D[Error]
    style C fill:#263c36,stroke:#a3be8c,color:#a3be8c
    style D fill:#432f39,stroke:#bf616a,color:#ffabb2
"""

private let request = """
sequenceDiagram
    autonumber
    Client->>Server: GET /items
    alt Authorized
        opt Cache miss
            Server->>Server: Load items
        end
        Server-->>Client: 200 OK
    else Access denied
        Server-->>Client: 403 Forbidden
    end
"""

@TerminalComponent
private struct DiagramEditor: TerminalView {
    @State private var source = workflow
    @ApplicationContext private var application

    var body: some TerminalView {
        Column {
            Row(spacing: 1) {
                Button("Flowchart").onActivate { source = workflow }
                Button("Sequence").onActivate { source = request }
                Spacer()
                Button("Quit").onActivate { application.stop() }.keyboardShortcut(.controlC)
            }
            Panel("Mermaid source") {
                TextEditor(id: "source", text: $source).initialFocus()
            }
            .height(.fixed(8))
            Panel("Preview") {
                ScrollView(id: "diagram", showsScrollbar: true) {
                    switch parsed {
                    case let .success(document): MermaidDiagram(document).alignment(.center)
                    case let .failure(error): Paragraph(error.description).role(.warning)
                    }
                }
            }
            .height(.fill())
            StatusBar("Tab to move · Enter on a button to activate · Ctrl-C to quit")
        }
    }

    private var parsed: Result<MermaidDocument, MermaidDocument.ParseError> {
        do {
            return try .success(MermaidDocument(source))
        } catch {
            return .failure(error)
        }
    }
}
