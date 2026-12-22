# Architecture

TerminalUI offers two ways to describe a terminal interface. With the declarative API, you compose `TerminalView` values and the component runtime manages their local state and lifetimes. With the raw engine API, you build elements directly and decide how application actions change your model. Both paths use the same layout, drawing, and interaction rules.

## Two APIs, one engine

A resolved `Element` tree is the boundary between application code and the engine. It describes containers, controls, styles, and the information needed to lay them out and interact with them. The component runtime evaluates typed view bodies to produce that tree. A raw application supplies the tree itself through `view()`.

`UIEngine` combines the tree with the available size, theme, and its own interaction state. It measures and places elements, composes a grid of styled cells, and interprets keyboard and pointer events. `TerminalHost` runs this engine against a controlling terminal. It gets resolved elements from a presentation source, delivers application actions back to that source, and manages terminal input and output.

Arrows show how declarations become terminal output. The bridge connects the two APIs where an application uses both. Input travels back from the terminal through the host and engine, and application actions return to the presentation source.

```mermaid
flowchart TD
    Typed["Declarative API<br/>TerminalUI"] --> Components["Component runtime"]
    Raw["Raw API<br/>TerminalUIEngine"] --> Elements["Resolved Element tree"]
    Components --> Elements
    Elements --> Engine["Shared layout, rendering, and interaction"]
    Engine -->|Cell grid| Host["Terminal host"]
    Host -->|Terminal output| TTY["Controlling terminal"]
    Bridge["TerminalUIBridge"] --- Typed
    Bridge --- Raw
```

The diagram describes runtime relationships. In the package graph, `TerminalUI` and `TerminalUIEngine` share implementation targets and neither product depends on the other. The raw product's target dependencies exclude the component runtime and macros. `TerminalUIBridge` depends on both APIs and provides explicit adapters. For example, `EngineContent` embeds a raw element in a typed view, and `ViewPresentation` lets a raw host run a typed root. Typed content embedded in a raw tree still needs component resolution before rendering.

[Package graph](../Package.swift) · [Presentation contract](../Sources/TerminalUICore/PresentationSource.swift) · [Bridge adapters](../Sources/TerminalUIBridge/Bridge.swift) · [Declarative API](Components.md) · [Raw engine and bridge](Engine.md)

## State and identity

Application code owns values such as document text and the selected record. In typed views, those values can live in `@State` or come from elsewhere through a `Binding`. A raw application reads its model in `view()` and handles actions in `handle(_:)`. The engine separately owns transient interaction state such as the focused control, caret position, and scroll offsets. An editor can move the caret locally and send a proposed text change back to application code. A binding setter can accept, normalize, or reject the proposal.

### What survives an update

| Identity | What it determines |
| --- | --- |
| **Component identity** | Which instance the component runtime keeps alive. It combines the concrete view type with the view's position or explicit key within its owning component. |
| **Control identity** | How a control is addressed for interaction, including focus and action dispatch. Typed components can scope these addresses to a mounted instance. The engine's widget state key combines the control address with the surface type and optional variant, or with an operation such as scrolling or resizing. |
| **Layout node identity** | Which retained layout record can be reused when the element tree changes. Within the same parent, the engine matches component boundaries by their mounted identity and raw children by their slots. |

A **mount** is the runtime record for one live component instance. It supplies persistent storage for that instance's `@State` and keeps track of its dependencies and event handlers. Structural positions and conditional branches give components different identities. `ForEach` uses item keys, so reordering can preserve each item's mount, while an ordinary builder loop uses positions. Changing a typed view's `.id` starts a new lifetime for that subtree. A named `.scope` gives code a way to look up a subtree and can be renamed while retaining the mount.

A view can stay mounted while hidden. Removing it from the tree ends its lifetime. Its tasks receive cancellation, and an old binding to its state cannot write into a replacement instance. Widget state has a separate lifetime. When its key leaves the tree, the engine can keep the state for reuse and evict it as inactive entries accumulate. A raw control that reuses the same state key can inherit transient state even when its meaning changes. The raw API provides `resetState(for:)` for that case.

### What makes a body run again

The component runtime tracks which state a component reads while evaluating its body. A change makes the readers eligible for reevaluation. For example, if a child reads a parent's state through a binding, that child can update while the parent keeps its existing body output. Each evaluation records the reads it actually made, so dependencies can change with a conditional. Terminal size, typed focus values, and shortcut hints can also be tracked reads.

A parent update can supply new inputs to its children. A child that opts into `EquatableTerminalView` can reuse its body when those inputs are equivalent. That comparison is the author's responsibility, including the sources of bindings and the behavior of callbacks. Reuse still allows outer styling and focus observers to change, and a descendant with its own pending update still gets resolved. A pending update to the child itself, an explicit root rebuild, or a modifier that must be reapplied to the body rules out this reuse.

Transactions group update requests. State writes take effect immediately and persist even if the transaction throws. The runtime can defer resolving an already mounted tree until the outermost transaction ends. A first mount can still occur inside a transaction. A preview of an already mounted tree can show the last resolved output until the transaction ends.

