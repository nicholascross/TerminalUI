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

The declarative and engine APIs share implementation targets without depending on each other. The bridge depends on both. Public entry points expose curated types. Engine-only consumers have no dependency on the component macros.

| Implementation target | Responsibility |
| --- | --- |
| `TerminalUICore` | Element, surface, layout and drawing contracts, shared text layout, and built-in element implementations. |
| `TerminalUIInput` | Keyboard, paste and mouse decoding. |
| `TerminalUILayoutEngine` | Retained node storage, measurement, child allocation and geometry publication operations. |
| `TerminalUIInteraction` | Keyboard and pointer policy, focus, viewport requests, control state and gesture lifetime. |
| `TerminalUIRendering` | Live scene ownership, spatial input queries, damage, composition, retained frames and terminal encoding. |
| `TerminalUIRuntime` | Hosting, update wakeups and terminal lifecycle. |
| `TerminalUIComponentRuntime` | View identity, state, dependencies and scheduling. |
| `TerminalUIComponentMacros` / `TerminalUIComponentMacroSupport` | Application and component macro expansion. |
| `CTerminalSupport` | Native terminal waiting and signal support. |

[Package.swift](../Package.swift) defines the dependency graph.

## Runtime responsibilities

View composition retains structural identity through conditionals and keyed collections. The component runtime stores local state, records dependencies and schedules affected views. Resolved elements carry revision boundaries so unchanged subtrees can be reused. The terminal host and the raw engine consume resolved element declarations.

### Scene ownership and input

`FrameRenderer` owns the retained root, current input publication, damage and retained canvas. Layout computes and caches child assignments in content coordinates and tracks participation. Rendering resolves viewport translation, the effective clip, paint order, and the visible strokes and selectable cells. Composition and input consume the same resolved assignments. The encoder owns a separate, committed output baseline. [Frame renderer](../Sources/TerminalUIRendering/FrameRenderer.swift), [Child assignments](../Sources/TerminalUILayoutEngine/ChildLayout.swift)

`TerminalUIInteraction` depends on Core. Rendering depends on Layout and Interaction. The `PointerScene` boundary supplies three event queries for primary press, release and wheel. Rendering walks the current tree synchronously and resolves the input recipient, applicable scope and any selection or resize relationship. The wheel query gives surfaces and viewports an opportunity to handle input from innermost to outermost in the same traversal. Interaction owns routing policy and the lifetime of presses and captures. The scene keeps the paths, node identities, hit order, resize allocation and selectable-cell map. A returned recipient contains local event data and a damage operation. A session receives only the operations relevant to its source, owner or resize relationship. Queries on a retired publication reject input. [Pointer queries](../Sources/TerminalUIInteraction/PointerScene.swift), [Spatial resolution](../Sources/TerminalUIRendering/FramePointerScene.swift), [Pointer routing](../Sources/TerminalUIInteraction/PointerRouter.swift)

Matched release compares the live owner occurrence, active modal scope and local item ID. Compatible declaration rebuilds can keep an occurrence. Moving a raw button into a replacement slot creates a different occurrence, even when it reuses the same control ID. Within one compatible owner, a surface defines the meaning of a local item ID. It must give distinct items distinct identities. A continuous session can deliver local input after the pointer leaves its initiating region, and can ask for ticks, wheel events, a placement notification or an enclosing viewport step. A new press, key, terminal size change, host handoff, or invalid owner or scope can end it. Surface and resize capture consume Escape. Text selection clears on keyboard input and allows Escape to continue through key routing. [Interaction lifetime](../Sources/TerminalUIInteraction/PointerRouter.swift), [Occurrence retention](../Sources/TerminalUILayoutEngine/LayoutNode.swift)

