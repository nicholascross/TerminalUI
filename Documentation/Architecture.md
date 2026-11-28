# Architecture and development

This guide is for contributors and application authors testing their views. For the public layout DSL, start with [layout and sizing](Layout.md) and [views, state and focus](Components.md).

## Package structure

| Product | Purpose |
| --- | --- |
| `TerminalUI` | Declarative views, containers, controls, state, macros and application services. |
| `TerminalUIArgumentParser` | Optional typed arguments and terminal flags. |
| `TerminalUIEngine` | Raw elements, hosting, rendering, input and custom widgets. |
| `TerminalUIBridge` | Explicit integration between declarative views and raw elements. |
| `TerminalUIChroma` | Syntax highlighting as shared semantic text spans. |

The declarative and engine APIs share implementation targets without depending on each other. The bridge depends on both. Public entry points expose curated types rather than re-exporting implementation modules; engine-only consumers do not compile the component macros.

| Implementation target | Responsibility |
| --- | --- |
| `TerminalUICore` | Element, surface, layout and drawing contracts, shared text layout, and built-in element implementations. |
| `TerminalUIInput` | Keyboard, paste and mouse decoding. |
| `TerminalUILayoutEngine` | Retained node storage, measurement, child allocation and geometry publication operations. |
| `TerminalUIInteraction` | Keyboard and pointer routing, focus, viewport requests, control state and gesture policy. |
| `TerminalUIRendering` | Live scene lifetime, damage, painting, retained frames and terminal encoding. |
| `TerminalUIRuntime` | Hosting, update wakeups and terminal lifecycle. |
| `TerminalUIComponentRuntime` | View identity, state, dependencies and scheduling. |
| `TerminalUIComponentMacros` / `TerminalUIComponentMacroSupport` | Application and component macro expansion. |
| `CTerminalSupport` | Native terminal waiting and signal support. |

[Package.swift](../Package.swift) defines the dependency graph.

## Runtime responsibilities

View composition retains structural identity through conditionals and keyed collections. The component runtime stores local state, records dependencies and schedules affected views. Resolved elements carry revision boundaries so unchanged subtrees can be reused.

`UIEngine` coordinates rendering and interaction. `FrameRenderer` owns the live scene and schedules full, subtree and selection repaints. `KeyboardRouter` and `PointerRouter` dispatch input through focus and control-state services. Pointer routing borrows current placement and hit regions for a single event.

A surface measures itself and resolves a plan for its assigned rectangle. The plan draws into the current canvas and can publish compact input geometry and a resolved viewport. The component owns its algorithms and can retain private state under a scoped identity, share per-engine resources, and reuse measurements through a component-supplied key. A weak per-node reference can reuse a cache entry without keeping it alive after eviction. Each surface can request a targeted repaint or emit an action that rebuilds the view.

Containers host real children. Layout strategies measure them through `LayoutSubview` and assign `LayoutPlacement` rectangles. Raw stacks choose width-based child sizing and keep their allocation order. Negotiated layouts accept a proposal on both axes. Resolved assignments stay in content coordinates. Painting, reveal and input use the same assignments with the appropriate clip and viewport translation. An ordered, disjoint layout can use declared child order for hit testing and repaint. Other layouts can omit or reorder children and recompose when a damaged child overlaps another placement.

Viewports, decoration passes, layer fitting and effects, input scope and focus delegation are independent of the child layout. A viewport translates and clips descendant placement, and reveal resolves nested offsets from the inside out. A decoration can draw before and after children and can opt into repainting as a unit. An outline uses the second pass to join horizontal strokes drawn by its children. Overlay composition carries stroke and source maps with visible cells. Resize requests attach a hit region and optional marker to a child. The parent layout supplies the feasible allocation used during capture.

### Retained scene ownership

The scene comprises the reconciled declarations, their stable node identities, intrinsic measurements, content-space assignments and the viewport-translated bounds and clips. Assignments determine admission and paint order. Local hit data comes from the same surface allocation as drawing. Selectable cells and strokes come from composition, where occlusion is known. A retained canvas supports incremental paint. The terminal encoder's committed grid belongs to output delivery.

