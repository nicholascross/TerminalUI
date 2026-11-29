# Architecture and development

TerminalUI turns application declarations into a grid of styled terminal cells. A typed application mounts views and resolves them to `Element` values. A raw application supplies those values directly. Both hosted paths use the same engine for layout, input, and composition and the same terminal session for I/O. See [views, state and focus](Components.md), [layout and sizing](Layout.md), and [the raw engine API](Engine.md) for authoring examples.

## From application startup to the first frame

With `@TerminalApplication` and `@main`, the generated entry point constructs a definition and calls `makeApplication()`. The argument-aware entry point parses options through `TerminalUIArgumentParser` before constructing the definition. `makeApplication()` obtains the root view value. `TerminalApp` creates a `TerminalHost` and a mounted `ComponentApplication`, then connects them through `TerminalPresentationSource` and `PresentationServices`. The connection itself defers body evaluation and terminal acquisition. [Application entry point](../Sources/TerminalUIComponentMacroSupport/TerminalApplicationMacro.swift), [argument launcher](../Sources/TerminalUIArgumentParser/TerminalArgumentLauncher.swift), [typed runner](../Sources/TerminalUI/TerminalApp.swift)

On startup the host opens the session, reads its dimensions, and delivers `UIAction.resized`. The typed adapter records the size and resolves enough of the presentation to register handlers for that first action. Before painting, the host resolves the source, installs the resulting tree in `UIEngine` when its revision changes, prepares navigation for the current dimensions, and reports eligible focus changes. It can resolve again when those callbacks leave work pending. The engine then composes a `CellGrid`. Preview follows the same resolution and composition path with supplied dimensions and returns plain lines. Preview supplies size through `sizeDidChange` and does not emit a resize action. [Typed presentation](../Sources/TerminalUI/ComponentApplication.swift), [host resolution and startup](../Sources/TerminalUIRuntime/TerminalHost.swift), [engine](../Sources/TerminalUIRendering/UIEngine.swift)

`TerminalHost.run` also accepts a raw `TerminalApplication`. Its `RawApplicationPresentation` caches the result of `view()` until invalidated or until it delivers an action to the application. Callers can drive `UIEngine.renderGrid` and event methods directly with resolved elements when they want to own the loop and action handling. `TerminalUIBridge` supplies `EngineContent` for embedding raw elements in typed composition, `ViewPresentation` for hosting a typed root through the source contract, and `engineElement` for producing a deferred component declaration. Deferred declarations need component resolution before engine rendering. [Presentation contracts](../Sources/TerminalUICore/PresentationSource.swift), [raw adapter](../Sources/TerminalUIRuntime/TerminalApplication.swift), [bridge](../Sources/TerminalUIBridge/Bridge.swift)

### Package boundaries

| Product | Responsibility |
| --- | --- |
| `TerminalUI` | Typed views, state, application services and macros. |
| `TerminalUIEngine` | Raw elements, engine and host entry points, input decoding and custom authoring interfaces. |
| `TerminalUIBridge` | Explicit composition across the typed and raw APIs. |
| `TerminalUIArgumentParser` | Typed command-line arguments and terminal flags. |
| `TerminalUIChroma` | Syntax highlighting as shared text spans. |

The typed and engine products share implementation targets and have no dependency on each other. The engine target graph excludes the component runtime and macros. `TerminalUIRuntime` depends on Core, Input, Rendering, and native terminal support. `TerminalUIRendering` joins Layout and Interaction, which individually depend on Core. The component runtime also depends on Core, where it shares the element and boundary representations with the engine. At runtime, Rendering and Layout share retained nodes, and the engine supplies widget state and surface resources to measurement. Pointer routing uses a scene interface implemented by Rendering. Keyboard and focus routing still consume an element tree projected from layout participation. [Package graph](../Package.swift), [engine wiring](../Sources/TerminalUIRendering/UIEngine.swift), [pointer scene](../Sources/TerminalUIInteraction/PointerScene.swift)

## Mounted composition and state

### Identity and lifetime

