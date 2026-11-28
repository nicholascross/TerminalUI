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
| `TerminalUILayoutEngine` | Retained layout nodes, measurement, allocation and geometry. |
| `TerminalUIInteraction` | Keyboard and pointer routing, focus, retained interaction state and capture. |
| `TerminalUIRendering` | Painting, retained frames and terminal encoding. |
| `TerminalUIRuntime` | Hosting, update wakeups and terminal lifecycle. |
| `TerminalUIComponentRuntime` | View identity, state, dependencies and scheduling. |
| `TerminalUIComponentMacros` / `TerminalUIComponentMacroSupport` | Application and component macro expansion. |
| `CTerminalSupport` | Native terminal waiting and signal support. |

[Package.swift](../Package.swift) defines the dependency graph.

## Runtime responsibilities

View composition retains structural identity through conditionals and keyed collections. The component runtime stores local state, records dependencies and schedules affected views. Resolved elements carry revision boundaries so unchanged subtrees can be reused.

`UIEngine` coordinates rendering and interaction. `FrameRenderer` retains the layout tree and canvas and schedules full, subtree and selection repaints. `KeyboardRouter` and `PointerRouter` dispatch input through shared focus and state services. Pointer routing borrows current placement and hit regions for a single event.

A surface measures itself and resolves a plan for its assigned rectangle. The plan draws into the current canvas and can publish compact input geometry and a resolved viewport. The component owns its algorithms and can retain private state under a scoped identity, share per-engine resources, and reuse measurements through a component-supplied key. A weak per-node reference can reuse a cache entry without keeping it alive after eviction. Each surface can request a targeted repaint or emit an action that rebuilds the view.

Containers host real children. Layout strategies measure them through `LayoutSubview` and assign `LayoutPlacement` rectangles. Raw stacks choose width-based child sizing and keep their allocation order. Negotiated layouts accept a proposal on both axes. Resolved assignments stay in content coordinates. Painting, reveal and input use the same assignments with the appropriate clip and viewport translation. An ordered, disjoint layout can use declared child order for hit testing and repaint. Other layouts can omit or reorder children and recompose when a damaged child overlaps another placement.

Viewports, decoration passes, layer fitting and effects, input scope and focus delegation are independent of the child layout. A viewport translates and clips descendant placement, and reveal resolves nested offsets from the inside out. A decoration can draw before and after children and can opt into repainting as a unit. An outline uses the second pass to join horizontal strokes drawn by its children. Overlay composition carries stroke and source maps with visible cells. Resize requests attach a hit region and optional marker to a child. The parent layout supplies the feasible allocation used during capture.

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

The table assesses implementation through the current package contracts. An independently distributed Swift package can use public composition, `ElementLayout` and `CustomWidget`. The package-only operations below remain inaccessible to it.

| Element | Implementation through shared contracts | Remaining barrier or qualification |
| --- | --- | --- |
| Text and plain or styled Paragraph | Surface measurement, wrapped text cache, drawing and selectable byte sources. Relocated styled Paragraph runs through selection, scrolling and copy. | The public wrapping modifier names `TextSurface` in the factory layer. A surface can own the same wrapping policy. The resolved drawing and selectable source contracts are package-only. |
| StatusBar and Progress | Compositions of text with a role or formatted percentage. | Public composition can implement these elements. An independently implemented text surface has the Text access restrictions. |
| Button | Surface sizing, drawing, focus and matching release with stable identity. Relocated Button executes key and pointer activation. | Invocation of declarative activation observers additionally uses scoped action metadata. The public widget path has different paint and rebuild characteristics. |
| Divider | Surface drawing with shared horizontal stroke metadata. Relocated Divider composes with the relocated outline. | Stroke recording and queries needed for outline joins are package-only. |
| Spacer | Empty drawing, fill sizing and the stack's cross-axis spacer hint. | `isSpacer` remains explicit in layout semantics. Public composition can reuse Spacer. Constructing an equivalent raw hint uses package access. |
| TextField and TextEditor | The same editor surface uses retained caret state, bounded coordinates, sizing, local input and resolved viewport. Relocated TextField executes editing. | Multiline caret, paste and wheel behaviour run in the built-in tests. The relocated probe exercises the shared editor source in single-line mode. |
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
6. **Independent Swift package.** The public consumer compiles and executes a separately implemented widget and layout through SwiftPM. Its negative compile fixtures confirm the retained surface contract is still package-only. Ordinary declarative composition, engine-only hosting, bridges and macros have separate public consumer checks.

On Linux with Swift 6.3.3, five optimized runs against `3e23d55` measured 90 events each per workload. Median time per event was 1.022 → 1.016 ms for resize, 1.862 → 1.608 ms for focus and reveal, 0.320 → 0.302 ms for viewport wheel input, 0.905 → 0.847 ms for selection with wheel scrolling, and 0.0414 → 0.0431 ms for selection without scrolling. Resize painted 708 nodes across the run, down from 808, with the same measurement and frame counts. The selection-only timing increased by about 2 microseconds. The retained host scroll test at debug settings went from 4.28 → 3.28 ms without a scrollbar and 4.34 → 3.32 ms with one. These measurements exclude terminal I/O.

The engine recognises input scopes, viewport state, layer composition, stroke and selectable-source metadata, and the resize allocation contract. These services require coordinated behaviour across boundaries. The host has a dedicated clipboard delivery path. Resizing still stores the preferred size in a dedicated state field and emits a main-actor commit callback. These paths serve shared operations and can run with a separately implemented layout and decoration. Custom widget offscreen drawing and conservative rebuilds are a compatibility execution path. Surface capture is available now. Container-owned gesture initiation and arbitrary allocation policy driven by retained gesture state still need a stable contract.

### Public boundary and review questions

The eventual extension boundary needs an element construction operation, scoped identity and action routing, measured and placed surface contracts, clipped drawing and hit geometry, typed retained state and invalidation, capture and viewport operations, and child placement with explicit navigation participation. Container decoration, layer and focus-scope declarations need a narrow vocabulary as well. The current paint context exposes the entire element. A public drawing context should expose the resolved style, focus, alignment, bounds and relevant metadata together with drawing operations.

Keep layout nodes, the state-store dictionary, render caches, borrowed geometry ownership, encoder and clipboard transport inside the engine. The open design questions are how to represent a revealable virtual target with stable identity, whether zero-size admissions should opt in to focus, how to publish focus only after placement when hosts can observe it, and how to compose capture effects with parent layout decisions without exposing mutable allocation internals. Viewport composition and large collection cost still matter when evaluating any answer.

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