`FrameRenderer` owns the tree, damage and publication of current input geometry. It invalidates the previous borrow when declarations, allocation or damage make the borrow stale. It publishes a replacement after painting or a valid input-only surface refresh. Layout computes and validates assignments on its nodes. Composition calculates the bounds and clips and publishes them through node operations. An input-only refresh replaces leaf hit data while preserving the existing bounds and clip. A resize allocation changes together with measurement and assignment invalidation along its path. The renderer can reuse the resulting assignments when it decides whether damage can stay local. [Frame renderer](../Sources/TerminalUIRendering/FrameRenderer.swift), [Retained nodes](../Sources/TerminalUILayoutEngine/LayoutNode.swift)

Application text and selected values live in the application. An editor's caret, selection anchor and preferred column are component state retained by control identity. Resolved viewport offsets and pending scroll requests meet in `WidgetStateStore`, which accepts offsets from placement and clears the corresponding request. The store also owns reveal suppression and eviction. The router chooses scroll targets and maintains the pointer session. Its live-resize and rollback outcomes carry proposed allocations to the scene owner. Release records the preferred size before the host delivers the existing callback. Only a surface capture that needs its owner's path kept resolved supplies that path for the next paint. Capture no longer marks layout nodes. [State store](../Sources/TerminalUIInteraction/WidgetStateStore.swift), [Pointer routing](../Sources/TerminalUIInteraction/PointerRouter.swift), [Outcome application](../Sources/TerminalUIRendering/UIEngine.swift)

The owner uses the existing tree and canvas. A wheel followed by a press can refresh one leaf against the new scroll offset without composing an intermediate frame. A change that affects overlap, admission or selectable cells uses the necessary composition path. Output still awaits a successful write before advancing the encoder baseline. The next input sees the current logical scene, including changes that occurred while output was pending.

### Resolved geometry and pending output

Applications own text, checked and selected values, and persistent size preferences. Components retain transient state such as the caret, preferred column or highlighted list item. The engine retains pending viewport requests, the last resolved viewport and active gestures. Viewports can use different units. Scroll views use content cells, editors use visual text rows, and lists and tables use item indices.

Editor drawing, caret navigation and pointer mapping share a bounded coordinate cache. Intrinsic measurement wraps ordinary text for compatibility. It can wrap at spaces, while caret layout wraps at cell boundaries and can reserve an end position on a full row. Drawing and pointer mapping use the first 100,000 graphemes. Keyboard edits can reach the full value. Lists reuse cached title wrapping, and table placement reserves its header and borders before allocating visible rows.

`TerminalHost` awaits each immutable frame write before reading again. The encoder commits its diff baseline only after a successful write. Application updates can remain pending during the await. Within a decoded batch, dispatch resolves previous changes before targeting the next pointer report. For example, a wheel step followed by a click can pick a newly visible row. Terminal reports carry coordinates, so routing uses the current logical scene.

For placed leaves with damage confined to their local content, input can refresh their plans without painting and reuse them for the next frame. This path requires unchanged terminal dimensions and a retained canvas. The renderer keeps one child assignment plan per node and assigned size. Declaration updates, theme changes and layout invalidation retire that plan. The viewport can reuse untranslated assignments as it scrolls. Source maps still depend on composition to account for clipping and occlusion.

A surface can request layout invalidation when retained input state affects measurement. The engine clears its measurement memo and invalidates measurements and assignments through its ancestor path. When the terminal allocation is stable, the renderer compares new assignments along the affected path. A change to sibling allocation promotes repaint to the first ancestor that changed the assignments. Overlap, viewport composition and decoration still determine the safe repaint scope. Painting reuses the plans computed during this check. A rebuild can retain measurements through component revisions and measurement keys, and still replaces the affected declarations and their assignments.

### Pointer capture

The pointer router owns a single primary-button session. The initiating policy owns how to interpret motion, release, wheel, periodic ticks, placement refresh and cancellation. A surface can request capture from its normal press response when the host enables pointer motion. Later events see the owner's current local coordinates, bounds, clip and hit data, including when the pointer leaves the original region. Capture can keep the owner's path resolved across viewport translation and can request an enclosing viewport step. Effects flow through normal subtree repaint, measurement invalidation and action dispatch. A new press, host handoff, terminal size change, key event, lost owner or invalid modal scope can end the session. Surface and resize capture consume Escape. Text selection clears on key input and lets Escape continue through key routing.