Typed lowering emits elements for primitives and descriptors for deferred bodies. The component runtime matches each descriptor by its concrete type and its composition address within the owning mount. Builder slots, conditional branches and positional loops contribute structural addresses. `ForEach` contributes a data key, allowing matching items to keep their mounts across reordering. Duplicate keys in one collection fail a precondition. The typed `.id` wrapper adds a key and changes the mount identity when the key changes. `.scope` names a lookup boundary and can be renamed while retaining its mount. [View lowering](../Sources/TerminalUI/TerminalView.swift), [builders](../Sources/TerminalUI/ViewBuilder.swift), [identity modifiers](../Sources/TerminalUI/Modifiers.swift), [mount reconciliation](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

A mount owns state slots, tasks, subscriptions, behavior registrations, and the last resolved content. A compatible mount can survive being hidden. Removing it from the composition detaches its slots, cancels its tasks and removes its descendant mounts and registrations. A retained binding to a detached slot cannot write into a replacement generation. The runtime publishes a resolved `ComponentBoundary` carrying the generation identity, a publication revision and a content revision. The latter allows the layout tree to retain a body when its surrounding metadata changes. [Mount lifecycle](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift), [state slots](../Sources/TerminalUIComponentRuntime/StateSlot.swift), [boundary representation](../Sources/TerminalUICore/ComponentBoundary.swift)

A control ID addresses engine behavior and can be scoped to a mount generation. Engine widget state uses a separate key that adds the surface type and optional variant, or an operation such as scrolling or resizing. Within a parent layout node, component children match by boundary identity and raw children generally match by slot. Pointer matching can additionally use a token for a compatible node occurrence and a local item ID supplied by the surface. Reusing a raw control ID for a different semantic value can retain widget state. `resetState(for:)` clears the engine's state for that address. [Scoped behavior](../Sources/TerminalUIComponentRuntime/ScopedBehavior.swift), [widget keys](../Sources/TerminalUICore/WidgetStateKey.swift), [retained nodes](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [engine state](../Sources/TerminalUIInteraction/WidgetStateStore.swift)

### Writes and resolution

`@TerminalComponent` generates installation for persistent properties. The runtime installs `@State` by declaration name before evaluating the body. Reading a mounted slot subscribes the evaluating mount, including when a child reads an ancestor's state through a binding. Reevaluation replaces the mount's dependencies. Writes update the value immediately and mark subscribers dirty, with equal writes suppressed where the value can be compared. Terminal size, typed focus selection and shortcut hints use the same dependency mechanism. Mutation guards reject writes to mounted state during guarded evaluation phases. Authors are responsible for side effects through other storage. [Component macro](../Sources/TerminalUIComponentMacroSupport/TerminalComponentMacro.swift), [state wrapper](../Sources/TerminalUI/State.swift), [dependency tracking](../Sources/TerminalUIComponentRuntime/StateSlot.swift), [tracked services](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

The update driver coalesces wake requests. Resolution follows dirty ancestry and refreshes affected children in declaration order, replacing changed boundary output through their ancestors. A clean ancestor can retain its body while a descendant changes. When a parent supplies new child inputs, ordinary bodies are evaluated with those inputs. `EquatableTerminalView` can retain a clean body if its author reports equivalent inputs and neither envelope has deferred modifiers. The runtime still incorporates the new envelope and visits independently dirty descendants. Equivalence must account for sources of bindings and the behavior of captured callbacks. Explicit root invalidation bypasses this body reuse. [Input equivalence](../Sources/TerminalUI/TerminalView.swift), [resolution and publication](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

Transactions defer pending resolution of an already mounted tree and coalesce wake requests until the outermost scope exits. Reads see writes synchronously, and the first mount can still occur inside a transaction. A preview during a transaction can compose the previously resolved output. The host stops its resolution loop if pending work remains and the source revision stops advancing. [Update driver](../Sources/TerminalUIComponentRuntime/UpdateDriver.swift), [component resolution](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift), [host resolution](../Sources/TerminalUIRuntime/TerminalHost.swift)

## Measurement, placement and composition

`FrameRenderer` owns the live layout tree, canvas and input geometry. `LayoutMeasurer` computes intrinsic size by width for raw paths and by a two-axis `LayoutProposal` for negotiated layouts. Container strategies receive `LayoutSubview` proxies to their children, then return assignments in local content coordinates. The engine checks assignment indices, keeps the first assignment for a repeated index, and bounds rectangles to the available allocation. Fill forwards local bounds to the first child. An overlay can measure its base for intrinsic size and fit its top layer separately. Viewports resolve their content extent separately from their visible allocation. [Raw measurement](../Sources/TerminalUILayoutEngine/LayoutMeasurer.swift), [negotiated measurement](../Sources/TerminalUILayoutEngine/NegotiatedMeasurement.swift), [child assignments](../Sources/TerminalUILayoutEngine/ChildLayout.swift), [viewport placement](../Sources/TerminalUIRendering/FramePlacement.swift)

Each `LayoutNode` retains measurement results by width or proposal, inferred preferences, and child assignments at the last content size. During reconciliation the engine compares measurement inputs, placement policy and local composition separately. Declaration changes can invalidate an ancestor that measures its children. Fixed outer dimensions can stop intrinsic-size propagation while work inside the branch continues. A child that moves with the same allocation size can keep its local plan and publish geometry at the new origin. Identical child occurrences and rectangles can retain the spatial index. Theme changes invalidate measurements. [Retained node reconciliation](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [child placement reuse](../Sources/TerminalUILayoutEngine/ChildLayout.swift), [theme invalidation](../Sources/TerminalUIRendering/UIEngine.swift)

Placement establishes which branches participate in navigation. A hidden, unassigned, or zero-content-sized branch is excluded from installed navigation, including shortcuts and modal scope. A positive-sized branch clipped by a viewport can still participate in focus and reveal. Before routing input at known dimensions, the host prepares allocation-dependent navigation. The renderer resolves the assignments that matter to participation without requiring those branches to draw. [Participation and projection](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [frame participation](../Sources/TerminalUIRendering/FrameRenderer.swift), [navigation ordering](../Sources/TerminalUIInteraction/ElementTree.swift)

During composition, the painter translates local placements into the current coordinate space, applies clipping, draws surfaces and decorations, and publishes hit geometry. It uses child placement indexes where applicable. Small allocations can scan directly, ordered allocations can search an edge and scan candidates, and large unordered allocations can query packed bounds. Reveal and active pointer paths can require visits outside the clip, and overlays have their own paint path. Large allocations and leaf internals can still require work proportional to their content. [Frame painter](../Sources/TerminalUIRendering/FramePainter.swift), [placement index](../Sources/TerminalUILayoutEngine/PlacementIndex.swift), [list placement](../Sources/TerminalUICore/Widgets/ListSurface.swift)

The renderer can reuse an unchanged canvas or repaint affected paths into a retained canvas of the current size. It widens damage for shared composition such as overlapping siblings, decoration, or a viewport. If changed sizing or declarations alter an ancestor's assignments, it recomposes from the affected ancestor so old cells and stale geometry are replaced. Invalid or root-wide damage can require full composition. Canvas reuse and terminal byte diffing are separate operations. [Damage paths](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [frame composition](../Sources/TerminalUIRendering/FrameRenderer.swift)

## Input, focus and scrolling

`TerminalSession` reads bytes. `InputDecoder` keeps partial sequences and paste state across reads and emits keyboard and mouse events. The host uses an idle deadline to flush incomplete escape input. For each key, the host resolves and installs pending declarations before dispatch. `KeyboardRouter` checks scope shortcuts, applies traversal or modal dismissal, then routes through the focused control's bindings and response, with delegation where declared. Local effects can repaint or invalidate layout. An application action goes back to the presentation source. The mounted adapter dispatches scoped behaviors or fallback handlers, and bound controls use those behaviors to propose values to application bindings. The raw adapter calls `handle(_:)` and invalidates its cached view. [Input decoder](../Sources/TerminalUIInput/InputDecoder.swift), [host event dispatch](../Sources/TerminalUIRuntime/TerminalHost.swift), [keyboard routing](../Sources/TerminalUIInteraction/KeyboardRouter.swift), [bound controls](../Sources/TerminalUI/BoundControls.swift)

For example, an edit in a bound `TextField` updates engine-owned caret state and proposes a new string in a scoped `textChanged` action. The registered setter writes to the binding. A mounted state write dirties its readers, and an untracked binding requests a refresh of the owning mount so the next declaration reflects the setter's result. This lets a binding normalize or reject the proposed string. The next input or paint resolves the pending declarations before using them. [Editor response](../Sources/TerminalUICore/Widgets/EditorSurface.swift), [widget state](../Sources/TerminalUIInteraction/WidgetStateStore.swift), [bound setters](../Sources/TerminalUI/BoundControls.swift), [action delivery](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

For a mouse report, the host also prepares current input geometry. A compatible leaf can resolve new hit data at its existing bounds. Other cases can require in-memory composition before the report is routed, so a wheel followed by a press in the same batch can reach the newly exposed item before terminal output. Direct `UIEngine.handleMouseEvent` callers supply current geometry by rendering when needed. [Engine preparation](../Sources/TerminalUIRendering/UIEngine.swift), [input geometry refresh](../Sources/TerminalUIRendering/FrameRenderer.swift)

`FramePointerScene` resolves hits against the current publication, using the effective clip, modal scope and composition order. `PointerRouter` owns the pressed target and capture lifetime. An ordinary matched release checks the live occurrence, current scope and the surface's local hit ID. A capture can continue beyond its initial bounds and must validate against the current owner and scope. Text selection uses logical source ranges and the visible cell map, and the host delivers copied text to the terminal. Panel dragging uses a feasible allocation from the parent layout and can roll back on cancellation. When capture feedback changes placement, the engine can compose a correction and a final rollback pass before returning the frame. [Pointer queries](../Sources/TerminalUIRendering/FramePointerScene.swift), [routing and capture](../Sources/TerminalUIInteraction/PointerRouter.swift), [placement feedback](../Sources/TerminalUIRendering/UIEngine.swift)

`FocusManager` owns the current control address and tracks prior order and modal focus. It validates requests in the active scope, restores focus on modal exit where available, and chooses a successor or fallback when a control disappears. Before dimensions exist, a focus request may be provisional. The host checks that dimensions are known and that the active source's revision is installed before publishing a changed focus target. That updates tracked focus in the mounted runtime. Raw applications that derive declarations from focus can request host invalidation from `focusDidChange`. [Focus policy](../Sources/TerminalUIInteraction/FocusManager.swift), [host publication](../Sources/TerminalUIRuntime/TerminalHost.swift), [component focus tracking](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

The widget store holds pending scroll offsets and last resolved viewport state. A wheel query offers input along the hit path from the innermost eligible surface or viewport outward. A viewport at its boundary can leave the event for an ancestor. The renderer clamps container offsets to the extent, accounts for follow-end behavior, and resolves nested reveal through the target's assignments. Manual scrolling can suppress automatic reveal along the path and leave keyboard focus on a clipped control. Keyboard interaction, focus changes or explicit reveal can resume automatic visibility. Leaf viewports interpret offsets in their own units. [Wheel query](../Sources/TerminalUIRendering/FramePointerScene.swift), [scroll state](../Sources/TerminalUICore/Geometry/ViewportState.swift), [viewport reveal](../Sources/TerminalUIRendering/FramePlacement.swift)

## Terminal session and output

The live host owns the controlling TTY session and guards against a second active TerminalUI session in the same process. The session saves terminal attributes, installs signal support, and restores the terminal on exit. The wait observes terminal input, signals and an application-update wakeup. A resize signal can wake the loop. The host reads actual dimensions with `TIOCGWINSZ` after the wait and delivers a changed size before routing input from that iteration. A size change schedules repaint, causes the engine to check its navigation and pointer state for the new allocation, and can invalidate component bodies that read terminal size. Zero-sized live allocations defer frame production. [Host loop](../Sources/TerminalUIRuntime/TerminalHost.swift), [session](../Sources/TerminalUIRuntime/TerminalSession.swift), [signal support](../Sources/CTerminalSupport/Signals.c)

`FrameEncoder` compares the composed grid to its committed grid and emits cursor-addressed runs. It expands dirty cells to cover both halves of wide glyphs and emits the full grid when dimensions differ or the baseline has been discarded. `TerminalFrameWriter` commits the new baseline after the transport accepts the complete byte sequence. A failed write discards the baseline and propagates out of the live loop. The host awaits each frame write, and state changes during that await remain pending for a subsequent frame. Foreground command handoff suspends terminal mode and cancels pointer presses. On resumption, the host discards the frame baseline, resets decoding, and samples the size again. [Frame encoder](../Sources/TerminalUIRendering/Drawing/FrameEncoder.swift), [frame writer](../Sources/TerminalUIRuntime/TerminalFrameWriter.swift), [output transport](../Sources/TerminalUIRuntime/TerminalOutputWriter.swift), [session handoff](../Sources/TerminalUIRuntime/TerminalHost.swift)

## Custom components, surfaces and layouts

| Interface | What the author supplies |
| --- | --- |
| `TerminalView` in `TerminalUI` | A typed body composed from existing views. `@TerminalComponent` installs mounted state and application context. Bindings and event modifiers connect application values and behavior. |
| `Element.retainedSurface` in `TerminalUIEngine` | A `RetainedSurface` with typed transient state, measurement, placement and event response. Its placement draws in local cells and can supply typed hit data and a viewport result. |
| `Element.custom` | A `CustomWidget` with measurement, local drawing and optional input. The compatibility adapter implements the surface lifecycle and conservatively requests rebuild for consumed input. |
| `Element.layout` | An `ElementLayout` that measures real children and returns ordered assignments. `ContainerDecoration` draws around the children. `ResizableElementLayout` can opt into the shared one-axis resize allocator. |

A retained surface can request scroll, capture or layout invalidation through its input context. The engine opens its concrete types behind a common representation and stores transient surface state between operations under a keyed address. A passive surface can omit the ID. Inactive engine state is retained up to a bounded count after tree updates. The placed input payload is chosen by the author and can outlive composition. `CustomWidget`, for example, uses the widget itself as its hit payload. The surface contract is provisional. Measurement keys describe equivalent intrinsic work, and layout strategies can supply separate measurement and placement keys. Decorations can supply a paint key. The engine uses equality at these cache boundaries, while authors are responsible for the equivalence those keys represent and for requesting layout invalidation when state changes measurement. [Surface contract](../Sources/TerminalUICore/RetainedSurface.swift), [legacy adapter](../Sources/TerminalUICore/LegacyWidgetSurface.swift), [layout contract](../Sources/TerminalUICore/ElementLayout.swift), [decoration contract](../Sources/TerminalUICore/ContainerDecoration.swift)

The public API supports combining custom leaves and child layouts with existing scroll views, overlays and dialogs. Some operations still require package access, including authoring an arbitrary container viewport or layer policy and parts of scoped action registration. Collection rows inside surfaces are local items. The extension API supplies real child layout through `ElementLayout`, with no mechanism to mount virtual rows inside a surface. The external consumer script exercises copied editor and composition sources in an ordinary Swift package. Its separate package-access probe compares additional built-in implementations. [Container representation](../Sources/TerminalUICore/ElementContainer.swift), [public composition factories](../Sources/TerminalUICore/Element.swift), [external consumers](../Scripts/test-terminalui-api.py)

## Application testing

Use `ApplicationHarness` to render a view, send input and inspect focus without acquiring a terminal. The following test checks that editing a bound field updates another view.

```swift
import TerminalUI
import Testing

@TerminalComponent
struct GreetingForm: TerminalView {
    @State private var name = ""

    var body: some TerminalView {
        Column {
            TextField(id: "name", text: $name).initialFocus()
            Text("Hello, \(name)")
        }
    }
}

@Test @MainActor
func greetingUpdates() {
    let app = ApplicationHarness(root: GreetingForm())
    _ = app.preview(width: 40, height: 8)
    app.send(KeyEvent.paste("Ada"))
    let screen = app.preview(width: 40, height: 8).joined(separator: "\n")
    #expect(screen.contains("Hello, Ada"))
}
```

The harness also accepts `TerminalEvent` for mouse input. Its context provides focus and reveal operations. Use `transaction` to batch updates and `unmount` to release the mounted screen. Metrics are available when diagnosing update behaviour.

## Repository checks

Run commands from the repository root with Swift 6.3. The PTY scripts require Linux and Python 3.

```sh
swift build -j 4
swift test -j 4
```

Check the public API from an external Swift package, including macro expansion and module boundaries.

```sh
bash Scripts/test-terminalui-components-consumer.sh
```

After building, exercise keyboard and mouse input, resizing and terminal restoration.

```sh
python3 Scripts/test-terminalui-components-pty.py
python3 Scripts/test-terminalui-layout-pty.py
python3 Scripts/test-terminalui-layout-pty.py --no-mouse
python3 Scripts/test-terminalui-pty.py
python3 Scripts/test-terminalui-engine-pty.py
```

The repository-browser checks use temporary Git repositories and verify that browsing preserves their working files, index and branch. Interaction probes live under `Tests/Fixtures`, and runnable examples live under `Examples`.

PTY checks cover the host on Linux. Validate Unicode display, modified key reporting and terminal cleanup in the target emulator or multiplexer when changing those behaviours.

The latency test measures input dispatch, painting, frame encoding and a memory sink for a retained document with and without its scrollbar. The highlighted document benchmark measures scrolling and repainting in memory. Run both at the baseline and the candidate revision with the same build settings.

```sh
swift test -j 4 --filter TerminalHostLatencyTests
swift run HighlightedScrollDemo --benchmark
```
