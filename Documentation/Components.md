# Views, state and focus

Use `import TerminalUI` to build applications from reusable views. For arranging and sizing those views, see [layout and sizing](Layout.md).

## Applications

Declare an application with `@main` and `@TerminalApplication`. Its `root` is the screen to display; `theme` and `configuration` are optional.

```swift
import TerminalUI

@main
@TerminalApplication
struct NotesApp {
    var root: some TerminalView { Workspace() }
    var theme: Theme { .nord() }
    var configuration: TerminalConfiguration { .init(mouseEnabled: true) }
}
```

A plain application must be constructible without arguments. For command-line inputs, use the optional [argument integration](Arguments.md).

Mouse input defaults to disabled for plain applications, preserving normal terminal text selection. Enable it through `configuration` when the screen needs clicks and wheel scrolling.

With `TerminalConfiguration(mouseEnabled: true, copyOnSelect: true)`, apply `.textSelection()` to the `Text` and `Paragraph` views that should support dragging to copy. The modifier applies to each text view individually, including when it sits inside a panel or scroll view.

## State and bindings

A view describes its content with `body: some TerminalView`. Use `@TerminalComponent` on views that own `@State` or access `@ApplicationContext`.

```swift
@TerminalComponent
struct Workspace: TerminalView {
    @State private var draft = ""
    @ApplicationContext private var application

    var body: some TerminalView {
        Column(spacing: 1) {
            DraftEditor(text: $draft)
            Paragraph(draft.isEmpty ? "Start writing a note." : draft)
            Button("Quit").onActivate { application.stop() }
        }
    }
}

struct DraftEditor: TerminalView {
    @Binding var text: String

    var body: some TerminalView {
        Panel("Draft") {
            TextEditor(id: "draft", text: $text)
                .initialFocus()
        }
        .height(.fit(maximum: 8))
    }
}
```

`@State` keeps a value across view updates. Passing its projected value, such as `$draft`, creates a binding: edits in the child update the owner's state and any views displaying it.

Text fields, editors, lists, tables, tabs and menus accept bindings. Use `Binding(get:set:)` to transform or validate edits, `Binding.constant(...)` for a fixed value, and projections such as `$model.title` for a property of a stored value.

State assignments are synchronous; rendering updates are scheduled automatically. Mutate state in event callbacks, keeping view bodies free of side effects. Reference objects stored in state are not automatically observed: replace the stored value or call `invalidate()` on a `TerminalApp` when their contents change.

## Controls and callbacks

| Control | Common use |
| --- | --- |
| `Text`, `Paragraph` | Single-line labels and wrapped text. |
| `TextField`, `TextEditor` | Single-line and multiline input. |
| `List`, `Table` | Selectable rows, with optional submission actions. |
| `BarChart`, `LineChart`, `Chart`, `Sparkline` | Compare values, plot trends and show compact histories. |
| `MultiSelectList` | Checkable rows arranged vertically or horizontally. |
| `SegmentedPicker`, `MenuBar` | Persistent choices and pane navigation. |
| `Menu`, `Dialog` | Searchable commands and modal content. |
| `Button`, `Progress`, `StatusBar` | Actions, progress and status. |
| `Banner`, `choiceDialog` | In-layout notifications and compact modal choices. |

Attach `.onActivate { ... }` to buttons and `.onSubmit { ... }` to input or collection controls. An editor with a submit handler uses Enter to submit and Shift+Enter for a newline when the terminal distinguishes those keys. Multiline paste inserts text without submitting.