Layout resize and selectable text use the same session lifecycle. The resize algorithm anchors an edge, validates the feasible allocation and rolls back or commits the saved size. Text selection keeps its source interval, applies selection-specific edge autoscroll and obtains copied bytes through the selectable source. The host delivers copied text. Ordinary matched release remains a separate input policy for controls such as buttons and collection items. It checks control, item, scope and live hit identity.

### Focus, participation and reveal

A layout assignment admits a declared child into its spatial subtree. Omission by a resolved layout excludes the branch from keyboard traversal, explicit focus, scoped shortcuts, modal lookup and pointer hit testing. Child slots and declaration order survive this projection, so overlapping paint order does not change Tab order or the meaning of a focus delegate. A clipped assignment remains eligible for navigation according to its focus and input policies. A nested conditional layout can resolve admissions while clipped without drawing its subtree. Reveal follows admitted placements from the inner viewport out and publishes a corrected focus when an allocation removes its previous target.

Two compatibility semantics still need scrutiny. An explicit zero-sized assignment preserves logical eligibility. Raw and negotiated stacks use these assignments when space runs out, and a compact choice dialog can assign zero rows to its message viewport. Such a target has no useful reveal rectangle. Also, programmatic focus or key dispatch before a matching allocation exists uses the declaration as a provisional scope. One corrective composition can follow a focus change discovered while resolving placement. Hosts can publish the provisional focus from a new declaration before publishing the corrected focus. Stable focus observation across that transition and the intended policy for zero-sized assignments warrant review.

Lists and tables use one control address with row indices and item identities owned by the surface. Their offscreen rows already support keyboard navigation and internal reveal. An independently addressable virtual **element** would need an explicit identity and admission rule, plus a way to obtain or materialize its reveal placement. No current element supplies that precedent. A long viewport of real children and a surface-managed virtual collection use the existing contracts without a separate virtual-child protocol.

## Component externalisation

An independently distributed Swift package can use public composition, `ElementLayout`, `CustomWidget` and the provisional retained surface contract. The table records where the existing implementations still need package-level operations.

| Element | Implementation through shared contracts | Remaining barrier or qualification |
| --- | --- | --- |
| Text and plain or styled Paragraph | Surface measurement, wrapped text cache, drawing and selectable byte sources. Relocated styled Paragraph runs through selection, scrolling and copy. | The public wrapping modifier names `TextSurface` in the factory layer. A surface can own the same wrapping policy. The resolved drawing and selectable source contracts are package-only. |
| StatusBar and Progress | Compositions of text with a role or formatted percentage. | Public composition can implement these elements. An independently implemented text surface has the Text access restrictions. |
| Button | Surface sizing, drawing, focus and matching release with stable identity. Relocated Button executes key and pointer activation. | Invocation of declarative activation observers additionally uses scoped action metadata. The public widget path has different paint and rebuild characteristics. |
| Divider | Surface drawing with shared horizontal stroke metadata. Relocated Divider composes with the relocated outline. | Stroke recording and queries needed for outline joins are package-only. |
| Spacer | Empty drawing, fill sizing and the stack's cross-axis spacer hint. | `isSpacer` remains explicit in layout semantics. Public composition can reuse Spacer. Constructing an equivalent raw hint uses package access. |
| TextField and TextEditor | Both factory methods and a separate SwiftPM package compile the same surface and coordinate code against the provisional contract. Both modes match styled frames, actions, focus and render work counts. | The separate package also exercises scoped submit and a batched wheel, press and edit through the host. Editor selection belongs to the editor's caret and anchor policy. |
| List and MultiSelectList | Shared list surface with local cursor, item identities, targeted viewport damage and selection policy. Relocated List executes navigation. | Multi-select variants run in built-in tests. Large wrapped lists still visit title layouts during placement. Independent focus addresses for collection items would need a virtual-element contract. |
| Table | Shared surface with column sizing, fixed headers and visible-row hit geometry. Relocated Table executes navigation. | Wider and bordered variants run in built-in tests. The efficient surface path uses package access. |
| SegmentedPicker, Tabs and MenuBar | Public custom widget measurement, drawing and matching input. Relocated strip and bar execute key navigation and activation. | The public widget path uses an offscreen canvas and conservative rebuilds. Full MenuBar shortcut and availability composition uses package-only scope metadata. Tabs aliases SegmentedPicker. |
| Menu | Dialog, field and list, scope bindings, action availability and activation observers. Search and selection policy live in the composition. | Full composition needs package-only focus links and scope metadata. Dialog and List carry the same qualifications here. |
| Row, Column and Stack | Raw or negotiated measurement, child placement and an optional feasible resize allocation. Both allocation strategies run relocated. Public layouts have working measurement and placement. | Raw stacks use negotiated allocation when compatible resize requests are present. A resizable layout still supplies the common constrained one-axis allocation. |
| Panel and PanelTab | Outline decoration, focus delegation, bindings and optional declared resize hit region. A relocated outline and layout execute live resize. | The full tabbed composition runs in built-in tests. Layout-linked capture uses one-axis stack negotiation. The header, focus delegation and resize descriptors are package-only. |
| ScrollView | Fill placement, viewport state, clipping, reveal, follow-end and optional gutter. Relocated scrollbar and viewport declaration execute retained scrolling. | The child viewport translates vertically. Scroll composition still refreshes affected descendants and visible cells together. |
| Overlay, Dialog and ChoiceDialog | Layer fitting, order and backdrop, modal scope, outline and compact child allocation. | Overlay composition and scoped input are shared. Independently writing the layer and modal descriptors requires package access. Tiny allocations retain the zero-size eligibility described above. |
| Banner and ShortcutBar | Component state and tasks, focus observation, composed text and buttons. | Public composition can express Banner's presentation. The exact ShortcutBar hint projection and primitive wrapper internals use package metadata. |
| EmptyView, TupleView, OptionalView, ConditionalView, ArrayView, AnyTerminalView and ForEach | Public builders, identity and keyed composition. Overlay and modifiers lower through these same facilities. | A composite can build on these facilities from another package. Implementing equivalent primitive lowering or custom scoped action wiring uses package access. |

