# TerminalUI

TerminalUI is a Swift framework for building interactive terminal applications such as repository browsers, text editors and multi-pane workspaces. Compose screens from rows, columns, panels and controls that adapt as the terminal resizes.

![The layout demo with a topic list, an inspector and a multiline command editor](Documentation/Images/layout-workspace.png)

- Build resizable sidebars, tabbed panels and scrolling detail panes.
- Edit text and browse lists and tables with the keyboard or optional mouse input.
- Compare categories and track trends with [bar charts, line charts and sparklines](Documentation/Components.md#charts).
- Display [Mermaid flowcharts and sequence diagrams](Documentation/Components.md#mermaid-diagrams) with the optional `TerminalUIMermaid` library.
- Add searchable command menus, dialogs and notification banners. Style the screen with built-in themes.

## Getting started

Use Swift 6.3 and run the app in an interactive terminal. Terminal interaction is tested on Linux, and macOS CI checks foreground terminal input. The package declares macOS 14 as its minimum macOS version. Linux builds require the libpng development package.

Add the package dependency and link the `TerminalUI` library product to your SwiftPM executable target. To try the notes app in a new package, create this `Package.swift` in an empty directory.

```swift
// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "Notes",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/nicholascross/TerminalUI.git", exact: "0.7.0")
    ],
    targets: [
        .executableTarget(
            name: "Notes",
            dependencies: [.product(name: "TerminalUI", package: "TerminalUI")]
        )
    ]
)
```

### A notes app with a live preview

Save this as `Sources/Notes/NotesApp.swift`. The editor and preview share the draft through `$draft`, so the preview updates as you type.

```swift
import TerminalUI

@main
@TerminalApplication
struct NotesApp {
    var root: some TerminalView { NotesView() }
    var theme: Theme { .nord() }
    var configuration: TerminalConfiguration { .init(mouseEnabled: true) }
}

@TerminalComponent
struct NotesView: TerminalView {
    @State private var draft = ""
    @State private var submittedNote: String?
    @ApplicationContext private var application

    var body: some TerminalView {
        Column(spacing: 1) {
            Row {
                Text("Notes").role(.heading)
                Spacer()
                Button("Quit").onActivate { application.stop() }
            }

            Panel("Draft") {
                TextEditor(id: "draft", text: $draft)
                    .initialFocus()
                    .onSubmit {
                        guard !draft.isEmpty else { return }
                        submittedNote = draft
                        draft = ""
                    }
            }
            .height(.fit(maximum: 8))

            Panel("Preview") {
                ScrollView(id: "preview") {
                    Paragraph(draft.isEmpty ? (submittedNote ?? "Your notes appear here.") : draft)
                }
            }

            StatusBar("Tab: move focus · Enter: submit · Shift+Enter: new line")
        }
    }
}
```

Run `swift run Notes` from the package directory. Press Enter to submit and clear the draft. The preview shows the last submitted note until you start typing again. Use Shift+Enter to insert a newline when your terminal reports it as a distinct key. To exit, press Ctrl-C or activate **Quit**.

## Included demos

Run these commands from a checkout of TerminalUI.

| Demo | What to try | Command |
| --- | --- | --- |
| [Layout](Examples/LayoutDemo/README.md) | Resize the sidebar, switch inspector tabs or press Ctrl-P to search for a command. | `swift run LayoutDemo` |
| [Mermaid](Examples/MermaidDemo/MermaidDemo.swift) | Edit a flowchart or sequence diagram and watch the preview update. | `swift run MermaidDemo` |
| [Animation](Examples/AnimationDemo/README.md) | Compare a shared timeline with up to 480 independently scheduled tiles while testing keyboard input. | `swift run AnimationDemo` |
| [Repository browser](Examples/RepositoryDemo/README.md) | Browse branches and commits or inspect file diffs. Requires Git on your `PATH`. | `swift run RepositoryDemo --repo .` |
| [Highlighted scroll](Examples/HighlightedScrollDemo/README.md) | Scroll through and select text in a long, syntax-highlighted Swift document. | `swift run HighlightedScrollDemo` |
| [Engine](Examples/EngineDemo/README.md) | Browse topics, toggle formats in linked lists, or select Images to see a PNG preview. | `swift run EngineDemo` |

![The layout demo's searchable command menu for switching panes](Documentation/Images/layout-commands.png)

![The repository browser showing files, branches and commits alongside a working tree diff](Documentation/Images/repository-browser.png)

## Learn more

- [Layout and sizing](Documentation/Layout.md)
- [Views, state, bindings and focus](Documentation/Components.md)
- [All guides](Documentation/README.md)

## Licence

TerminalUI is available under the [MIT licence](LICENSE).