[Mounted state and reconciliation](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift) · [Tracked reads and writes](../Sources/TerminalUIComponentRuntime/StateSlot.swift) · [Component input equivalence](../Sources/TerminalUI/TerminalView.swift) · [Widget state](../Sources/TerminalUIInteraction/WidgetStateStore.swift)

## Layout and frame reuse

Layout decides how much space elements need and where they fit. **Measurement** answers a size request, which can be width-based or include a proposal for both axes. **Placement** assigns rectangles to children inside the space a container receives. **Composition** uses those rectangles, styles, and clipping to draw a complete cell grid. For a scroll view, layout determines an extent for the content while composition displays the portion within the viewport.

Each stage can reuse its own results. A layout node can keep a measurement for the same proposal and a child arrangement for the same allocation size when their inputs are still valid. Moving a pane can preserve its internal arrangement while changing where it draws and receives clicks. A theme change invalidates measurements, and a child whose size changes can force a parent layout to reconsider the space it assigns to siblings.

The renderer keeps a canvas and can redraw part of it when the rest is still valid. It may redraw a larger region when an element moves, siblings overlap, or a container draws across several children. Clipping can skip offscreen drawing, while measuring or placing large content can still depend on the amount of content involved.

These responsibilities share data. Layout can read widget state when measuring a surface. Rendering uses the retained layout nodes to keep drawing and the geometry used for hit testing aligned.

A composed chart is a passive surface. Its declarations supply plots, series and reference rules. The surface resolves one scale per axis, reserves cells for labels and the legend, and projects each plot into the same area. Legend swatches use the glyph and role assigned to the plotted series. Chart state belongs to the application, so changing the domain or any series supplies a fresh declaration.

The optional `TerminalUIMermaid` product supplies a passive surface to both APIs. A `MermaidDocument` holds the source and the parsed relationships independently of terminal size. The [surface](../Sources/TerminalUIMermaid/MermaidDiagram.swift) retains its most recent width and drawing plan so measurement and placement agree on the height, including when the source replaces a diagram. Placement recalculates the plan if the allocation differs from the measured width. Only visible rows are drawn. The parser resolves flowchart classes and explicit colours into per-node and per-link overrides. Drawing applies these overrides after resolving each run’s role against the current theme, so the cached plan can follow theme changes.

[Flowchart layout](../Sources/TerminalUIMermaid/FlowLayout.swift) assigns nodes to levels and reserves space through intermediate levels for long links. A return link keeps its original arrow direction even when layout visits its destination first. [Sequence layout](../Sources/TerminalUIMermaid/SequenceLayout.swift) spaces lifelines to accommodate headers and messages. Fragment boundaries retain their position between messages and their nesting depth. Layout reserves columns for the enclosing frames and rows for wrapped conditions without changing message numbering. Both layouts measure labels in terminal cells and wrap labels before positioning the surrounding strokes.

[Sizing and placement](Layout.md) · [Retained layout nodes](../Sources/TerminalUILayoutEngine/LayoutNode.swift) · [Engine wiring](../Sources/TerminalUIRendering/UIEngine.swift) · [Frame composition](../Sources/TerminalUIRendering/FrameRenderer.swift)

## Input, focus, and visibility

Keyboard and pointer routing rely on different information about the same layout. Keyboard navigation uses the controls eligible for focus in the active scope. Pointer routing uses the placed bounds, clipping, and drawing order to find a target at a terminal coordinate.

**Layout participation** means that a branch has space in the current layout. With known dimensions, navigation excludes hidden branches and branches that were left unplaced or assigned zero content size. The same exclusions apply to shortcuts and modal scope.

A control can have space in a scroll view's content while lying outside the visible window. It can still be eligible for focus, and the engine can scroll it into view. This scrolling is called **reveal**. A wheel event instead goes to the surface or viewport under the pointer and can fall back to an enclosing viewport at a scroll boundary. Manual scrolling can leave the focused control offscreen. Keyboard input, a focus change, or an explicit reveal request can resume automatic scrolling to the target.

The engine owns the focused control and uses the current modal scope and control order to choose a fallback when a control disappears. The host reports focus changes to the active presentation once its current tree is installed and dimensions are known. Typed views can observe focus through their tracked reads. Raw applications can request invalidation if focus affects their declarations.

### From an event to application code

The host decodes terminal bytes into keyboard and mouse events. The engine handles navigation, shortcuts, and control responses. Some responses, such as moving a caret or scrolling, can stay within the engine. When an event produces an application action, the host sends it to the presentation source. The typed runtime looks up the relevant binding, callback, or action handler. The raw adapter passes the action to the application's `handle(_:)` and invalidates its cached view. If an edit changes text a view reads, the next resolution can produce new elements for the engine to lay out and draw.

Before routing each event, the host resolves pending presentation changes and prepares the layout information needed for that event. If a wheel event scrolls a list and a press follows in the same batch, the host refreshes hit geometry as needed so the press reaches the newly visible item. The geometry may therefore be ahead of the last frame written to the terminal. Direct `UIEngine` callers must render again as needed to keep hit geometry current.