### Evidence and remaining engine knowledge

1. **Source independence.** Measurement, paint and event routing dispatch through surfaces, layout strategies and generic container descriptors. The engine has no dispatch branch for individual editors, lists, tables, menus or tab controls. Built-in convenience factories still construct these implementations. `Element.wrapping` references the concrete text type, and the panel factory builds the header and resize metadata.
2. **Compilation.** The consumer script copies thirteen current implementation files, adds the Core import and compiles them in a separate Swift module with package access. It uses no `@testable` imports. Stack resize uses a neutral direction property and shared allocation helper, so the relocated stack algorithm conforms without depending on the built-in stack type.
3. **Execution.** The relocated module creates elements through the surface, custom widget, layout and container registration used by built-ins. It links to the ordinary engine with no registry, dispatch change or alternate renderer. The fixture constructs both trees from the existing implementation bodies.
4. **Behaviour.** The probe compares styled frames, focus, action delivery, collection navigation, selection copy and panel resize. The normal test suite and Linux PTY checks exercise the integrated implementations. They provide wider coverage than the relocated probe and leave untested relocated combinations as such.
5. **Performance.** The probe compares reconciliation, measurement, paint and frame counters. Timing comparisons separately exercise retained scrolling, focus and reveal, resize and selection. Work-count parity for the probe and timing for those paths are narrower evidence than performance parity across all workloads.
6. **Independent Swift package.** In addition to the public widget, layout, declarative and bridge checks, SwiftPM now compiles the two production editor files directly in the external package. Its tests cover both editor modes, clipboard paste sanitization, caret movement and selection, enabled/focus behavior, resize and Unicode clipping, state reset and identity, and edits beyond the drawing limit. The Linux PTY check batches wheel, caret placement and typing against the host and compares the final values and view work. Negative checks cover the legacy surface protocol, state storage, memo, paint context, selection map and layout node.

### The editor contract

The editor needs a proposed width and the same text width and word-wrap policy as ordinary text, plus reusable computations at that width. Its own bounded coordinate cache determines visual rows and is shared through a typed per-engine resource. A measurement key lets the engine reuse intrinsic sizes. The editor publishes its allocated viewport in visual-row units, receives a pending or last resolved offset, and decides where to reveal the caret. The engine decides when a wheel scroll suppresses reveal and when to re-enable it. Retained nodes, shared cache entries and viewport transitions stay inside the engine.

