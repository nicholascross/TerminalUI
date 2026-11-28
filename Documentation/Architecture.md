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

Containers host real children. Layout strategies measure them through `LayoutSubview` and assign `LayoutPlacement` rectangles. Raw stacks choose width-based child sizing and keep their allocation order. Negotiated layouts accept a proposal on both axes. An ordered, disjoint layout can use the declared child order for hit testing and repaint. Other layouts can omit or reorder children. They recompose when a damaged child overlaps another placement.

Viewports, decoration passes, layer fitting and effects, input scope and focus delegation are independent of the child layout. A viewport translates and clips descendant placement, and reveal resolves nested offsets from the inside out. A decoration can draw before and after children and can opt into repainting as a unit. An outline uses the second pass to join horizontal strokes drawn by its children. Overlay composition carries stroke and source maps with visible cells. Resize requests attach a hit region and optional marker to a child. The parent layout supplies the feasible allocation used during capture.

### Resolved geometry and pending output

Applications own text, checked and selected values, and persistent size preferences. Components retain transient state such as the caret, preferred column or highlighted list item. The engine retains pending viewport requests, the last resolved viewport and active gestures. Viewports can use different units. Scroll views use content cells, editors use visual text rows, and lists and tables use item indices.

Editor drawing, caret navigation and pointer mapping share a bounded coordinate cache. Intrinsic measurement wraps ordinary text for compatibility. It can wrap at spaces, while caret layout wraps at cell boundaries and can reserve an end position on a full row. Drawing and pointer mapping use the first 100,000 graphemes. Keyboard edits can reach the full value. Lists reuse cached title wrapping, and table placement reserves its header and borders before allocating visible rows.

`TerminalHost` awaits each immutable frame write before reading again. The encoder commits its diff baseline only after a successful write. Application updates can remain pending during the await. Within a decoded batch, dispatch resolves previous changes before targeting the next pointer report. For example, a wheel step followed by a click can pick a newly visible row. Terminal reports carry coordinates, so routing uses the current logical scene.

For placed leaves with damage confined to their local content, input can refresh their plans without painting and reuse them for the next frame. This path requires unchanged terminal dimensions and a retained canvas. Paint-derived source maps require composition to account for clipping and occlusion. Changes that move descendants, including enclosing viewport scrolls, also require composition. Multiple pending damage targets retain their paths, and paths collapse when they recompose the same subtree.

The component runtime keeps view identity separate from scoped action addresses. Surface state is keyed by control address and implementation type, with an optional variant for different retention semantics. A matching release checks control and item identity, scope and live hit geometry. Resize capture validates the current allocation and hit region and restores the starting allocation on cancellation. Text selection follows its source through enclosing viewports and can survive a rebuild when the source bytes are stable.

## Component externalisation

The assessment assumes the shared contracts could be exposed across package boundaries. They currently use Swift `package` access. A component passes when its own algorithms can run through the same measurement, placement, drawing, input and retention paths available to another implementation.

| Element | Sufficient operations and performance characteristics | Remaining dependency |
| --- | --- | --- |
| Text, plain and styled Paragraph | Surface sizing and painting, shared wrapping cache, weak layout reuse, selectable byte sources and visible-cell source maps. Alignment, style and wrapping are local policies. | The engine owns selection capture, viewport autoscroll and clipboard delivery as shared operations. |
| StatusBar and Progress | Text plus semantic styling or percentage formatting. | Same dependencies as Text. |
| Button | Intrinsic sizing, direct drawing, focus, stable hit identity, matching release and scoped activation. | Keyboard shortcuts use the shared scope bindings. |
| Divider | Direct drawing in assigned bounds and horizontal stroke metadata. | An outline can join only strokes recorded by drawing. |
| Spacer | Empty drawing and intrinsic size, fill preferences and a layout hint for cross-axis sizing. | The existing `isSpacer` hint is still part of the stack policy. |
| TextField and TextEditor | Surface state and shared resources retain caret and preferred column, bounded coordinates supply local input geometry, and resolved viewports support editor wheel steps without a frame. Editing rules stay in the surface. | The engine provides general focus and viewport routing. |
| List and MultiSelectList | Sizing, cached wrapped titles, local cursor state, allocated hit regions, matching release, viewport resolution and targeted repaint. Wrapping and horizontal placement remain list algorithms. | Placement still inspects all title layouts for item-sized scrolling. A layout with real child elements would need a separate virtual child provider. |
| Table | Intrinsic size, column allocation, fixed headers, visible-row placement and drawing, stable item hits and targeted viewport damage. Column sizing and selection stay in the surface. | The engine supplies the same local input refresh used by other placed leaves. |
| SegmentedPicker, Tabs and MenuBar | `CustomWidget` measurement, drawing and matched input plus declarative keyboard shortcuts where applicable. The implementations own item layout, availability and activation. | The public widget API still uses an offscreen surface and conservative rebuilds. The internal surface path offers finer retention and repaint. |
| Menu | Dialog and overlay, field focus binding, list activation, scoped shortcuts, action availability and composed callback observers. | Inherits dialog and list constraints. Search and item policy live in the menu. |
| Row, Column and Stack | `ElementLayout`, raw or negotiated measurements, ordered placement and an optional resize allocation. | Raw stacks switch to negotiated sizing for compatible resize requests. Preserving raw geometry during resize would require a feasible allocation under both policies. |
| Panel and PanelTab | An outline layout, pre- and post-child drawing, a delegated focus group, scoped bindings, and a declared resize hit region. Header size and tab behavior belong to the composition. | Resize capture implements the constrained one-axis allocation operation. It cannot express arbitrary gestures or freeform multi-axis adjustments. |
| ScrollView | Fill placement with a viewport, reveal, following the end, a scrollbar gutter and clipped composition. | The child viewport supports vertical translation. The scrollbar supplies its own gutter and drawing. Local leaf resolution cannot refresh descendants moved by that viewport. |
| Overlay, Dialog and ChoiceDialog | Layer order, fitting, dimming and modal scope. Dialogs compose the same outline as panels. ChoiceDialog adds a custom compact layout and ordinary buttons and viewports. | Focus still follows the logical tree and modal scope. |
| Banner and ShortcutBar | Component state and tasks, focus observation and composed text and buttons. | Rely on the declarative runtime's state and focus services. |
| CustomWidget, custom layout and declarative composition wrappers | Clipped local painting, child measurement and placement, and component identity boundaries. Builders and modifiers lower to the same operations. | The public widget and layout interfaces expose only part of the internal contracts. |

The surface refactoring removed concrete leaves from measurement, placement, paint and event dispatch. Focus routing no longer depends on menu or panel-tab identity. The outline and raw stacks use the same child-layout dispatch as independently defined strategies. A layout resize accepts an independently supplied hit region and decoration. Viewport gutters and backdrop effects use component-supplied drawing.

### Remaining work

1. Generalize capture and cancellation across resize, selection and future interactions. Current resize and selection lifetimes are structured around their respective operations. Stateful surface input can match a press and release but cannot initiate a drag subscribed to live geometry, layout invalidation and autoscroll.
2. Define placement-aware focus eligibility and reveal for omitted or virtual children. Existing logical focus can reveal a clipped child. Omission currently removes the hit region while leaving that child in logical keyboard traversal.
3. Extend incremental resolution when allocations move or when a change invalidates measurements. Current leaf refresh covers a fixed assigned rectangle, and final cell maps still need composition. Damage and retained data can be shared without making the public `CustomWidget` protocol carry every operation.
4. Stabilize and expose the smallest contracts needed by separately distributed components when the lifetime of geometry, state and scoped drawing is settled.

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
