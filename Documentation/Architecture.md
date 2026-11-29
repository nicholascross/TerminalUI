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

View composition retains structural identity through conditionals and keyed collections. Identity owns the mount, state cells and scoped action addresses. Observed state, terminal size, focus values and shortcut hints invalidate the bodies that read them. At resolution the runtime follows the ancestry of dirty mounts and visits the affected children in declaration order. The host and raw engine consume the resulting element declarations.

An `EquatableTerminalView` can retain its resolved body when a parent supplies equivalent inputs. The comparison covers body inputs and the behavior of captured callbacks and bindings. Mounted dependency reads and independently dirty descendants still resolve through their existing subscriptions. A new envelope can change sizing, styling or focus observers while leaving the resolved content revision intact. The engine reconciles that envelope and can skip its body. Ordinary views are evaluated with fresh inputs on parent reevaluation. Deferred transforms are opaque and require reevaluation, as does an explicit root invalidation. [Component authoring contract](../Sources/TerminalUI/TerminalView.swift), [Mounted resolution](../Sources/TerminalUIComponentRuntime/ComponentRuntime.swift)

### Scene ownership and input

`FrameRenderer` owns the retained root, current input publication, damage and retained canvas. Layout computes and caches child assignments in content coordinates and tracks participation. Rendering resolves viewport translation, the effective clip, paint order, and the visible strokes and selectable cells. Composition and input consume the same resolved assignments. The encoder owns a separate, committed output baseline. [Frame renderer](../Sources/TerminalUIRendering/FrameRenderer.swift), [Child assignments](../Sources/TerminalUILayoutEngine/ChildLayout.swift)

`TerminalUIInteraction` depends on Core. Rendering depends on Layout and Interaction. The `PointerScene` boundary supplies three event queries for primary press, release and wheel. Rendering walks the current tree synchronously and resolves the input recipient, applicable scope and any selection or resize relationship. The wheel query gives surfaces and viewports an opportunity to handle input from innermost to outermost in the same traversal. Interaction owns routing policy and the lifetime of presses and captures. The scene keeps the paths, node identities, hit order, resize allocation and selectable-cell map. A returned recipient contains local event data and a damage operation. A session receives only the operations relevant to its source, owner or resize relationship. Queries on a retired publication reject input. [Pointer queries](../Sources/TerminalUIInteraction/PointerScene.swift), [Spatial resolution](../Sources/TerminalUIRendering/FramePointerScene.swift), [Pointer routing](../Sources/TerminalUIInteraction/PointerRouter.swift)

Matched release compares the live owner occurrence, active modal scope and local item ID. Compatible declaration rebuilds can keep an occurrence. Moving a raw button into a replacement slot creates a different occurrence, even when it reuses the same control ID. Within one compatible owner, a surface defines the meaning of a local item ID. It must give distinct items distinct identities. A continuous session can deliver local input after the pointer leaves its initiating region, and can ask for ticks, wheel events, a placement notification or an enclosing viewport step. A new press, key, terminal size change, host handoff, or invalid owner or scope can end it. Surface and resize capture consume Escape. Text selection clears on keyboard input and allows Escape to continue through key routing. [Interaction lifetime](../Sources/TerminalUIInteraction/PointerRouter.swift), [Occurrence retention](../Sources/TerminalUILayoutEngine/LayoutNode.swift)

Text selection keeps a logical range within one source. A leaf supplies a readable source and annotates the text it draws with UTF-8 ranges. The compositor keeps source associations only for visible cells. Selection can follow a compatible source through rewrapping, restyling and identified moves, and uses the current viewport for edge scrolling. The host owns clipboard delivery. A resize begins at a child’s declared handle. The allocating layout provides a feasible one-axis relationship. The scene validates it through movement and applies the live allocation or rolls it back. Release records a changed preference and the host delivers the commit. [Selectable source](../Sources/TerminalUICore/Text/SelectableTextSource.swift), [Drawing and source annotation](../Sources/TerminalUICore/RetainedSurface.swift), [Resize negotiation](../Sources/TerminalUICore/ElementLayout.swift)

### Shared component contracts