The editor owns the input geometry it publishes and receives it typed on a local pointer event. Focus and the declared submit action arrive resolved. Drawing uses local coordinates with resolved appearance and clipping. Returning an action lets the application update the text. An input that only changes retained data can request repaint or layout invalidation. The editor preserves its existing response choices, including rebuild requests for caret operations that previously requested one. The leaf draws into the current frame, and the engine can resolve input without painting in the same path it uses for built-ins. [Retained surface contract](../Sources/TerminalUICore/RetainedSurface.swift), [Editor](../Sources/TerminalUICore/Widgets/EditorSurface.swift), [Independent consumer](../Tests/Fixtures/IndependentEditorConsumer/Main.swift)

These provisional interfaces are available with ordinary imports for experimentation. Their adapter supplies typed state and geometry over the existing retained execution path, reusing the same scene and composing directly into its canvas. The public surface and package contract currently coexist. Capture with a moving clip, matched item release, selectable text source associations, and decoration and parent-layout resizing still need evidence from other components before stabilising that boundary.

On Linux with Swift 6.3.3, five optimized runs against `3e23d55` measured 90 events each per workload. Median time per event was 1.022 → 1.016 ms for resize, 1.862 → 1.608 ms for focus and reveal, 0.320 → 0.302 ms for viewport wheel input, 0.905 → 0.847 ms for selection with wheel scrolling, and 0.0414 → 0.0431 ms for selection without scrolling. Resize painted 708 nodes across the run, down from 808, with the same measurement and frame counts. The selection-only timing increased by about 2 microseconds. The retained host scroll test at debug settings went from 4.28 → 3.28 ms without a scrollbar and 4.34 → 3.32 ms with one. These measurements exclude terminal I/O.

The engine recognises input scopes, viewport state, layer composition, stroke and selectable-source metadata, and the resize allocation contract. These services require coordinated behaviour across boundaries. The host has a dedicated clipboard delivery path. Resizing still stores the preferred size in a dedicated state field and emits a main-actor commit callback. These paths serve shared operations and can run with a separately implemented layout and decoration. Custom widget offscreen drawing and conservative rebuilds are a compatibility execution path. Surface capture is available now. Container-owned gesture initiation and arbitrary allocation policy driven by retained gesture state still need a stable contract.

### Module encapsulation

Consider each target as a separate package, with public visibility granted to the interfaces it deliberately offers other targets. The test is whether a target could change how it carries out its work while preserving the behaviour its clients depend on. The current boundaries have mixed results.

| Boundary | Assessment under externalisation |
| --- | --- |
| `TerminalUIInput` and `CTerminalSupport` → Runtime | The decoder turns bytes into terminal events. The C shim supplies terminal and process operations. Runtime uses those interfaces and owns buffering, deadlines, session restoration and output delivery. Each implementation can change independently within those contracts. |
| Runtime → Rendering | Grids, event dispatch, repaint and engine focus/reveal operations form a coherent host interface. The encoder's prepare, commit and discard operations preserve the diff baseline across terminal write failures. The host already owns the write. Host-specific copy, wake and capture scheduling can stay package-internal. |
| `TerminalUIComponentRuntime` → declarative adapter | Mount installation, state reads/writes, task lifetime, application services, action dispatch and transactions are deliberate package interfaces. The runtime owns invalidation, scheduling and mount records. The adapter supplies a root, diagnostic and host wake callback. The remaining weak point is the erased `ComponentDescriptor.body(context: AnyObject)` contract. `ViewDescriptor` must know to cast the context to `MountContext`, and composition and scoping share writable `Element` metadata. |
| `TerminalUILayoutEngine` → Rendering and Interaction | Content-space child assignments and admission are useful layout outputs. Layout Engine owns assignment validation, caching and comparison. Rendering publishes geometry on retained nodes. Interaction reads the same nodes through the borrowed scene, including order, clipping and placement data. Those reads still tie the modules to one scene representation. |
| Core → engine and component clients | Geometry, size, events, styles, `ElementLayout`, `CustomWidget` and presentation protocols have clear roles. The provisional retained surface contract exposes the editor's foundational operations. The internal surface and container contracts still mix capabilities with execution and storage details. |
| `TerminalUI` and Engine → Bridge | The product facades curate the higher- and lower-level APIs. `TerminalPresentationSource` is a deliberate seam for a bridged host. The reverse direction uses `ViewDescriptor`, `PrimitiveView.lower` and writes `compositionPath` directly. TerminalUI should own deferred element creation and insertion into typed composition so Bridge can use conversion operations without knowing the descriptor or path representation. |
| Macro support, macros, ArgumentParser and Chroma | Macro support supplies SwiftSyntax expansion types to the plugin and tests. ArgumentParser consumes the declarative application API and Chroma produces Core text spans. These roles have intelligible interfaces and require no Swift `package` declarations of their own. Macro expansion still relies on intentional compiler support such as `StateInstallation`. |