Use `SegmentedPicker` for standalone horizontal selection. To associate each tab with a page inside a panel, use [`PanelTab`](Layout.md#tabbed-panels).

Buttons need an explicit `id:` only when you need to look them up or address a named action.

Use `focusable: false` to skip a button during Tab and Shift-Tab navigation. The button also skips initial and programmatic focus. Clicking it preserves the current focus, and its keyboard shortcut works anywhere in the active screen or dialog, including when no control has focus.

```swift
Button("Refresh", focusable: false)
    .keyboardShortcut(.altCharacter("r"))
    .onActivate { refresh() }
```

`List` and `Table` manage selection locally when you omit `selection:`. Pass a binding when another view needs the selected value. `initialSelection:` seeds local selection when the control first appears.

### Charts

Use the `BarChart` builder to compare categories. Categories appear in the order they first occur across the series. Each named series gets a glyph and colour, and the legend repeats both. Use `.legend(.hidden)` to hide the legend.

```swift
BarChart(orientation: .horizontal, arrangement: .grouped) {
    BarSeries("Before", comparisons, category: \.platform, value: \.before)
    BarSeries("After", comparisons, category: \.platform, value: \.after)
}
.xAxis(label: "Build time (s)")
```

Grouped bars put the series side by side within each category. `.stacked` adds series values, with positive and negative stacks extending in opposite directions from zero. `.normalized` shows the share of the nonnegative total in each category on a 0–100% scale. Missing values leave gaps in grouped bars. If a series repeats a category, its last value supplies the bar. Use `.vertical` to display categories along the bottom.

Use `LineChart` for trends or `Chart` to draw several plots on shared axes. The example plots build times and their rolling average against the same build numbers. A reference rule is positioned against the same scale.

```swift
Chart {
    BarPlot {
        BarSeries("Build time", builds, x: \.number, y: \.seconds)
    }
    LinePlot {
        LineSeries("Rolling average", builds, x: \.number, y: \.average)
    }
    Rule(y: 30, label: "Target")
}
.xAxis(label: "Build number")
.yAxis(domain: 0 ... 40, ticks: .every(10), label: "Seconds")
.height(.fixed(12))
```

The horizontal axis accepts category strings, numbers or `Date` values. Plots in a chart share that coordinate type. Lines use Braille strokes to show slopes within terminal cells, with spaced sample markers matching the legend. Samples connect in input order, and a non-finite value breaks the stroke. Combine lines with vertical bars that use the same units. For dates, automatic tick labels use UTC and explicit intervals use seconds.

The chart infers its axis ranges, chooses labels that fit the available cells and clips marks at explicit domain bounds. Set a fixed domain to compare successive updates at the same scale. `.every(...)` requests a numeric tick interval, and `.hidden` hides the ticks on that axis. The draw area grows with its allocation. Give the chart a fixed height or use `.height(.fill())` to let it use the remaining rows in a column.

Use `Sparkline(builds.map(\.seconds))` to display a trend in a single row, without axes or a legend. It samples across the input when the series is wider than the available columns.

#### Single-series bar shorthand

Pass entries directly to `BarChart` for a compact view with the exact value beside each horizontal bar or beneath each vertical bar. The optional legend names the series or displays its units.

```swift
BarChart([
    .init("Linux", value: -4),
    .init("macOS", value: 2.5),
    .init("Windows", value: 8),
], axis: .vertical, legend: "Build time change (s)")
```

The default `.horizontal` orientation uses one row per entry. With `axis: .vertical`, each entry has a column with its label and value below the plot. Both orientations scale to the finite values and zero. Non-finite values appear as a dash. Apply `.role(...)` to style the bars and the legend swatch together.

The chart uses the width offered by its parent and truncates labels to fit. Use a `ScrollView` for long horizontal charts. A vertical chart uses an ellipsis at the right edge when some categories cannot fit. Use `.height(...)` to give a vertical chart more or fewer rows. With too few rows for the plot, it shows the labels and values as space permits.

### Mermaid diagrams

Add the `TerminalUIMermaid` library product alongside `TerminalUI`. Pass the contents of one Mermaid diagram to `MermaidDiagram`. Omit Markdown fences. The view draws Unicode text and lines in the terminal grid.

```swift
import TerminalUI
import TerminalUIMermaid

struct Workflow: TerminalView {
    var body: some TerminalView {
        ScrollView(id: "workflow", showsScrollbar: true) {
            MermaidDiagram("""
                flowchart LR
                    A(Edit) --> B{Valid?}
                    B -->|Yes| C[Save]
                    B -->|No| D[Error]
                """)
        }
    }
}
```

The view uses the width of its pane. It reduces spacing and wraps labels when needed. If the diagram still cannot fit or a link cannot be routed, the view displays the source as wrapped text. Give tall diagrams a `ScrollView` so readers can reach the last row.

For a document loaded from a file or edited interactively, use `try MermaidDocument(source)` to parse it once and pass the result to `MermaidDiagram(document)`. A `MermaidDocument.ParseError` reports the one-based source `line` and a `message`. The string initializer displays the source on a parse error. Run `swift run MermaidDemo` to try both diagram types in an editor that shows diagnostics.

| Diagram | Supported syntax |
| --- | --- |
| Flowchart | `flowchart` or `graph` with `TD`, `TB` or `LR`. Use a bare identifier, `A[Rectangle]`, `B(Rounded)` or `C{Decision}`. Reference an existing node by its identifier. Use `-->` for solid arrows and `-.->` for dotted arrows. The corresponding links without arrowheads are `---` and `-.-`. Chain links or add labels with `-->|Yes|`, `-.->|Yes|`, `-- Yes -->` or `-. Yes .->`. |
| Sequence | `sequenceDiagram` with implicit participants in order of appearance, or declare them with `participant C as Client`. An `actor` also uses a box. Use `C->>S: Request` and `S-->>C: Response` for solid and dashed arrows. Use `->` and `-->` for lines without arrowheads. Self-messages and `autonumber` are supported. |

Separate statements with newlines or semicolons. Use `%%` for comments and `<br/>` for line breaks in labels. Quote flowchart labels containing separators, as in `A["One; two"]`. The subset excludes flowchart self-links, subgraphs and sequence activations. Decisions use rounded borders and the theme’s accent role for their labels.

Flowcharts can override theme colours. Set `fill` for a node’s interior, `stroke` for its border or a link, and `color` for label text. Use `#RGB`, `#RRGGBB` or one of the 16 basic CSS colour names. Sequence diagrams use the active theme.

```mermaid
flowchart LR
    A(Edit) --> B{Valid?}
    B -->|Yes| C[Save]:::success
    B -->|No| D[Error]
    classDef success fill:#263c36,stroke:#a3be8c,color:white
    style D stroke:#bf616a,color:#ffabb2
    linkStyle 2 stroke:#bf616a,color:#ffabb2
```

Place `style` and `class` statements after the nodes they reference. Assign one class per node with `:::success` or group existing nodes with `class A,B success`. A `classDef default` applies to nodes without a named class. Explicit `style` properties take precedence over class colours. Use `linkStyle` after the links it affects, counting from zero in declaration order. For example, `linkStyle 1,2 stroke:#abc` colours both branches above.

In a sequence diagram, use `opt` for an optional path, `alt` with `else` for alternatives and `loop` for repetition. Close each block with `end`. Blocks can nest, and an `alt` can have multiple `else` branches. The diagram shows all branches with their conditions as labels.

```swift
MermaidDiagram("""
    sequenceDiagram
        Client->>Server: GET /items
        alt Authorized
            opt Cache miss
                Server->>Server: Load items
            end
            Server-->>Client: 200 OK
        else Access denied
            Server-->>Client: 403 Forbidden
        end
    """)
```

The parser accepts up to 64 KiB of source, 2 KiB per label, 128 nodes or participants and 256 links or messages.

### Image previews

Use `ImagePreview` to display a PNG. Pass the encoded PNG bytes and fallback text. The preview is flexible in both dimensions by default. Use the standard sizing modifiers on the preview or its enclosing pane to choose a size.

```swift
Panel("Screenshot") {
    ImagePreview(png: pngData, altText: "Screenshot of the release dashboard", aspectRatio: .fill)
}
```

Set `aspectRatio` to control how the image uses the allocated space.

- `.fit` is the default. It shows the whole image from the top leading corner and leaves any spare space blank.
- `.fill` covers the pane with a centre crop.

Both options use the terminal’s reported cell proportions when available and assume cells are twice as tall as they are wide otherwise. The displayed size is rounded to whole cells and the crop is rounded to whole source pixels.

When a layout asks for the preview’s content size, the PNG header supplies its pixel dimensions. The preview measures at one column per pixel and one row per two pixels, scaled down as space requires. If the header supplies no usable dimensions, the preview measures as one line of fallback text.

Set `mode` to choose how the PNG is rendered.

- `.auto` is the default. The live host uses Kitty graphics when the terminal confirms support and the preview is fully visible, unobscured, undimmed, and outside a scroll view. Otherwise it uses sampled cells.
- `.native` uses Kitty graphics under the same conditions and displays alt text otherwise.
- `.sampled` always uses sampled cells, including on terminals that support Kitty graphics.

Sampled rendering displays alt text when PNG decoding fails or terminal color output is disabled. Text-only host previews also display alt text.

### Multi-select lists

`MultiSelectList` stores checked row IDs in a `Set<String>`. Give each row a unique ID. Use a binding to share the set with other views, or use `initialSelection:` to seed local state.

```swift
@TerminalComponent
struct ExportFormats: TerminalView {
    @State private var formats: Set<String> = ["json"]

    var body: some TerminalView {
        MultiSelectList(id: "formats", rows: [
            ListRow(id: "json", title: "JSON"),
            ListRow(id: "csv", title: "CSV"),
            ListRow(id: "html", title: "HTML"),
        ], selection: $formats, axis: .horizontal, spacing: 1)
    }
}
```

Use Up and Down in the default vertical layout, or Left and Right in the horizontal layout. Space or a primary click toggles an enabled row. Home, End, and Page Up/Down move the highlight, and the list scrolls along its axis as needed. Enter runs a row's `activationID` or the list's submit action when supplied.

### Notifications

Place a `Banner` in the layout where the message belongs. The `.info`, `.success`, `.warning`, and `.error` styles use the active theme and include a visible label. An optional timeout starts when the banner mounts. Give a repeated message a new `id` to restart its timer. Omit `timeout` to keep it visible until the app removes it. Add `action: .init("Retry") { retry() }` when the user can act on the message.

```swift
Banner("Repository refreshed", style: .success, timeout: .seconds(3))
```

Use `.choiceDialog` on a workspace view when the user must make a choice. Tab moves between controls, Enter confirms the focused option, and the app receives the chosen `DialogOption` after the presentation binding clears. With no options supplied, **OK** is focused and closes the dialog. For multiple options, `initialOption` selects the button that receives focus first. Escape leaves the choice dialog open.

```swift
workspace.choiceDialog(
    id: "disk-change", title: "File changed on disk",
    message: "Choose which version to keep.", isPresented: $showFileConflict,
    options: [.init(id: "reload", title: "Reload from disk"), .init(id: "keep", title: "Keep editing")],
    initialOption: "keep"
) { option in
    if option.id == "reload" { reloadFile() }
}
```

For custom modal contents, place `Dialog(id:title:compact:content:)` with `compact: true` in an overlay. Compact dialogs leave the workspace visible and lower the contrast of cells with explicit RGB colors. To also dim text with terminal-default colors, set `TerminalConfiguration(extendedAttributes: true)` on terminals that support faint text.

### Periodic content

Use `ActivityIndicator(label: "Loading results…")` to show indeterminate work in a view. Give its enclosing layout the space you want it to occupy, and include the indicator only while the work is pending. The indicator stops animating when removed.

Use `TimelineView(every:)` for spinners and elapsed-time displays. Choose a positive interval and place one timeline around the views that share it.

```swift
TimelineView(every: .milliseconds(125)) { sample in
    Text(["|", "/", "−", "\\"][sample.step % 4])
}
```

`sample.elapsed` measures time since mount. `sample.step` counts complete intervals, starting at zero. A slow frame skips directly to the current step. Remove the timeline to stop updates. Changing the interval starts a new schedule and resets state inside the timeline.

### Keyboard shortcuts and overlays

Use `.keyboardShortcut(.controlP)` to activate a button anywhere on the active screen or dialog. An overlay suspends shortcuts on the content it covers, and an active dialog restricts shortcuts to its own contents.

Button shortcuts accept `.altCharacter(...)` and `.controlCharacter(...)` with printable ASCII (space through `~`), plus `.controlC`, `.controlD` and `.controlP`. The character forms for Control-c/d/p are aliases for those dedicated events. Unsupported declarations, including plain characters, Enter, Tab, Escape, paste and modified Unicode characters, fail a precondition with an explanatory message. Modified character shortcuts require distinct reporting from the terminal.

Use `.focusedShortcut` on a control to bind a key while that control has focus. Place a `ShortcutBar` in the view to show the focused control's hints. The bar adds key names to action descriptions and follows keyboard, mouse and programmatic focus.

```swift
Column {
    List(id: "files", rows: files, selection: $selectedFile)
        .shortcutHints("↑/↓ select a file")
        .focusedShortcut(.character("e"), "open in editor", enabled: selectedFile != nil) {
            if let selectedFile { openEditor(selectedFile) }
        }
    TextField(id: "filter", text: $filter, placeholder: "Filter files")
        .shortcutHints("Type to filter · Tab file list")
    ShortcutBar(fallback: "Tab next control")
}
```

`.shortcutHints` describes existing controls. When `enabled` is false on a focused shortcut, the key keeps its usual behavior and its hint is hidden. Global shortcuts are checked first, then the first matching binding on the focused control, then the control's ordinary input handling. Tab, Shift-Tab, Escape and paste are reserved.

To handle a key across overlays, use `.onAction` on the root view that contains them. The handler can match `.unhandledKey(...)` after shortcut and control routing, provided a nearer `.onAction` handler has left the action unclaimed. Return `true` to consume the action or `false` to let it continue bubbling. In the example below, Alt+M toggles the menu whether it is open or closed.

## Menus and pane navigation

Give each destination a typed value and register it on its control with `.focusTarget(...)`. A `MenuBar` or `Menu` can then navigate to those destinations automatically.

```swift
enum Pane: String, CaseIterable, MenuItemDefinition {
    case notes, editor
    var id: Self { self }
    var title: String { self == .notes ? "Notes" : "Editor" }
}

@TerminalComponent
struct NavigationWorkspace: TerminalView {
    @State private var draft = ""
    @State private var commandsOpen = false
    @ApplicationContext private var application

    var body: some TerminalView {
        Column(spacing: 1) {
            MenuBar(
                id: "navigation", items: Pane.allCases,
                activeItem: application.focusedValue(of: Pane.self)
            )
            Button("Commands")
                .onActivate { commandsOpen = true }
                .keyboardShortcut(.controlP)
            List(id: "notes", rows: [
                ListRow(id: "welcome", title: "Welcome")
            ])
            .focusTarget(Pane.notes)
            .initialFocus()
            TextEditor(id: "draft", text: $draft)
                .focusTarget(Pane.editor)
        }
        .overlay {
            if commandsOpen {
                Menu(id: "commands", title: "Go to", items: Pane.allCases)
                    .onActivate { commandsOpen = false }
                    .onDismiss { commandsOpen = false }
            }
        }
        .onAction { action in
            guard case .unhandledKey(.altCharacter("m")) = action else { return false }
            commandsOpen.toggle()
            return true
        }
    }
}
```

`activeItem` marks the actual destination independently of the menu bar's keyboard highlight. Read it from `application.focusedValue(of:)`, which updates when focus changes through the keyboard, mouse or application code.

Menu entries receive numbered access keys for positions 1–9. Menu bars also accept Alt/Control variants of printable ASCII access keys when the terminal reports them distinctly. Override an item's `menuShortcut` with `.key(...)` or `.none` where needed. Both menu bars and searchable menus accept Unicode local access keys; menu bars activate them while focused, and searchable menus use them only while the query is empty. Unicode access keys do not generate global variants.

A `Menu` keeps its search and highlighted result locally. Removing the conditional menu resets them; reopening starts a new search. `.onDismiss` handles both Escape and the built-in Return button.

The menu's `.onActivate` observer runs before its navigation action. Dismiss the modal there so focus can move to a background pane. Supply an `onActivate:` initializer closure for an item action that replaces default navigation, such as saving or refreshing.

For existing identifiable models, supply `itemTitle:` instead of conforming to `MenuItemDefinition`. Use `unavailableReason:` to show an entry that can be inspected but cannot be activated.

## Focus and reveal

Apply `.initialFocus()` to the control that should receive focus when a screen or dialog opens. Later updates preserve the user's focus. Dialogs restrict focus to their contents and restore the previous control when dismissed.

Call `application.focus(Pane.editor)` to move to a registered destination. Hidden and disabled controls cannot receive focus, and an open dialog blocks requests to background controls. Use `.onFocusChange(of: Pane.self) { ... }` for effects such as changing a status message.

For repeated workspaces, apply `.scope("left")` and resolve it with `application.scope("left")`. Pass the resulting scope to `focus(_:in:)` to distinguish otherwise identical destinations. Ambiguous lookups fail.

Use `.id(value)` on a view, then `application.reveal(value)`, to bring content into view through its enclosing scroll containers. Reveal preserves state. For direct control lookup, `focusTarget(path:id:)` follows view IDs and `ForEach` item IDs; `id:` is the final control's local ID. Focus handles and scopes belong to the current view lifetime.

## Foreground commands

Use `application.runInTerminal(_:arguments:)` from an asynchronous action to open a file in a terminal editor or launch another interactive program. The command takes over the controlling terminal until it exits. The host then restores terminal modes and redraws the mounted screen with its current state and focus.

```swift
Button("Open in editor")
    .onActivate {
        Task { @MainActor in
            do {
                try await application.runInTerminal("vi", arguments: [absoluteFilePath])
                reloadFile()
            } catch {
                status = String(describing: error)
            }
        }
    }
```

Pass each argument as a separate array entry. The host searches `PATH` for executable names and accepts absolute paths. A running host supports one foreground command at a time. Launch failures and nonzero exits throw `TerminalCommandError`. Cancelling the task terminates the command before returning control to the application. Foreground commands are supported on macOS and Linux.

## Collections and view lifetime

Use `ForEach(items, id: \.id)` when insertions and reordering should preserve each item's local state. IDs must be unique within that collection. Ordinary `for` loops use position instead.

Changing a view's `.id(value)` resets the state of that view and its descendants. View IDs also support reveal and focus paths; they are separate from a control's `id:` argument.

Removing a conditional view discards its local state; showing it again starts fresh. Separate conditional branches have separate lifetimes, even when they contain the same view type. Use `.visible(false)` when you want to hide content while retaining its state.

For layouts that change direction, use `Stack(axis:)` to preserve child state and focus across the change. See [responsive layouts](Layout.md#responsive-layouts).

## Styling

Select a `Theme` at the application level and use roles such as `.heading`, `.secondary`, `.success` and `.error` on content. The built-in themes include terminal-native, dark and light defaults, plus named presets such as Nord and Dracula.

The application definition's `theme` sets the initial palette. In a mounted component, use `@ApplicationContext` to read and change the active theme.

```swift
Button("Light theme").onActivate { application.theme = .light }
```

Code that owns a `TerminalApp` can also assign `app.theme`. The next frame uses the new palette and preserves mounted state and focus.

Apply `.foreground(...)`, `.background(...)`, `.bold()`, `.underline()` or `.style(...)` for local overrides. Container styles pass to descendants, and an explicit background also fills empty cells.

`Paragraph` accepts `[TextSpan]` for styled runs. The optional `TerminalUIChroma` product produces these spans from source code:

```swift
import TerminalUI
import TerminalUIChroma

@MainActor
func highlightedSource(_ source: String) throws -> some TerminalView {
    let spans = try SyntaxHighlighter().spans(source, language: "swift")
    return Paragraph(spans)
}
```

Highlighting supplies token colours, including for Markdown source; it does not render formatted Markdown.

See the [layout demo](../Examples/LayoutDemo/README.md) for shared bindings and navigation.

## Application testing

Use `ApplicationHarness(root:)` to drive the mounted application without opening a terminal. Call `preview(width:height:)` for a frame, send a `KeyEvent` or `TerminalEvent` with `send(_:)`, and inspect the next frame or `focusedTarget`. The harness also exposes the application context for focus and reveal requests. [ApplicationHarness source](../Sources/TerminalUI/ApplicationHarness.swift)