`RetainedSurface` is the single leaf authoring contract for the editor, text, button, divider, list, table and independently implemented leaves. Measurement consumes the declaration, width and typed state. Placement receives the assigned content size and viewport intent, and supplies a local draw plan and optional typed input geometry. The engine retains only the input needed after paint. The author can resolve a local hit from that data, keep typed control state, and request capture or changes to paint, measurement or viewport. The installation code erases typed state and placement for heterogeneous storage. It does not introduce a second author protocol. An equal measurement key can retain intrinsic work through a rebuild. A paragraph’s reusable wrapping refers weakly to the engine’s budgeted text cache. `CustomWidget` lowers into the same lifecycle through a compatibility surface, preserving its writable local canvas and conservative input responses. [Leaf contract](../Sources/TerminalUICore/RetainedSurface.swift), [Legacy compatibility](../Sources/TerminalUICore/LegacyWidgetSurface.swift), [Text wrapping](../Sources/TerminalUICore/Text/SurfaceTextLayout.swift)

Child hosts arrange real elements through `ElementLayout`, synchronous subview measurements, and ordered assignments. Raw stacks retain width-based child sizing. Negotiated layouts accept offers on both axes. A `ContainerDecoration` uses local drawing behind or after the children. Outline draws its title behind the child header and joins visible horizontal strokes in the foreground. A focus delegate can represent a child group and receive fallback keys. Viewports, layer fitting, input scope, and resize negotiation build on child relationships. They leave ownership of each child’s state and input with that child. [Layout contract](../Sources/TerminalUICore/ElementLayout.swift), [Local decoration](../Sources/TerminalUICore/ContainerDecoration.swift), [Outline](../Sources/TerminalUICore/Widgets/Outline.swift)

Layouts can supply separate equality keys for measurement and placement. A measurement key covers intrinsic sizing and preferences for equivalent subview inputs. A placement key covers allocation policy for equivalent subviews and bounds. A missing key makes that operation conservative when the declaration is replaced. Stack spacing affects both operations, and cross-axis alignment affects placement. Decorations can promise equivalent drawing for an equal paint key. [Layout contract](../Sources/TerminalUICore/ElementLayout.swift), [Decoration contract](../Sources/TerminalUICore/ContainerDecoration.swift)

### Participation and reveal

A hidden declaration is excluded by the author. An omitted or zero-content-sized branch is excluded by its current allocation, including for focus, shortcuts and modal authority. A positive-sized participating branch may be clipped and still be eligible for focus and reveal. Participation preserves declaration slots and order. Overlapping pointer targets use composition order. Nested viewports resolve reveal from the inside out and respect manual scrolling.

Child allocations retain a spatial query in content coordinates. A placement whose edges are ordered along one axis can use binary search, and larger unordered placements use a packed bounds tree. Painting queries the effective clip in composition order. Pointer input queries the same allocation in reverse order using its published terminal origin. When a branch leaves the clip, the renderer retires geometry only for branches that previously published it. Reveal and active pointer paths can still request geometry outside the clip. [Placement index](../Sources/TerminalUILayoutEngine/PlacementIndex.swift), [Geometry publication](../Sources/TerminalUILayoutEngine/LayoutNode.swift)