The retained placement work in `41f28e4` gave Rendering direct cache read/write operations and gave Interaction access to the omission list. Those callers now ask the layout target for assignments, stability or admission. The runtime's scheduler, subscriber lists and mount records are module implementation details, as are the editor's coordinate cache and text positions. They can change while the runtime's state and the editor's sizing, paint and input contracts hold. [Child assignment resolution](../Sources/TerminalUILayoutEngine/ChildLayout.swift), [Component runtime](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift), [Editor coordinates](../Sources/TerminalUICore/Widgets/EditorCoordinates.swift)

The relocation fixture builds with `-package-name terminalui`. For Text, Button, List and Table it establishes reuse of the internal surface protocol. Their broader requirements include local hit identity and matched release, or associating painted cells with the logical text that can be copied. Those requirements inform a future surface contract. A weak cache-entry slot, a full `Element` in a paint callback, a layout node's object identity as selection owner and a canvas source map are internal representations. The public `CustomWidget` path still uses offscreen drawing and conservative rebuilds. [Consumer checks](../Scripts/test-terminalui-api.py), [Internal surface contracts](../Sources/TerminalUICore/ElementSurface.swift), [Paint context](../Sources/TerminalUICore/Drawing/ElementPaintContext.swift)

Divider and Outline relocation depends on stroke queries and the decoration's `repaintingDescendant` flag. Stroke joining and drawing before or after children can be deliberate capabilities. A decoration's need to branch on the renderer's repaint path signals a shared invariant. Scrollbar and the viewport descriptor use legitimate viewport operations. The renderer's manual-scroll and geometry bookkeeping belong behind those operations. Resizable stacks and panels need to declare a feasible allocation, a handle and a preferred size change. The current protocol supplies the engine's `StackResizeAllocation` to the layout and carries the same allocation through capture and paint. Full Menu and PanelTab additionally use scoped actions and focus delegation. Their constituent controls and decoration are exercised by the relocation fixture, while their full composition is exercised by the integrated suite. [Container descriptors](../Sources/TerminalUICore/ElementContainer.swift), [Layout contracts](../Sources/TerminalUICore/ElementLayout.swift), [Outline](../Sources/TerminalUICore/Widgets/Outline.swift)

### Scene boundaries under review

| Option | Consequences |
| --- | --- |
| Keep the current targets and narrow scene access | The implemented step removes direct shared writes while preserving in-place traversal and input-only refresh. A borrow still exposes `LayoutNode`. Layout owns allocation algorithms and rendering owns publication. These remain meaningful responsibilities even though their current target boundary is only partly encapsulated. |
| Redistribute live scene queries and writes | Moving placement ownership of translated clips, hit traversal and admission together could give Interaction only synchronous queries and targets. Layout strategies can stay pure. A query design needs to preserve capture validation against the live node identity, modal and overlap order, and clipped admission. Test its cost before adding a separate scene projection or targeting index. |
| Consolidate the scene-specific targets | If hit traversal, painting and layout retention still require the same node storage after the query boundary is defined, making them internal responsibilities of a single target would remove a broad package interface. This increases the amount of engine code in one compilation unit and changes internal imports and test dependencies. The independent `ElementLayout`, terminal I/O, input decoder and component runtime contracts provide reasons to keep those responsibilities separate. |

Two decisions warrant independent review before broader changes.

