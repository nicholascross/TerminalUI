import Foundation
import TerminalUICore
import TerminalUILayoutEngine

/// Owns pointer press identity and routes only against a live geometry view.
package final class PointerRouter {
    private struct Drag {
        let start: MouseEvent
        let anchor: Range<Int>
        var position: MouseEvent?
        var hasScrolled = false
        var needsEndpointRefresh = false
    }

    private struct SelectionTarget {
        let node: LayoutNode
        let element: Element
        let viewports: [LayoutNode]

        init(node: LayoutNode, path: [LayoutNode]) {
            self.node = node
            element = node.element
            viewports = path.filter { $0.element.viewport != nil }
        }
    }

    private struct ScrollStep {
        let node: LayoutNode
        let state: WidgetStateKey
        let offset: Int
    }

    private struct PressTarget: Equatable {
        enum Kind: Equatable {
            case custom(ObjectIdentifier), surface(WidgetStateKey)
        }

        let control: String
        let kind: Kind
        let item: String?
        let modal: String?

        init?(_ element: Element, item: String?, hit: SurfaceHit?, modal: String?) {
            guard let control = element.controlID else { return nil }
            switch element.kind {
            case let .surface(surface) where hit?.matchesRelease == true:
                guard let key = surface.identity else { return nil }
                kind = .surface(key)
            case let .custom(widget) where item != nil: kind = .custom(ObjectIdentifier(type(of: widget)))
            default: return nil
            }
            self.control = control
            self.item = item
            self.modal = modal
        }
    }

    private final class ResizeDrag {
        let node: LayoutNode
        let bounds: MouseRect
        let index: Int
        let resize: LayoutResize
        let initial: StackResizeAllocation
        let previous: StackResizeAllocation?
        let start: Int
        var lastSize: Int

        var startSize: Int { initial.sizes[index] }

        init(node: LayoutNode, bounds: MouseRect, index: Int, resize: LayoutResize,
             initial: StackResizeAllocation, previous: StackResizeAllocation?, start: Int) {
            self.node = node
            self.bounds = bounds
            self.index = index
            self.resize = resize
            self.initial = initial
            self.previous = previous
            self.start = start
            self.lastSize = initial.sizes[index]
        }
    }

    private let states: WidgetStateStore
    private let focus: FocusManager
    private let tree: ElementTree
    private let motionEnabled: Bool
    private var size: WidgetSize?
    private var pressedMouseTarget: PressTarget?
    private var drag: Drag?
    private var selectionTarget: SelectionTarget?
    private var capture: PointerCapture?
    package private(set) var textSelection: SelectableCell?

    package init(states: WidgetStateStore, focus: FocusManager, tree: ElementTree, motionEnabled: Bool = true) {
        self.states = states
        self.focus = focus
        self.tree = tree
        self.motionEnabled = motionEnabled
    }

    package func cancelPress(preservingSelection: Bool = false) -> InteractionOutcome {
        pressedMouseTarget = nil
        if !preservingSelection { clearSelection() }
        return cancelCapture()
    }

    package var captureConsumesEscape: Bool { capture?.consumesEscape == true }

    private func cancelCapture() -> InteractionOutcome {
        let session = capture
        capture = nil
        session?.finish()
        return session?.cancel() ?? .unchanged
    }

    private func restoreResize(_ drag: ResizeDrag) -> InteractionOutcome {
        guard drag.lastSize != drag.startSize else { return .unchanged }
        drag.node.resizeAllocation = drag.previous
        return .invalidateLayout(.node(drag.node), onCommit: nil)
    }

    private func clearSelection() {
        drag = nil
        selectionTarget = nil
        textSelection = nil
    }

    package func reconcileSelection(in root: LayoutNode, navigation: Element? = nil) {
        guard let target = selectionTarget else { return }
        let old = target.element
        let retained = selectionPath(in: root) {
            $0 === target.node && $0.element.visibilityID == old.visibilityID
                && $0.element.compositionPath == old.compositionPath
        }
        let path = retained ?? old.visibilityID.flatMap { id in
            guard let path = selectionPath(in: root, matching: { $0.element.visibilityID == id }),
                  let match = path.last,
                  selectionPath(in: root, matching: { $0 !== match && $0.element.visibilityID == id }) == nil else { return nil }
            return path
        }
        guard let path, let node = path.last, canHit(path, modal: mouseModalID(navigation ?? root.element)),
              let source = old.textSource, let next = node.element.textSource, source.hasSameSource(as: next) else {
            clearSelection()
            return
        }
        selectionTarget = SelectionTarget(node: node, path: path)
        if let textSelection {
            self.textSelection = SelectableCell(owner: ObjectIdentifier(node), source: textSelection.source)
        }
    }

    private func selectionPath(in node: LayoutNode, matching matches: (LayoutNode) -> Bool) -> [LayoutNode]? {
        guard node.element.isVisible, node.element.isEnabled else { return nil }
        if node.element.isTextSelectable, matches(node) { return [node] }
        for child in mouseChildren(of: node) where node.contentPlacement?.unplaced.contains(where: { $0 === child }) != true {
            if let path = selectionPath(in: child, matching: matches) { return [node] + path }
        }
        return nil
    }

    @discardableResult
    package func resize(to size: WidgetSize) -> InteractionOutcome {
        let restored = self.size != size ? cancelPress() : .unchanged
        self.size = size
        return restored
    }

    package func geometryDidResolve(_ geometry: InputGeometry?) -> InteractionOutcome {
        guard let capture else { return .unchanged }
        guard let geometry, capture.isValid(geometry) else { return cancelCapture() }
        return capture.resolved(geometry)
    }

    package func wantsTick(in geometry: InputGeometry) -> Bool {
        capture?.wantsTick(geometry) == true
    }

    package func tick(in geometry: InputGeometry) -> InteractionOutcome {
        guard let capture else { return .unchanged }
        guard capture.isValid(geometry) else { return cancelCapture() }
        return capture.tick(geometry)
    }

    /// Routes mouse input against the current resolved geometry and modal scope.
    package func handle(_ mouse: MouseEvent, geometry: InputGeometry?, theme: Theme) -> InteractionOutcome {
        guard let geometry, let root = geometry.root else { return cancelPress() }
        let wheel = mouse.kind == .scrollUp || mouse.kind == .scrollDown
        if let capture {
            if mouse.kind == .press || !capture.isValid(geometry) {
                let outcome = cancelCapture()
                if case .unchanged = outcome {} else { return outcome }
            } else {
                guard (wheel && capture.tracksWheel) || (!wheel && mouse.button == .primary) else { return .unchanged }
                if mouse.kind == .release {
                    self.capture = nil
                    capture.finish()
                }
                return capture.mouse(mouse, geometry)
            }
        }
        if mouse.kind == .press { clearSelection() }
        if mouse.kind == .drag {
            pressedMouseTarget = nil
            return .unchanged
        }
        let path = mousePath(root, at: mouse)
        let activeModal = mouseModalID(geometry.navigationProjection ?? root.element)
        if !canHit(path, modal: activeModal) {
            pressedMouseTarget = nil
            return .unchanged
        }
        if wheel {
            pressedMouseTarget = nil
            return scrollWithMouse(mouse, path: path, theme: theme)
        }
        guard mouse.button == .primary else {
            if mouse.kind == .press { pressedMouseTarget = nil }
            return .unchanged
        }
        if mouse.kind == .press, !mouse.shift, !mouse.alt, !mouse.control, beginResizeDrag(at: mouse, on: path, theme: theme) {
            return .unchanged
        }
        if mouse.kind == .press, !mouse.shift, !mouse.alt, !mouse.control,
           let anchor = geometry.selectableCell(at: mouse),
           let target = path.last, ObjectIdentifier(target) == anchor.owner {
            pressedMouseTarget = nil
            selectionTarget = SelectionTarget(node: target, path: path)
            drag = Drag(start: mouse, anchor: anchor.source)
            capture = selectionCapture()
            return .textSelection(copy: nil)
        }
        let target = path.reversed().first { isMouseControl($0.element) }
        guard let target, target.mouse?.enabled == true else {
            pressedMouseTarget = nil
            return .unchanged
        }
        let hit = surfaceHit(target, at: mouse)
        let item = hit?.id ?? customItem(target, at: mouse, theme: theme)
        let currentTarget = PressTarget(target.element, item: item, hit: hit, modal: activeModal)
        if mouse.kind == .release {
            let pressed = pressedMouseTarget
            pressedMouseTarget = nil
            guard let pressed, pressed == currentTarget else { return .unchanged }
            return releaseMouse(mouse, on: target, item: item, hit: hit, theme: theme)
        }
        pressedMouseTarget = currentTarget
        states.resumeAutomaticVisibility()
        if let group = path.dropLast().last, let policy = group.element.focusDelegation, policy.requestsFocusOnPress,
           group.children.indices.contains(policy.childIndex), group.children[policy.childIndex] === target,
           item != nil, let id = target.element.controlID {
            focus.focusGroupAfterUpdate(id, keepCurrentFocus: tree.containsFocus(group.element, id: focus.focusedID))
        }
        return pressMouse(mouse, on: target, path: path, item: item, hit: hit, theme: theme)
    }

    private func beginResizeDrag(at mouse: MouseEvent, on path: [LayoutNode], theme: Theme) -> Bool {
        for node in path.reversed() {
            guard let geometry = node.mouse, let resize = geometry.resize,
                  let handle = resize.handles.first(where: { handle in
                      handle.bounds.contains(mouse) && path.contains { $0 === handle.target }
                  }), let request = handle.target.element.layoutResize else { continue }
            if handle.target.element.layoutResizeHandle?.prefersDescendantTargets == true,
               let descendant = path.last, descendant !== handle.target,
               (surfaceHit(descendant, at: mouse) != nil || customItem(descendant, at: mouse, theme: theme) != nil) { continue }
            let drag = ResizeDrag(node: node, bounds: geometry.bounds, index: handle.index, resize: request,
                                  initial: resize.allocation, previous: node.resizeAllocation,
                                  start: resizeCoordinate(mouse, edge: request.edge))
            capture = PointerCapture(consumesEscape: true, tracksWheel: false, isValid: { [unowned self] geometry in
                geometry.root.map { resizeTarget(for: drag, in: $0, navigation: geometry.navigationProjection) != nil } ?? false
            }, mouse: { [unowned self] mouse, geometry in
                guard let target = drag.node.mouse?.resize?.handles.first(where: { $0.index == drag.index })?.target else {
                    return .unchanged
                }
                return updateResizeDrag(drag, at: mouse, target: target)
            }, cancel: { [unowned self] in restoreResize(drag) })
            pressedMouseTarget = nil
            return true
        }
        return false
    }

    private func resizeTarget(for drag: ResizeDrag, in root: LayoutNode, navigation: Element?) -> LayoutNode? {
        let vertical = drag.resize.edge.vertical
        guard let geometry = drag.node.mouse,
              vertical ? (geometry.bounds.row, geometry.bounds.height) == (drag.bounds.row, drag.bounds.height)
                  : (geometry.bounds.column, geometry.bounds.width) == (drag.bounds.column, drag.bounds.width),
              let resize = geometry.resize,
              resize.allocation.contract == drag.initial.contract,
              let handle = resize.handles.first(where: { $0.index == drag.index && $0.target.element.layoutResize == drag.resize }) else { return nil }
        let position = MouseEvent(.press, column: handle.bounds.column, row: handle.bounds.row)
        let path = mousePath(root, at: position)
        guard path.contains(where: { $0 === drag.node }), path.contains(where: { $0 === handle.target }),
              canHit(path, modal: mouseModalID(navigation ?? root.element)) else { return nil }
        return handle.target
    }

    private func updateResizeDrag(_ drag: ResizeDrag, at mouse: MouseEvent, target: LayoutNode) -> InteractionOutcome {
        let displacement = resizeCoordinate(mouse, edge: drag.resize.edge) - drag.start
        let requested = drag.startSize + (drag.resize.edge.isEnd ? displacement : -displacement)
        var allocation = drag.initial
        allocation.resize(drag.index, to: requested)
        let size = allocation.sizes[drag.index]
        if mouse.kind == .release, size != drag.startSize {
            states[drag.resize.stateKey].preferredLayoutSize = size
            allocation.rememberSize(at: drag.index)
            drag.node.resizeAllocation = allocation
            let commit = target.element.layoutResizeDidEnd.map { callback in
                { @MainActor in callback(size) }
            }
            return .invalidateLayout(.node(drag.node), onCommit: commit)
        }
        guard size != drag.lastSize else { return .unchanged }
        drag.lastSize = size
        drag.node.resizeAllocation = size == drag.startSize ? drag.previous : allocation
        return .invalidateLayout(.node(drag.node), onCommit: nil)
    }

    private func resizeCoordinate(_ mouse: MouseEvent, edge: PanelResizeEdge) -> Int {
        // A release outside the surface can still move to the far limit.
        min(8192, max(-4096, edge.vertical ? mouse.row : mouse.column))
    }

    private func canHit(_ path: [LayoutNode], modal: String?) -> Bool {
        guard let modal else { return true }
        return path.contains { $0.element.modalID == modal }
    }

    private func updateSelection(_ drag: Drag, at mouse: MouseEvent, geometry: InputGeometry) -> InteractionOutcome {
        self.drag?.position = mouse
        if drag.position?.column != mouse.column || drag.position?.row != mouse.row || drag.needsEndpointRefresh {
            refreshSelection(in: geometry)
        }
        guard mouse.kind == .release else { return .textSelection(copy: nil) }
        self.drag = nil
        let text = textSelection.flatMap { selection in
            selectionTarget?.node.element.textSource?.text(in: selection.source)
        }
        if textSelection == nil { selectionTarget = nil }
        return .textSelection(copy: text)
    }

    private func selectionCapture() -> PointerCapture {
        PointerCapture(consumesEscape: false, tracksWheel: true, isValid: { [unowned self] _ in
            drag != nil && selectionTarget != nil
        }, mouse: { [unowned self] mouse, geometry in
            guard let drag else { return .unchanged }
            if mouse.kind == .scrollUp || mouse.kind == .scrollDown {
                self.drag?.position = mouse
                let outcome = scrollSelection(wheelRows: mouse.kind == .scrollUp ? -3 : 3)
                if case .unchanged = outcome, drag.position?.column != mouse.column || drag.position?.row != mouse.row {
                    refreshSelection(in: geometry)
                    return .textSelection(copy: nil)
                }
                return outcome
            }
            return updateSelection(drag, at: mouse, geometry: geometry)
        }, cancel: { [unowned self] in
            drag = nil
            return .unchanged
        }, wantsTick: { [unowned self] _ in
            drag.flatMap { selectionScrollStep($0, wheelRows: nil) } != nil
        }, tick: { [unowned self] _ in
            scrollSelection(wheelRows: nil)
        }, resolved: { [unowned self] geometry in
            // Scrolling moves the source under a stationary pointer. Other repaints preserve the source range.
            if drag?.needsEndpointRefresh == true { refreshSelection(in: geometry) }
            return .unchanged
        })
    }

    private func refreshSelection(in geometry: InputGeometry) {
        guard let drag, let position = drag.position, let target = selectionTarget else { return }
        self.drag?.needsEndpointRefresh = false
        let atStart = position.column == drag.start.column && position.row == drag.start.row
        if atStart, !drag.hasScrolled {
            textSelection = nil
            return
        }
        // A viewport can briefly contain only blank lines of the selected text.
        let owner = ObjectIdentifier(target.node)
        guard let endpoint = geometry.selectionEndpoint(for: owner, at: position) else { return }
        let anchor = drag.anchor
        if atStart, endpoint.source == anchor {
            textSelection = nil
            return
        }
        let range = min(anchor.lowerBound, endpoint.source.lowerBound) ..< max(anchor.upperBound, endpoint.source.upperBound)
        textSelection = SelectableCell(owner: owner, source: range)
    }

    private func scrollSelection(wheelRows: Int?) -> InteractionOutcome {
        guard let drag, let target = selectionTarget,
              let step = selectionScrollStep(drag, wheelRows: wheelRows) else { return .unchanged }
        self.drag?.hasScrolled = true
        self.drag?.needsEndpointRefresh = true
        return applyScroll(step, along: target.viewports)
    }

    private func selectionScrollStep(_ drag: Drag, wheelRows: Int?) -> ScrollStep? {
        guard let position = drag.position, wheelRows != nil || position.kind == .drag,
              let target = selectionTarget, let bounds = target.node.mouse?.bounds else { return nil }
        for viewport in target.viewports.reversed() {
            guard let clip = viewport.mouse?.clip, clip.height > 0 else { continue }
            let bottom = clip.row + clip.height
            let rows: Int
            if let wheelRows {
                rows = wheelRows
            } else if position.row < clip.row || (clip.height > 1 && position.row == clip.row) {
                rows = -1
            } else if position.row >= bottom || (clip.height > 1 && position.row == bottom - 1) {
                rows = 1
            } else {
                continue
            }
            let available = rows < 0 ? clip.row - bounds.row : bounds.row + bounds.height - bottom
            guard available > 0 else { continue }
            let step = min(available, abs(rows)) * (rows < 0 ? -1 : 1)
            if let scroll = scrollStep(for: viewport, delta: step) { return scroll }
        }
        return nil
    }

    private func mouseModalID(_ root: Element) -> String? {
        tree.modal(root)?.modalID
    }

    private func mousePath(_ node: LayoutNode, at mouse: MouseEvent) -> [LayoutNode] {
        guard let geometry = node.mouse, geometry.clip.contains(mouse) else { return [] }
        func descend(_ children: some Sequence<LayoutNode>) -> [LayoutNode] {
            for child in children {
                let path = mousePath(child, at: mouse)
                if !path.isEmpty { return [node] + path }
            }
            return [node]
        }
        if let placements = node.customPlacements, !node.element.onlyTopmostChildReceivesInput {
            return descend(placements.reversed().lazy.map(\.node))
        }
        return descend(mouseChildren(of: node).reversed())
    }

    private func mouseChildren(of node: LayoutNode) -> ArraySlice<LayoutNode> {
        if node.element.onlyTopmostChildReceivesInput { return node.children.suffix(1) }
        return node.children[...]
    }

    private func isMouseControl(_ element: Element) -> Bool {
        switch element.kind {
        case let .surface(surface): surface.id != nil
        case .custom: true
        case let .container(container): container.viewport != nil || container.focusesDescendantOnPress || container.modalID != nil
        default: false
        }
    }

    private func mouseContext(_ node: LayoutNode, theme: Theme) -> WidgetMouseContext {
        let bounds = node.mouse?.bounds
        return WidgetMouseContext(size: WidgetSize(width: bounds?.width ?? 0, height: bounds?.height ?? 0),
                                  focused: node.element.controlID != nil && focus.focusedID == node.element.controlID, theme: theme)
    }

    private func localMouse(_ mouse: MouseEvent, on node: LayoutNode) -> MouseEvent {
        mouse.translated(column: node.mouse?.bounds.column ?? 0, row: node.mouse?.bounds.row ?? 0)
    }

    private func surfaceHit(_ node: LayoutNode, at mouse: MouseEvent) -> SurfaceHit? {
        node.mouse?.surface?.hit(at: localMouse(mouse, on: node))
    }

    private func respond(_ surface: LayoutNode, to mouse: MouseEvent, hit: SurfaceHit?, theme: Theme,
                         capturePath: [LayoutNode]? = nil) -> InteractionOutcome? {
        let focused = surface.element.controlID == focus.focusedID && focus.focusedID != nil
        let effects = SurfaceInputEffects(acceptsCapture: motionEnabled && capturePath != nil)
        let result = states.respond(to: .mouse(localMouse(mouse, on: surface)), on: surface.element, hit: hit,
                                    focused: focused, theme: theme, geometry: surface.mouse?.surface, effects: effects)
        if let session = effects.capture, let capturePath, case let .surface(content) = surface.element.kind,
           let identity = content.identity {
            let ownerPath = Array(capturePath.prefix(while: { $0 !== surface })) + [surface]
            capture = surfaceCapture(session, path: ownerPath, owner: surface, identity: identity, stateKey: content.stateKey)
            pressedMouseTarget = nil
        }
        if effects.needsLayout { return .invalidateLayout(.node(surface), onCommit: nil, result: result ?? .repaint) }
        switch result {
        case .repaint: return .repaint(.node(surface))
        case let .rebuild(action): return .rebuild(action)
        case nil: return effects.capture == nil ? nil : .unchanged
        }
    }

    private func surfaceCapture(
        _ session: SurfacePointerCapture, path: [LayoutNode], owner: LayoutNode,
        identity: WidgetStateKey, stateKey: WidgetStateKey?,
    ) -> PointerCapture {
        var transientState = SurfaceState()
        let viewports = path.dropLast().filter { $0.element.viewport != nil }
        for node in path { node.isOnCapturedPath = true }
        func context(scroll: @escaping (Int) -> Bool) -> SurfaceCaptureContext? {
            guard let mouse = owner.mouse else { return nil }
            return SurfaceCaptureContext(bounds: mouse.bounds, clip: mouse.clip, geometry: mouse.surface, scroll: scroll)
        }
        let respond: (SurfaceCaptureEvent) -> InteractionOutcome = { [unowned self] event in
            var scrollTarget: ScrollStep?
            let acceptsActions: Bool
            let live: SurfaceCaptureContext?
            switch event {
            case .mouse, .tick: acceptsActions = true
            case .cancelled, .resolved: acceptsActions = false
            }
            if case .cancelled = event {
                live = nil
            } else {
                live = context { [unowned self] rows in
                    guard scrollTarget == nil else { return false }
                    for viewport in viewports.reversed() {
                        if let step = scrollStep(for: viewport, delta: min(4096, max(-4096, rows))) {
                            scrollTarget = step
                            return true
                        }
                    }
                    return false
                }
            }
            let effects = SurfaceInputEffects()
            let result: UIEventResult?
            if let stateKey {
                result = session.respond(event, live, &states[stateKey].surface, effects)
            } else {
                result = session.respond(event, live, &transientState, effects)
            }
            let response = acceptsActions ? result : result.map { _ in .repaint }
            if let scrollTarget { _ = applyScroll(scrollTarget, along: path) }
            let target = RepaintTarget.node(scrollTarget?.node ?? owner)
            if effects.needsLayout {
                return .invalidateLayout(.node(owner), onCommit: nil, result: response ?? .repaint)
            }
            if case let .rebuild(action) = response { return .rebuild(action) }
            if response == .repaint || scrollTarget != nil { return .repaint(target) }
            return .unchanged
        }
        return PointerCapture(consumesEscape: true, tracksWheel: session.tracksWheel, isValid: { [unowned self] geometry in
            guard let root = geometry.root, path.first === root, owner.mouse?.enabled == true,
                  case let .surface(surface) = owner.element.kind, surface.identity == identity,
                  canHit(path, modal: mouseModalID(geometry.navigationProjection ?? root.element)) else { return false }
            return zip(path, path.dropFirst()).allSatisfy { parent, child in
                parent.mouse != nil && mouseChildren(of: parent).contains(where: { $0 === child })
                    && parent.contentPlacement?.unplaced.contains(where: { $0 === child }) != true
            }
        }, mouse: { [unowned self] mouse, _ in
            respond(.mouse(localMouse(mouse, on: owner)))
        }, finish: {
            for node in path { node.isOnCapturedPath = false }
        }, cancel: {
            respond(.cancelled)
        }, wantsTick: { _ in
            guard let wantsTick = session.wantsTick, let live = context(scroll: { _ in false }) else { return false }
            return wantsTick(live)
        }, tick: { _ in
            respond(.tick)
        }, resolved: { _ in
            session.onResolved ? respond(.resolved) : .unchanged
        })
    }

    private func customItem(_ node: LayoutNode, at mouse: MouseEvent, theme: Theme) -> String? {
        if case let .custom(widget) = node.element.kind {
            return widget.mouseTarget(at: localMouse(mouse, on: node), context: mouseContext(node, theme: theme))
        }
        return nil
    }

    private func pressMouse(_ mouse: MouseEvent, on node: LayoutNode, path: [LayoutNode], item: String?, hit: SurfaceHit?,
                            theme: Theme) -> InteractionOutcome {
        let element = node.element
        switch element.kind {
        case let .container(container) where container.focusesDescendantOnPress || container.modalID != nil:
            let controls = tree.focusables(node.navigationProjection(of: element) ?? element)
            if !controls.contains(where: { $0.0 == focus.focusedID }), let first = controls.first { focus.setFocus(first.0) }
        case .surface:
            let previous = focus.focusedID
            if let id = element.focusableControlID { focus.setFocus(id) }
            let outcome = respond(node, to: mouse, hit: hit, theme: theme, capturePath: path)
            if case let .invalidateLayout(target, callback, _) = outcome, previous != focus.focusedID {
                return .invalidateLayout(target, onCommit: callback, result: .rebuild(action: outcome?.event.action))
            }
            if previous != focus.focusedID { return .rebuild(outcome?.event.action) }
            return outcome ?? .rebuild(nil)
        case let .custom(widget):
            let context = mouseContext(node, theme: theme)
            if let id = element.focusableControlID { focus.setFocus(id) }
            guard item != nil else { return .rebuild(nil) }
            return mouseResponse(widget.respond(to: localMouse(mouse, on: node), context: context))
        default:
            if let id = element.focusableControlID { focus.setFocus(id) }
        }
        return .rebuild(nil)
    }

    private func releaseMouse(_ mouse: MouseEvent, on node: LayoutNode, item: String?, hit: SurfaceHit?, theme: Theme) -> InteractionOutcome {
        switch node.element.kind {
        case .surface:
            return respond(node, to: mouse, hit: hit, theme: theme) ?? .unchanged
        case let .custom(widget):
            return mouseResponse(widget.respond(to: localMouse(mouse, on: node), context: mouseContext(node, theme: theme)))
        default: return .unchanged
        }
    }

    private func scrollWithMouse(_ mouse: MouseEvent, path: [LayoutNode], theme: Theme) -> InteractionOutcome {
        for node in path.reversed() where node.mouse?.enabled == true {
            if case .surface = node.element.kind,
               let response = respond(node, to: mouse, hit: surfaceHit(node, at: mouse), theme: theme) { return response }
            if case let .custom(widget) = node.element.kind {
                let response = widget.respond(to: localMouse(mouse, on: node), context: mouseContext(node, theme: theme))
                if case .unhandled = response {} else { return mouseResponse(response) }
            }
            if let step = scrollStep(for: node, delta: mouse.kind == .scrollUp ? -3 : 3) {
                return applyScroll(step, along: path)
            }
        }
        return .unchanged
    }

    private func scrollStep(for node: LayoutNode, delta: Int) -> ScrollStep? {
        guard let state = node.element.scrollStateKey else { return nil }
        let viewport = states[state].viewport
        let previous = viewport.offset
        let offset = min(viewport.resolved?.limit ?? 0, max(0, previous + delta))
        guard offset != previous else { return nil }
        return ScrollStep(node: node, state: state, offset: offset)
    }

    private func applyScroll(_ step: ScrollStep, along path: [LayoutNode]) -> InteractionOutcome {
        states[step.state].viewport.requestedOffset = step.offset
        states.markManuallyScrolled(Set(path.compactMap { $0.element.scrollStateKey }))
        return .repaint(.node(step.node))
    }

    private func mouseResponse(_ response: WidgetResponse) -> InteractionOutcome {
        if case let .action(action) = response { return .rebuild(action) }
        return .rebuild(nil)
    }
}