When dimensions are known, layout resolves the assignments needed for participation before focus publication or input. It reuses valid plans and resolves clipped branches without drawing them. A focus request before dimensions exist may succeed provisionally. The host waits for a sized, current presentation before notifying focus observers. `ApplicationHarness` uses its default 80 × 24 allocation for focus before the first explicit preview. A collapsed compact dialog message loses its viewport focus while its visible actions remain eligible. The regression tests cover fresh and resized zero-sized branches, omission of a modal, and focus publication after a provisional request. [Participation resolution](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [Host presentation](../Sources/TerminalUIRuntime/TerminalHost.swift), [Foundational contract tests](../Tests/TerminalUITests/FoundationalContractsTests.swift)

Declarations retain sparse child slots for logical queries, reveal, selection, state retention and mounted boundaries. Focus, modal and shortcut queries walk the relevant declaration branches in their original order. The renderer projects allocation omissions onto the installed declaration and reuses that projection while it remains current. Declaration slots preserve delegation and topmost input policy. Reveal follows the matching branches and resolves the actual viewport assignments along the way. Mounted typed focus and observer queries also skip components without focus registrations in their subtrees. [Declaration roles](../Sources/TerminalUICore/Element+Structure.swift), [Navigation queries](../Sources/TerminalUIInteraction/ElementTree.swift), [Reveal traversal](../Sources/TerminalUIRendering/FramePlacement.swift)

### Incremental resolution and output

`UIEventResult` remains the host-facing choice between repaint and rebuilding or delivering an action. Surface effects also describe measurement invalidation, a viewport request or the start of capture. Interaction returns the event result together with any scene effects. A capture can request remeasurement and an enclosing scroll in the same callback. The renderer retains both damage targets and recomposes at a common ancestor when needed.

Intrinsic results are retained by width or the full two-axis proposal. Reconciliation clears these results when sizing inputs change. Explicit fixed outer dimensions can stop descendant sizing changes at a boundary. A fill host forwards its own local bounds to the first child, and an overlay measures its base for intrinsic size and consults its top layer for fitting when required. A viewport can use a fully bounded external proposal directly while resolving its content extent separately. Custom policies can consult any subview, so a possibly changed sizing input can still require recomputing a custom ancestor’s aggregate result. Unaffected subviews retain their intrinsic results, and a retained aggregate skips the child queries entirely. [Reconciliation](../Sources/TerminalUILayoutEngine/LayoutNode.swift), [Negotiated measurement](../Sources/TerminalUILayoutEngine/NegotiatedMeasurement.swift)

Local assignments are retained at their resolved content size. A parent can reconsider its allocations and leave a child’s local plan valid when the child receives the same size. Rebuilding a plan with identical child occurrences and local rectangles also retains its spatial index. The renderer compares the current assignments with the previous input publication to find where old cells or geometry can be affected. It promotes damage for overlap, viewports and shared decoration. A moved branch uses its existing internal assignments under the new origin and clip, and publishes its hit geometry in terminal coordinates. [Child allocations](../Sources/TerminalUILayoutEngine/ChildLayout.swift), [Scene damage](../Sources/TerminalUIRendering/FrameRenderer.swift)

The host publishes focus changes before drawing. Declarative focus reads invalidate their subscribers. Raw applications can call `host.invalidate()` from `focusDidChange(_:)` when their declarations depend on focus. The host resolves that request before the next event or frame. The renderer damages the old and new visible controls, their affected decorations and any viewports needed for reveal. Installed-tree navigation uses the published participation data. A shortcut that leaves focus and declarations unchanged can reuse the composed frame. A local input refresh can replace a leaf’s hit plan at unchanged bounds and reuse that plan for the next composition. Selectable-cell visibility comes from composition, so selection-enabled engines use the composed path. [Input dispatch](../Sources/TerminalUIRendering/UIEngine.swift), [Host dispatch](../Sources/TerminalUIRuntime/TerminalHost.swift)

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

### RepositoryDemo incremental update workload

An optimized Linux probe compared `4f50962` with the incremental implementation using Swift 6.3.3. It loaded a small Git fixture, supplied generated lines at the model’s output boundary, and kept the existing column of Text declarations. The probe drove real input and focus paths at 120 × 40, checked the resulting focus and visible rows, and sampled a separate width-change workload alternating between 104 and 120 columns. It measured the first preview outside repository loading and used in-memory preview for every operation. Times are the median of three process medians with seven first previews per run or six warm-ups and 24 measured interactions per operation.

| Operation, baseline → incremental (ms) | 100 | 1,000 | 4,000 | 16,000 |
| --- | ---: | ---: | ---: | ---: |
| First preview | 8.011 → 7.129 | 43.580 → 32.600 | 171.337 → 121.531 | 747.969 → 515.694 |
| Keyboard pane switch | 4.224 → 2.547 | 17.730 → 2.581 | 67.474 → 2.564 | 349.070 → 2.599 |
| Mouse pane switch | 4.956 → 2.216 | 17.154 → 2.289 | 62.531 → 2.219 | 308.080 → 2.269 |
| Programmatic pane switch | 3.991 → 2.379 | 16.964 → 2.413 | 64.276 → 2.402 | 310.355 → 2.407 |
| Same-pane shortcut | 1.679 → 0.538 | 2.781 → 0.526 | 6.476 → 0.525 | 38.333 → 0.522 |
| Wheel scroll | 0.808 → 0.814 | 0.791 → 0.745 | 0.809 → 0.748 | 0.856 → 0.771 |
| Width change | 3.727 → 2.529 | 16.225 → 3.434 | 62.362 → 6.890 | 299.613 → 28.620 |

The baseline reevaluated the inspector when the browser read a new focus value. It scoped and reconciled every rebuilt row, repeated aggregate layout work even with cached row measurements, and walked passive rows during state and navigation queries. The incremental implementation retains the output view using its String input while the surrounding inspector gets fresh callbacks. Updating placement for a new width still visits the rows and rebuilds the affected index. The repeated width test often hits measurements retained for the alternate width.

Work was counted in separate release runs. Node visits count created and reconciled nodes. Navigation counts include focus, modal, containment, delegation and shortcut queries. Paint counts include repeated ancestor visits when recomposing several damaged paths, with inspector rows shown separately.

| Work at 16,000 rows, baseline → incremental | First preview | Keyboard | Mouse | Programmatic | Same pane | Wheel | Width change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Component body evaluations | 39 → 40 | 18 → 18 | 21 → 18 | 18 → 18 | 0 → 0 | 0 → 0 | 18 → 18 |
| Inspector row declarations | 32,000 → 16,000 | 16,000 → 0 | 16,000 → 0 | 16,000 → 0 | 0 → 0 | 0 → 0 | 16,000 → 0 |
| Layout node visits | 32,104 → 16,104 | 16,052 → 51 | 16,052 → 51 | 16,052 → 51 | 0 → 0 | 0 → 0 | 16,052 → 51 |
| Measurement lookups | 268,413 → 204,257 | 128,212 → 51 | 128,213 → 51 | 128,212 → 51 | 1 → 0 | 1 → 1 | 128,229 → 32,061 |
| Measurement misses | 108,179 → 108,125 | 79 → 18 | 79 → 18 | 79 → 18 | 0 → 0 | 0 → 0 | 95 → 12 |
| Aggregate measurements | 81 → 49 | 37 → 4 | 37 → 4 | 37 → 4 | 0 → 0 | 0 → 0 | 42 → 2 |
| Child allocation builds | 68 → 39 | 36 → 3 | 36 → 3 | 36 → 3 | 0 → 0 | 0 → 0 | 36 → 31 |
| Spatial index builds | 68 → 37 | 36 → 0 | 36 → 0 | 36 → 0 | 0 → 0 | 0 → 0 | 36 → 30 |
| Navigation visits | 96,273 → 321 | 192,602 → 506 | 80,184 → 142 | 128,377 → 316 | 128,433 → 366 | 0 → 0 | 64,169 → 145 |
| State-key visits | 32,104 → 54 | 16,052 → 27 | 16,052 → 27 | 16,052 → 27 | 0 → 0 | 0 → 0 | 16,052 → 27 |
| Reveal branch visits | 16,052 → 44 | 16,052 → 132 | 16,052 → 132 | 16,052 → 132 | 0 → 0 | 0 → 0 | 16,052 → 44 |
| Paint node visits | 80 → 81 | 80 → 162 | 160 → 162 | 80 → 162 | 80 → 0 | 43 → 44 | 80 → 81 |
| Inspector rows painted | 28 → 28 | 28 → 0 | 56 → 0 | 28 → 0 | 28 → 0 | 28 → 28 | 28 → 28 |

For a keyboard pane switch the candidate work counts in the table held at all four row counts. Baseline measurement lookups increased from 1,012 to 8,212, 32,212 and 128,212. The candidate still visits shared ancestors across separate damage paths and conservatively paints rebuilt declarations with opaque drawing behavior.

| Cold peak RSS, median of three fresh processes (KiB) | 100 | 1,000 | 4,000 | 16,000 |
| --- | ---: | ---: | ---: | ---: |
| Baseline | 25,968 | 31,308 | 49,036 | 119,364 |
| Incremental | 25,808 | 30,772 | 46,420 | 109,720 |

Retention adds mounted lookups and sparse entries for declared roles, plus an output mount in the demo. Placements and indexes are shared by reference with the geometry publication. Peak RSS includes the Swift runtime and Git fixture work. First mount, changed output, and a new allocation for a large layout remain size-dependent. Rebuilding a wide primitive child array can still require copying and reconciling its direct slots. Without a stable component input comparison, the runtime must use the incoming body and captures. A custom layout with potentially changed subview results can still recompute its aggregate because the synchronous layout API permits arbitrary queries to its children.

Regression tests compare incremental and fresh frames, exercise focus-only composition, check independently dirty mounts and fresh callback captures, and cover retained layout through changes in sibling sizing, translation, wrapping, viewport extent, alignment and declaration order. [Component regressions](../Tests/TerminalUIComponentsTests/IncrementalResolutionTests.swift), [Layout regressions](../Tests/TerminalUITests/IncrementalLayoutTests.swift)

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