1. Decide whether borrowed hit traversal and resize source identity justify continued target boundaries. Compare a narrow synchronous query seam with consolidation. Include overlap, modal scope, provisional focus, reveal, input-only refresh and resize rollback in either comparison.
2. Validate generalisation of the provisional surface against selections, a collection with stable item hits and a container with layout-linked capture. Decide where to apply scoped actions and decoration behaviour before committing to a public extension API.

### Public boundary and review questions

The provisional contract establishes typed state, measurement and placement, clipped drawing, local hit data, scoped editor actions and viewport operations. Container decoration, layer and focus-scope declarations still need a narrow vocabulary. The independent editor uses resolved style, focus and local bounds, while the package paint context still exposes the complete element to other internal surfaces and decorations.

Keep layout nodes, the state-store dictionary, render caches, borrowed geometry ownership, encoder and clipboard transport inside the engine. The open design questions are how to represent a revealable virtual target with stable identity, whether zero-size admissions should opt in to focus, how to publish focus only after placement when hosts can observe it, and how to compose capture effects with parent layout decisions without exposing mutable allocation internals. Viewport composition and large collection cost still matter when evaluating any answer.

| Acceptance criterion | Current evidence |
| --- | --- |
| Expressive completeness | Both editors use the same generic retained operations as the built-in factory. Selection across selectable elements and layout-linked capture still use the internal contracts. |
| Component independence | The standalone editor has the same state, focus, text layout, direct drawing and incremental viewport mechanisms. Its source compiles with only ordinary engine imports and the fixture separately verifies declarative integration. |
| Modular encapsulation | Geometry publication and resize invalidation have an owner. Routing observes retained geometry and requests changes. The raw borrow and the shape of package container descriptors still couple their consumers. |
| Conceptual economy | Removing capture flags eliminates a second copy of gesture lifetime. The scene keeps its original node and canvas storage. A provisional adapter adds one boundary for typed state and drawing while the other built-ins continue using the internal path. |

Five interleaved optimized Linux runs with Swift 6.3.3 compared the previous encapsulation worktree with this change. Each run timed 90 events per workload after ten warm-ups. Median per-event time in milliseconds was 1.052 → 1.024 for resize, 1.612 → 1.653 for focus and reveal, 0.317 → 0.306 for viewport wheel input, 0.860 → 0.852 for selection with wheel scrolling, 0.0432 → 0.0438 for selection alone, 0.553 → 0.552 for editor wheel input, and 0.670 → 0.667 for editor caret navigation. Reconciliation, measurement, paint and frame counts matched on all seven paths. The measurements cover engine dispatch and frame composition in memory.

Terminal session ownership is process-wide because terminal attributes and signal handlers are shared resources.

## Application testing

Use `ApplicationHarness` to render a view, send input and inspect focus without acquiring a terminal. For example, this checks that editing a bound field updates another view:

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

The harness also accepts `TerminalEvent` for mouse input. Its context provides focus and reveal operations; `transaction` batches updates, and `unmount` releases the mounted screen. Metrics are available when diagnosing update behaviour.

## Repository checks

Run commands from the repository root with Swift 6.3. The PTY scripts require Linux and Python 3.

```sh
swift build -j 4
swift test -j 4
```

Check the public API from an external Swift package, including macro expansion and module boundaries:

```sh
bash Scripts/test-terminalui-components-consumer.sh
```

After building, exercise keyboard and mouse input, resizing and terminal restoration:

```sh
python3 Scripts/test-terminalui-components-pty.py
python3 Scripts/test-terminalui-layout-pty.py
python3 Scripts/test-terminalui-layout-pty.py --no-mouse
python3 Scripts/test-terminalui-pty.py
python3 Scripts/test-terminalui-engine-pty.py
```

The repository-browser checks use temporary Git repositories and verify that browsing preserves their working files, index and branch. Private interaction probes live under `Tests/Fixtures`; runnable examples live under `Examples`.

PTY checks cover the host on Linux. Validate Unicode display, modified key reporting and terminal cleanup in the target emulator or multiplexer when changing those behaviours.

The latency test measures input dispatch, painting, frame encoding and a memory sink for a retained document with and without its scrollbar. The highlighted document benchmark measures scrolling and repainting in memory. Run both at the baseline and the candidate revision with the same build settings.

```sh
swift test -j 4 --filter TerminalHostLatencyTests
swift run HighlightedScrollDemo --benchmark
```