For controls that request a matched release, the router checks that the release reaches the same live target, local item, and modal scope as the press. A capture, such as a panel drag, can continue beyond the starting bounds while its owner and interaction scope remain valid.

[Host event dispatch](../Sources/TerminalUIRuntime/TerminalHost.swift) · [Focus policy](../Sources/TerminalUIInteraction/FocusManager.swift) · [Pointer targeting](../Sources/TerminalUIRendering/FramePointerScene.swift) · [Viewport placement](../Sources/TerminalUIRendering/FramePlacement.swift)

## Hosting and terminal output

`TerminalHost` owns the live session. It sets terminal modes, waits for input or an application update, and restores terminal settings when the session ends. TerminalUI admits one active host session per process. The engine can also run in memory, which lets previews and tests exercise layout and interaction without acquiring a terminal.

A typed `TerminalApp` connects its presentation to the host during construction. The component bodies are evaluated when the presentation is first needed. In a live session, the host supplies the initial terminal size and delivers a resize action before the first frame. The host delivers later size changes before routing input at the new size. Those changes can affect layout, focus, and pointer geometry, as well as the bodies of views that read the dimensions. Preview supplies dimensions to the same presentation and returns frame lines without dispatching a resize action.

A mounted timeline requests a frame when its deadline arrives and waits for that request to be consumed. The typed presentation samples pending timelines against one clock reading before resolving a frame. Input routing uses the last sample when it resolves the tree for an event. Unmount cancels the deadline and removes any pending request.

The terminal writer keeps a separate baseline for output. The encoder compares the composed grid with the last successfully written frame and encodes changed runs of cells. It encodes the full grid on a size change or when it has no baseline. The writer advances the baseline after the complete byte sequence is written. If the write fails, the writer discards the baseline and the live loop exits with an error. Updates that arrive during a write can remain pending for the next frame. If the host lends the terminal to a foreground command, it discards the old baseline on resuming and redraws from the current application state.

PNG previews compose sampled cells or alt text into the grid. The preview uses the terminal’s cell proportions to fit the image or calculate a centre crop within its allocation. Sampled previews area-average two samples per cell for the foreground and background of an upper half block. An engine resource caches PNG decodes and the most recent samples for each image’s output size and crop. The sampled cells participate in clipping, viewport composition, overlays, and ANSI color conversion through the same paths as text.

`TerminalUICore` decodes PNGs through Image I/O on Apple platforms and through a libpng shim on Linux. The runtime depends directly on its own C module, `CTerminalSupport`, for terminal readiness, signal handling, and foreground command execution.

Auto and native previews also record a native placement for fully visible allocations outside scroll viewports. The placement carries the same display size and source crop used for sampled cells. Later painting or backdrop dimming that touches the allocation removes its placement, leaving the composed cells available as the fallback. The host probes for Kitty graphics when a frame first contains an eligible placement. Once the terminal confirms support, the writer clears the fallback across the allocation before computing the cell diff. It sends placement deletions before cell changes and any new placements afterward. The writer owns the uploaded images and removes them before a foreground command takes over the terminal and during session teardown.

[Typed runner](../Sources/TerminalUI/TerminalApp.swift) · [Terminal session](../Sources/TerminalUIRuntime/TerminalSession.swift) · [Frame encoding](../Sources/TerminalUIRendering/Drawing/FrameEncoder.swift) · [Write and commit](../Sources/TerminalUIRuntime/TerminalFrameWriter.swift)

## Extending the system

Use `TerminalView` to build a reusable component from existing views. Its body participates in mounted state and layout through the same path as the rest of a declarative application. Use the raw engine interfaces when your extension needs to define its own drawing, input, or arrangement of children.

| Extension point | What it lets you define |
| --- | --- |
| `RetainedSurface` via `Element.retainedSurface` | A leaf control with typed transient state. It measures itself, resolves drawing and optional hit-test data for its allocation, and responds to events. The interface is provisional. |
| `ElementLayout` via `Element.layout` | A container strategy that measures and places ordinary child elements. It can use `ContainerDecoration` for drawing around children and `ResizableElementLayout` for the shared one-axis resize policy. |

Extension authors can provide equality keys for measurement, placement, or decorative drawing where the interface supports them. Equal keys let the engine reuse work across declaration changes. Authors must ensure the keys describe equivalent behavior and request layout invalidation when a state change affects measurement. Surface measurement and placement must leave application values unchanged. Custom layouts use their child measurement handles only during the layout call.

Custom leaves and layouts can be combined with existing scroll views, overlays, and dialogs. Arbitrary container viewport and layer policies and some scoped action registration remain package-internal. A custom surface can define local interactive items such as rows. Independently mounted rows inside a surface are outside the public contract.

[Custom controls and integration](Engine.md) · [Retained surfaces](../Sources/TerminalUICore/RetainedSurface.swift) · [Custom layouts](../Sources/TerminalUICore/ElementLayout.swift) · [Container metadata](../Sources/TerminalUICore/ElementContainer.swift)