Text selection keeps a logical range within one source. A leaf supplies a readable source and annotates the text it draws with UTF-8 ranges. The compositor keeps source associations only for visible cells. Selection can follow a compatible source through rewrapping, restyling and identified moves, and uses the current viewport for edge scrolling. The host owns clipboard delivery. A resize begins at a child’s declared handle. The allocating layout provides a feasible one-axis relationship. The scene validates it through movement and applies the live allocation or rolls it back. Release records a changed preference and the host delivers the commit. [Selectable source](../Sources/TerminalUICore/Text/SelectableTextSource.swift), [Drawing and source annotation](../Sources/TerminalUICore/RetainedSurface.swift), [Resize negotiation](../Sources/TerminalUICore/ElementLayout.swift)

### Shared component contracts

`RetainedSurface` is the single leaf authoring contract for the editor, text, button, divider, list, table and independently implemented leaves. Measurement consumes the declaration, width and typed state. Placement receives the assigned content size and viewport intent, and supplies a local draw plan and optional typed input geometry. The engine retains only the input needed after paint. The author can resolve a local hit from that data, keep typed control state, and request capture or changes to paint, measurement or viewport. The installation code erases typed state and placement for heterogeneous storage. It does not introduce a second author protocol. An equal measurement key can retain intrinsic work through a rebuild. A paragraph’s reusable wrapping refers weakly to the engine’s budgeted text cache. `CustomWidget` lowers into the same lifecycle through a compatibility surface, preserving its writable local canvas and conservative input responses. [Leaf contract](../Sources/TerminalUICore/RetainedSurface.swift), [Legacy compatibility](../Sources/TerminalUICore/LegacyWidgetSurface.swift), [Text wrapping](../Sources/TerminalUICore/Text/SurfaceTextLayout.swift)

Child hosts arrange real elements through `ElementLayout`, synchronous subview measurements, and ordered assignments. Raw stacks retain width-based child sizing. Negotiated layouts accept offers on both axes. A `ContainerDecoration` uses local drawing behind or after the children. Outline draws its title behind the child header and joins visible horizontal strokes in the foreground. A focus delegate can represent a child group and receive fallback keys. Viewports, layer fitting, input scope, and resize negotiation build on child relationships. They leave ownership of each child’s state and input with that child. [Layout contract](../Sources/TerminalUICore/ElementLayout.swift), [Local decoration](../Sources/TerminalUICore/ContainerDecoration.swift), [Outline](../Sources/TerminalUICore/Widgets/Outline.swift)

### Participation and reveal

A hidden declaration is excluded by the author. An omitted or zero-content-sized branch is excluded by its current allocation, including for focus, shortcuts and modal authority. A positive-sized participating branch may be clipped and still be eligible for focus and reveal. Participation preserves declaration slots and order. Overlapping pointer targets use composition order. Nested viewports resolve reveal from the inside out and respect manual scrolling.

Child allocations retain a spatial query in content coordinates. A placement whose edges are ordered along one axis can use binary search, and larger unordered placements use a packed bounds tree. Painting queries the effective clip in composition order. Pointer input queries the same allocation in reverse order using its published terminal origin. When a branch leaves the clip, the renderer retires geometry only for branches that previously published it. Reveal and active pointer paths can still request geometry outside the clip. [Placement index](../Sources/TerminalUILayoutEngine/PlacementIndex.swift), [Geometry publication](../Sources/TerminalUILayoutEngine/LayoutNode.swift)

