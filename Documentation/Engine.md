# Engine and custom controls

Use `TerminalUIEngine` when you need raw elements, an explicit terminal host or custom controls. For declarative applications, start with [views and state](Components.md).

Call `try await host.runInTerminal("vi", arguments: [absoluteFilePath])` from an asynchronous action while `host.run` is active. The host releases the controlling terminal for the command and redraws the current screen on return. See [foreground commands](Components.md#foreground-commands) for argument and error handling.

## A raw-element application

An engine application returns an `Element` tree and applies actions to its own values. The host manages terminal input, rendering, focus, caret position and scrolling.

```swift
import TerminalUIEngine

@MainActor
final class NotesApplication: TerminalApplication {
    let host = TerminalHost()
    var draft = ""

    func view() -> Element {
        .column(spacing: 1, [
            .panel(title: "Note", content: .textEditor(id: "draft", value: draft))
                .height(.fill()),
            .button("Quit", id: "quit")
        ])
    }

    func handle(_ action: UIAction) {
        switch action {
        case .textChanged("draft", let value):
            draft = value
        case .activated("quit"), .unhandledKey(.controlC):
            host.stop()
        default:
            break
        }
    }
}

@main
struct NotesMain {
    @MainActor
    static func main() async throws {
        let application = NotesApplication()
        try await application.host.run(application)
    }
}
```

Apply text and selection actions synchronously in `handle(_:)`. Call `host.invalidate()` when data changes outside an action. Keep `view()` free of side effects and inexpensive to rebuild.

### Focus-dependent content

The host redraws built-in focus indicators and reveals the focused control automatically. If `view()` builds content from focus, implement `focusDidChange(_:)` and call `host.invalidate()` when that content changes. The callback receives the focused control ID, or `nil` when focus leaves all controls.

```swift
func focusDidChange(_: String?) {
    host.invalidate()
}
```

Run `swift run EngineDemo` for a complete example; its [README](../Examples/EngineDemo/README.md) describes the controls.

## IDs, input and scrolling

Keep control IDs stable while they refer to the same content. The host retains focus, caret and viewport state by ID. Call `host.resetState(for:)` before reusing an ID for a different document.

- `host.focus(id, in: tree)` focuses an eligible control in the active scope. A control outside its scroll viewport can receive focus and be scrolled into view.
- `.id("target")` identifies content for `host.keepVisible("target")`, which reveals it through enclosing scroll views.
- Tab and back-tab traverse controls. Dialogs trap focus; Escape emits a dismissal request.
- Editors insert newlines on Enter by default. With `.onSubmit("action")`, Enter emits that action and Shift+Enter inserts a newline when reported distinctly.
- Lists and tables emit selection changes as navigation moves. `.onSubmit("action")` adds Enter activation; `ListRow(activationID:)` supplies a row-specific action.
- `.multiSelectList(id:rows:selection:axis:)` takes a set of checked row IDs. Space and primary clicks emit `.selectionChanged(listID, rowID)`. Toggle the given ID in your set. Arrow keys move the highlight within the list and scroll along its axis.
- A segmented picker selects a tab on pointer press.
- Paste inserts text without activating controls. `.pasteTruncated` reports input exceeding the configured byte limit.

Scroll views support arrows, Page Up/Down, Home and End. They reveal focused children, clamp after resizing and optionally follow the end of content with `followsEnd: true`.
Pass `showsScrollbar: true` to `.scrollView` or `ScrollView` to reserve a trailing column for the vertical scroll indicator when at least two columns are available. The indicator appears when the content overflows.

Tables use `TableColumn` and `TableRow`. Columns accept fixed widths, weighted fill or content width based on the header. Pass `bordered: true` for an outline and separators. Row IDs must be unique.

Use `Chart`, the `BarChart` and `LineChart` builder factories, or `Sparkline` to add passive [charts](Components.md#charts) to a raw tree. The chart factories accept `xAxis:`, `yAxis:` and `legend:` options. Use `Element.barChart(entries, axis: .vertical, legend: "Build time change (s)")` for the single-series shorthand.

With the optional `TerminalUIMermaid` product, import `TerminalUIMermaid` and use `Element.mermaidDiagram(source)` or `Element.mermaidDiagram(document)` for a parsed `MermaidDocument`. Both APIs share the [supported Mermaid syntax and sizing behaviour](Components.md#mermaid-diagrams).

## Menus and shortcuts

Raw menus use `MenuItem` values and application-owned search and selection.

| Control | State to apply | Activation |
| --- | --- | --- |
| `.menuBar(id:items:selection:focusedItem:compact:)` | `.selectionChanged(barID, itemID)` updates the keyboard highlight. | `.activated(itemID)` |
| `.menu(id:title:items:query:selection:notice:)` | `.textChanged(id + ".search", value)` and `.selectionChanged(id + ".items", itemID)` | `.activated(itemID)` |

A menu bar's `selection` marks the current destination separately from `focusedItem`. A pointer press updates the highlight. Release over the same available item to activate it.

Searchable menus filter titles; Escape emits `.dismissRequested(id)`, while their Return button emits `.activated(id + ".back")`. Close the overlay in response to either dismissal action.

Set `MenuItem.shortcut` for a local character shortcut and `globalShortcuts` for modified keys that work elsewhere in the active screen. A global shortcut emits an action; the application chooses whether to move focus. An overlay suspends shortcuts on the content it covers, and an active dialog restricts shortcuts to its own contents. Duplicate shortcuts take the first matching item; an unavailable match does not fall through.

`globalShortcuts` accepts Alt/Control printable ASCII characters (space through `~`) and `.controlC`, `.controlD`, `.controlP`. `.controlCharacter("c")`, `"d"` and `"p"` normalize to those dedicated events. Unsupported events fail a precondition when the `MenuItem` is initialized, with a message describing supported keys. Modified characters require distinct terminal reporting.

`.onKey(key, activate: id)` binds a key on the focused control. Paste, Tab traversal and dialog Escape retain their built-in meanings.

To handle a key across overlays, match `.unhandledKey(key)` in `TerminalApplication.handle(_:)`. This action is emitted when shortcut and control routing leave the key unhandled. TerminalUI receives keys through the controlling terminal, so shortcuts depend on the terminal forwarding the key.

## Custom controls and layouts

Implement [`RetainedSurface`](../Sources/TerminalUICore/RetainedSurface.swift) to define a leaf control. The protocol is provisional. A surface measures itself and returns a placement that draws into content-local cells. Use `Void` state for a passive leaf, or supply typed state for interaction such as a caret or a scroll offset.

```swift
import TerminalUIEngine

struct Badge: RetainedSurface, RetainedSurfacePlacement {
    let label: String

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        .init(width: context.width, height: 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {
        drawing.write(label, row: 0)
    }
}

let status = Element.retainedSurface(Badge(label: "Ready"))
```

For an interactive control, supply an `id:` and pass `focusable: true` for keyboard focus. For pointer input, expose hit-test data from the placement and return stable item IDs when matching a press to its release. In `respond`, return `nil` to leave the event unhandled, `.repaint` for a local update, or `.rebuild(action:)` when the application needs to supply a fresh declaration.

For a custom layout, implement [`ElementLayout`](../Sources/TerminalUICore/ElementLayout.swift) and use `Element.layout(_:children:)`. It measures and places ordinary child elements, preserving their controls and interaction. Layout methods must be pure and must not retain the supplied subviews outside a call.

## Integrating with declarative views

Add the `TerminalUIBridge` product and import both APIs explicitly. Qualify overlapping names such as `Text` when needed.

```swift
import TerminalUI
import TerminalUIEngine
import TerminalUIBridge

@MainActor
func mixedContent() -> some TerminalView {
    TerminalUI.Column {
        EngineContent(Element.text("Custom engine content"))
        TerminalUI.Text("Declarative content")
    }
}
```

`ViewPresentation(root:)` adapts a declarative view to an engine-owned host. `engineElement(view)` embeds a declarative view in a raw tree. Resolve a presentation before passing its elements directly to a renderer.

## Styling and terminal capabilities

Pass a `Theme` to `TerminalHost`, or assign `host.theme` to change it while running. Raw elements support the same semantic roles, text spans and style modifiers described in [styling](Components.md#styling).

Colour detection uses `TERM`, `COLORTERM` and `NO_COLOR`. A nonempty `NO_COLOR` disables colour; `COLORTERM=truecolor` or `24bit` enables RGB, and `TERM` containing `256color` selects indexed colour. Override detection with `TerminalConfiguration(colorCapability:)`. An explicit override takes precedence over `NO_COLOR`. Enable `extendedAttributes` to emit dim and italic styles.

Mouse input is opt-in through `TerminalConfiguration(mouseEnabled: true)`. Primary clicks focus controls and buttons activate on a matching release. List and table clicks select rows, while wheel input scrolls the viewport under the pointer. Dialogs block background pointer input. Double clicks, horizontal wheel and hover are not implemented.

For [panel resizing](Layout.md#resizing-panels-with-the-mouse), enable `mouseDragEnabled` and apply `.resizable(id:edge:minimum:maximum:preferredSize:showsHandle:onResize:)` to an `Element.panel` in a built-in row or column. Pass `showsHandle: false` to hide the marker and drag the standard border. With `TerminalHost`, the optional callback receives the committed size on release.

To copy on mouse release, set `TerminalConfiguration(mouseEnabled: true, copyOnSelect: true)` and opt individual text elements in with `Element.text(value).textSelection()` or `Element.paragraph(spans).textSelection()`. Start the drag on visible text within an opted-in element. To select beyond the viewport, hold the pointer at its top or bottom edge or use the mouse wheel during the drag. The selection stays within the starting element and clears on resize. The copy preserves source whitespace and line breaks across visual wraps. Clipboard delivery uses OSC 52 and depends on the attached terminal and any multiplexer allowing clipboard writes.

Use `.wrapping(false)` on a plain or styled paragraph to keep one row per source line and clip at the right edge. A selection that reaches the right edge of a clipped row includes its hidden tail. Rebuilds preserve the selection while the same selectable element has the same source text.

Use `Element.imagePreview(png:altText:mode:aspectRatio:)` for a PNG preview with flexible width and height. Use `.width(...)` and `.height(...)` to set its sizing rules in a row or column. Set `aspectRatio` to `.fit` to show the entire image or `.fill` to crop it to the allocation. The default `.auto` mode uses Kitty graphics when eligible and falls back to sampled cells. Use `.native` for Kitty graphics with an alt-text fallback or `.sampled` to render through the grid. See [image previews](Components.md#image-previews) for mode eligibility and sizing.

The host requires a controlling TTY and rejects `TERM=dumb`. It restores terminal settings on normal exit, cancellation and handled termination signals. Unicode widths and modified key reporting depend on the emulator; Shift+Enter requires distinct terminal reporting. Job-control suspension and full bidirectional text layout are not implemented. Built-in text layout processes up to 100,000 graphemes per element. `ScrollView` content is limited to 4,096 layout rows.

## Rendering without a terminal

Use `UIEngine.render(_:width:height:)` for cell output and `InputDecoder.feedEvents` for ordered keyboard and mouse events. Render before dispatching mouse input so hit testing has current geometry, and render again after geometry changes. `TerminalHost` handles that ordering during interactive execution.

Built-in scrolling can repaint a viewport without rebuilding the application view. `UIEngine.handleEvent(_:in:)` distinguishes `.repaint` from `.rebuild(action:)` for callers managing rendering themselves.

See the [architecture guide](Architecture.md) for the shared engine and terminal host.