When dimensions are known, layout resolves the assignments needed for participation before focus publication or input. It reuses valid plans and resolves clipped branches without drawing them. A focus request before dimensions exist may succeed provisionally. The host waits for a sized, current presentation before notifying focus observers. `ApplicationHarness` uses its default 80 × 24 allocation for focus before the first explicit preview. A collapsed compact dialog message loses its viewport focus while its visible actions remain eligible. The regression tests cover fresh and resized zero-sized branches, omission of a modal, and focus publication after a provisional request. [Participation resolution](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [Host presentation](../Sources/TerminalUIRuntime/TerminalHost.swift), [Foundational contract tests](../Tests/TerminalUITests/FoundationalContractsTests.swift)

### Incremental resolution and output

`UIEventResult` remains the host-facing choice between repaint and rebuilding or delivering an action. Surface effects also describe measurement invalidation, a viewport request or the start of capture. Interaction returns the event result together with any scene effects. A capture can request remeasurement and an enclosing scroll in the same callback. The renderer retains both damage targets and recomposes at a common ancestor when needed.

A local input refresh can replace a leaf’s hit plan at unchanged bounds without painting an intermediate frame. It reuses that plan for the next composition. Selectable-cell visibility depends on composition, so selection-enabled engines use the composed path. Allocation-dependent damage preserves the previous assignments for comparison while navigation resolves the new ones. The renderer promotes paint to the first ancestor with changed assignments and accounts for overlap, viewports and decoration. Stable subtrees retain their measurements and placement.

Placement feedback runs once per repaint. A correction settles the feedback and validates the new capture owner. If correction invalidates the session and cancellation changes placement again, a final pass applies the rollback after termination. That pass cannot deliver another capture notification. The regression test uses capture feedback that causes a layout to omit the owner, then verifies that cancellation restores the original frame. [Engine effects and repaint](../Sources/TerminalUIRendering/UIEngine.swift), [Damage and input-only refresh](../Sources/TerminalUIRendering/FrameRenderer.swift), [Capture correction regression](../Tests/TerminalUITests/FoundationalContractsTests.swift)

Within one decoded input batch, the next pointer report sees earlier changes. A wheel report followed by a press can therefore target the newly visible item while output remains pending. `TerminalHost` awaits each immutable frame write, and the encoder advances its baseline after a successful write. Application updates can remain pending during that await. Terminal session ownership is process-wide because terminal attributes and signal handlers are shared resources. [Host dispatch](../Sources/TerminalUIRuntime/TerminalHost.swift), [Frame writer](../Sources/TerminalUIRuntime/TerminalFrameWriter.swift)

## Component externalisation

The extension interface is provisional. The ordinary SwiftPM fixtures compile copies of current component source during the test, with no package access to TerminalUI. The editor fixture compares styled grids, actions, focus and render-work counts and checks scoped submit and batched caret placement. The composition fixture copies Outline, the tab strip, List, Text, and Divider. It hosts them together with ordinary layouts and viewport and modal composition. The Linux PTY drives tab switching, matched release through a list rebuild, modal invalidation, scrolling, source copy and a committed resize. The package-access relocation probe adds broader implementation and work-count comparisons. Its access level differs from the two ordinary consumer fixtures. [External checks](../Scripts/test-terminalui-api.py), [Composition fixture](../Tests/Fixtures/IndependentCompositionConsumer/Main.swift)

| Element or relationship | Available authoring operations and remaining qualifications |
| --- | --- |
| Text, Paragraph, StatusBar and Progress | Width and wrapping, local styles, and selectable source annotations are available. StatusBar and Progress are text compositions. The convenience `wrapping` modifier still recognises the built-in text declaration. An independent text leaf owns its own wrapping policy. |
| Button, List, MultiSelectList and Table | The shared leaf contract provides typed state, item targeting and matched release, viewport intent, and local paint. The ordinary consumer exercises List. Work-count parity for Table and Button comes from the package probe. Collection rows are local items; independently mounted virtual children remain outside the contract. |
| TextField and TextEditor | Both modes use the shared contract in production and the separate package. Editable selection belongs to the editor’s caret policy. Host selection operates on annotated read-only source ranges. |
| Divider, Panel and PanelTab | Shared local strokes, background and foreground decoration, focus delegation, and a declared resize handle support a tabbed outline in the ordinary consumer. Built-in Outline retains private raw-stack sizing and slot compatibility. The independent case uses negotiated layout with visible header and body. The declarative binding and shortcut-registration conveniences remain separate. |
| Row, Column and Stack | Public layouts negotiate child geometry. An independent layout can choose a baseline from read-only resize requests and resolve it with the shared one-axis solver. It can also reuse the stack policy. The solver keeps preview and rollback state private. Different live movement laws are outside this contract, and raw stack compatibility still uses internal sizing traits. |
| ScrollView and scrollbar | Public composition supplies a real-child viewport, follow-end and an optional gutter. Independently declaring a viewport or gutter for an arbitrary child host still uses package operations. Leaf viewports can interpret their offset in rows or items. |
| SegmentedPicker, Tabs, MenuBar and Menu | A copied tab strip uses the legacy compatibility surface. General scoped action availability and parts of focused hints, activation observers and Menu wiring remain package-level. |
| Overlay, Dialog and ChoiceDialog | Public composition supplies layer order, dialog scope and focus restoration. Independently providing arbitrary layer fitting or backdrop policies, or authoring a new modal container descriptor, still requires package access. |
| Spacer, Banner, ShortcutBar and typed builders | Existing composition covers Banner and the typed builders. Spacer’s raw cross-axis hint and some ShortcutBar hint projection and primitive lowering still use package metadata. |

### Boundary assessment

| Boundary | Evidence and remaining tension |
| --- | --- |
| Layout → Rendering | Child assignments and participation are deliberate layout outputs. The targets still share retained-node operations for measurement, geometry publication and incremental damage. Moving routing out of that representation did not require changing the latter seam. |
| Rendering → Interaction | A synchronous event query plus capability-specific session operations replaces the raw layout borrow. Rendering owns the published scene and queries the index retained with each allocation. Resize previews and source visibility remain close to the allocation and composition that validate them. Keyboard policy still consumes a projected declaration tree. |
| Core → component and engine clients | One leaf contract covers built-ins and independent implementations. Local drawing carries source spans and strokes without exposing composed-cell metadata. The surface result and its effect operations, and the limits of one-axis resize negotiation, need more composition evidence before stabilisation. |
| Runtime → Rendering and Input | The host consumes resolved events, frames, focus and reveal. It owns terminal lifecycle and output delivery. The decoder can evolve independently of the retained scene. |
| ComponentRuntime → declarative adapter and Bridge | Mount state, revisions and dependencies are independent of the scene. The erased descriptor’s mount-context cast and Bridge’s insertion into the composition path remain implementation dependencies. |

Within the supported domain, independent authoring can now combine the verified leaf and child-host capabilities without changing the engine. The wider external model still lacks complete parity for custom modal and viewport declarations, scoped actions, and resize laws outside the shared solver. A raw replacement that keeps the same control type, address, slot and variant is considered a compatible declaration. A component must choose a distinct identity when its semantics change. Large lists can still visit all row layouts while placing the visible subset. These limits matter when judging expressive completeness and independently evolving responsibilities.

### Comparative work and latency

Seven alternating process pairs compared HEAD `5202b8f` with the convergence changes on optimized Linux builds using Swift 6.3.3. Each run used ten warm-ups and 90 measured steps per workload at 84 × 24 cells. Timings are the median of each run’s median, in milliseconds per step. The probe covers engine dispatch and in-memory composition. Reconciliation, measurement, paint and frame counts matched in every pair. The Linux PTY tests separately cover terminal delivery and restoration.

| Workload | Baseline ms | Convergence ms |
| --- | ---: | ---: |
| Viewport wheel | 0.6859 | 0.6570 |
| Styled paragraph scroll | 0.3468 | 0.3293 |
| Selection drag with wheel | 0.8457 | 0.8497 |
| Focus and reveal | 0.5076 | 0.5079 |
| Resize preview and cancellation | 1.0809 | 1.0166 |
| Editor wheel | 0.1910 | 0.1829 |
| Editor caret navigation | 0.2123 | 0.2057 |
| List wheel, press and release | 2.0457 | 2.0069 |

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
