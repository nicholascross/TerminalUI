import TerminalUICore

/// Owns pointer lifetime and policy. The scene resolves all spatial relationships.
package final class PointerRouter {
    private struct Drag {
        let start: MouseEvent
        let anchor: Range<Int>
        var position: MouseEvent?
        var hasScrolled = false
        var needsEndpointRefresh = false
    }

    private let states: WidgetStateStore
    private let focus: FocusManager
    private let motionEnabled: Bool
    private var size: WidgetSize?
    private var pressed: PointerMatch?
    private var drag: Drag?
    private var selectionSource: (any PointerSelectionSource)?
    private var selectedRange: Range<Int>?
    private var capture: PointerCapture?

    package init(states: WidgetStateStore, focus: FocusManager, motionEnabled: Bool = true) {
        self.states = states
        self.focus = focus
        self.motionEnabled = motionEnabled
    }

    package func cancelPress(preservingSelection: Bool = false) -> InteractionOutcome {
        pressed = nil
        if !preservingSelection { clearSelection() }
        return cancelCapture()
    }

    package var captureConsumesEscape: Bool { capture?.consumesEscape == true }

    private func cancelCapture() -> InteractionOutcome {
        let session = capture
        capture = nil
        return session?.cancel() ?? .unchanged
    }

    private func clearSelection() {
        drag = nil
        selectionSource?.highlight(nil)
        selectionSource = nil
        selectedRange = nil
    }

    package func reconcileSelection() {
        guard let source = selectionSource else { return }
        if source.reconcile() {
            source.highlight(selectedRange)
        } else {
            clearSelection()
        }
    }

    @discardableResult
    package func resize(to size: WidgetSize) -> InteractionOutcome {
        let restored = self.size != size ? cancelPress() : .unchanged
        self.size = size
        return restored
    }

    package func geometryDidResolve(notifyCapture: Bool = true) -> InteractionOutcome {
        if pressed?.isLive?() == false { pressed = nil }
        guard let capture else { return .unchanged }
        guard capture.isValid() else { return cancelCapture() }
        return notifyCapture ? capture.resolved() : .unchanged
    }

    package var wantsTick: Bool { capture?.wantsTick() == true }

    package func tick() -> InteractionOutcome {
        guard let capture else { return .unchanged }
        guard capture.isValid() else { return cancelCapture() }
        return capture.tick()
    }

    package func handle(_ mouse: MouseEvent, scene: (any PointerScene)?, theme: Theme) -> InteractionOutcome {
        guard let scene else { return cancelPress() }
        let wheel = mouse.kind == .scrollUp || mouse.kind == .scrollDown
        if let capture {
            if mouse.kind == .press || !capture.isValid() {
                let outcome = cancelCapture()
                if case .unchanged = outcome {} else { return outcome }
            } else {
                guard (wheel && capture.tracksWheel) || (!wheel && mouse.button == .primary) else { return .unchanged }
                if mouse.kind == .release { self.capture = nil }
                return capture.mouse(mouse)
            }
        }
        if mouse.kind == .drag {
            pressed = nil
            return .unchanged
        }
        if wheel {
            pressed = nil
            return scene.wheel(at: mouse, focusedID: focus.focusedID, theme: theme,
                               respond: { respond($0, theme: theme) }, scroll: applyScroll)
        }
        if mouse.kind == .press { clearSelection() }
        guard mouse.button == .primary else {
            if mouse.kind == .press { pressed = nil }
            return .unchanged
        }
        if mouse.kind == .release {
            let target = pressed
            pressed = nil
            guard let target, let recipient = scene.release(at: mouse, focusedID: focus.focusedID, theme: theme),
                  target == recipient.match else { return .unchanged }
            return respond(recipient, theme: theme) ?? .unchanged
        }
        pressed = nil
        switch scene.press(at: mouse, focusedID: focus.focusedID, theme: theme, allowsResize: motionEnabled) {
        case .ignored:
            return .unchanged
        case let .select(source, anchor):
            selectionSource = source
            drag = Drag(start: mouse, anchor: anchor)
            capture = selectionCapture()
            return .textSelection(copy: nil)
        case let .resize(resize):
            capture = PointerCapture(consumesEscape: true, tracksWheel: false,
                                     isValid: resize.isValid, mouse: resize.update(at:), cancel: resize.cancel)
            return .unchanged
        case let .focusGroup(id):
            states.resumeAutomaticVisibility()
            if let id { focus.setFocus(id) }
            return .focusChanged
        case let .surface(recipient, id, delegate, keepFocus, owner):
            pressed = recipient.match
            states.resumeAutomaticVisibility()
            if let delegate { focus.focusGroupAfterUpdate(delegate, keepCurrentFocus: keepFocus) }
            let previous = focus.focusedID
            if let id { focus.setFocus(id) }
            return respond(recipient, theme: theme, owner: owner, focusChanged: previous != focus.focusedID)
                ?? .focusChanged
        }
    }

    private func respond(_ recipient: PointerRecipient, theme: Theme, owner: (() -> any PointerSurfaceOwner)? = nil,
                         focusChanged: Bool = false) -> InteractionOutcome? {
        let id = recipient.surface.id
        let effects = SurfaceInputEffects(acceptsCapture: motionEnabled && owner != nil && recipient.surface.stateKey != nil)
        let result = states.respond(to: .mouse(recipient.local), surface: recipient.surface, submitID: recipient.submitID,
                                    hit: recipient.hit, focused: id != nil && id == focus.focusedID, theme: theme,
                                    geometry: recipient.geometry, size: recipient.size, effects: effects)
        if let session = effects.capture, let owner, let key = recipient.surface.stateKey {
            capture = surfaceCapture(session, owner: owner(), stateKey: key)
            pressed = nil
        }
        if effects.needsLayout {
            let response = focusChanged ? .rebuild(action: result?.action) : (result ?? .repaint)
            return .pointer(recipient.damage, needsLayout: true, result: response)
        }
        if focusChanged, result == nil { return .focusChanged }
        if focusChanged { return .rebuild(result?.action) }
        switch result {
        case .repaint: return .pointer(recipient.damage)
        case let .rebuild(action): return .pointer(recipient.damage, result: .rebuild(action: action))
        case nil:
            if effects.requestedOffset != nil { return .pointer(recipient.damage) }
            return effects.capture == nil ? nil : .unchanged
        }
    }

    private func surfaceCapture(_ session: SurfaceCapture, owner: any PointerSurfaceOwner,
                                stateKey: WidgetStateKey) -> PointerCapture {
        let noScroll: (Int) -> Bool = { _ in false }
        var lastState = states.surfaceState(for: stateKey)
        let respond: (SurfaceCaptureEvent) -> InteractionOutcome = { [unowned self] event in
            var scrollTarget: PointerScroll?
            let live: CapturedPointerPlacement?
            switch event {
            case .cancelled: live = nil
            default:
                live = owner.placement { rows in
                    guard scrollTarget == nil else { return false }
                    scrollTarget = owner.scroll(by: min(4096, max(-4096, rows)))
                    return scrollTarget != nil
                }
            }
            let effects = SurfaceInputEffects()
            let canRestore = owner.canRestoreState
            if canRestore {
                let current = states.surfaceState(for: stateKey)
                if !current.isEmpty { lastState = current }
            }
            let result = session.respond(event, live, &lastState, effects)
            if canRestore {
                if let offset = effects.requestedOffset { lastState.viewport.requestedOffset = offset }
                states.rememberSurfaceState(lastState, for: stateKey)
            }
            let response: UIEventResult? = switch event {
            case .mouse, .tick: result
            case .cancelled, .resolved: result.map { _ in .repaint }
            }

            if let scrollTarget { requestScroll(scrollTarget) }
            if effects.needsLayout, canRestore {
                let damage = PointerDamage { needsLayout in
                    owner.damage.apply(needsLayout)
                    scrollTarget?.damage.apply(false)
                }
                return .pointer(damage, needsLayout: true, result: response ?? .repaint)
            }
            if case let .rebuild(action) = response { return .rebuild(action) }
            if let scrollTarget { return .pointer(scrollTarget.damage) }
            if canRestore, response == .repaint || effects.requestedOffset != nil { return .pointer(owner.damage) }
            return .unchanged
        }

        return PointerCapture(consumesEscape: true, tracksWheel: session.tracksWheel, isValid: {
            owner.placement(scroll: noScroll) != nil
        }, mouse: { mouse in
            respond(.mouse(owner.local(mouse)))
        }, cancel: {
            respond(.cancelled)
        }, wantsTick: {
            guard let wantsTick = session.wantsTick, let live = owner.placement(scroll: noScroll) else { return false }
            return wantsTick(live)
        }, tick: {
            respond(.tick)
        }, resolved: {
            session.onResolved ? respond(.resolved) : .unchanged
        })
    }

    private func selectionCapture() -> PointerCapture {
        PointerCapture(consumesEscape: false, tracksWheel: true, isValid: { [unowned self] in
            drag != nil && selectionSource != nil
        }, mouse: { [unowned self] mouse in
            guard let drag else { return .unchanged }
            self.drag?.position = mouse
            if mouse.kind == .scrollUp || mouse.kind == .scrollDown {
                if let scroll = scrollSelection(wheelRows: mouse.kind == .scrollUp ? -3 : 3) { return scroll }
                if drag.position?.column == mouse.column, drag.position?.row == mouse.row { return .unchanged }
            }
            if drag.position?.column != mouse.column || drag.position?.row != mouse.row || drag.needsEndpointRefresh {
                refreshSelection()
            }
            guard mouse.kind == .release else { return .textSelection(copy: nil) }
            self.drag = nil
            let copied = selectedRange.flatMap { selectionSource?.text(in: $0) }
            if selectedRange == nil { selectionSource = nil }
            return .textSelection(copy: copied)
        }, cancel: { [unowned self] in
            drag = nil
            return .unchanged
        }, wantsTick: { [unowned self] in
            selectionScroll(wheelRows: nil) != nil
        }, tick: { [unowned self] in
            scrollSelection(wheelRows: nil) ?? .unchanged
        }, resolved: { [unowned self] in
            // Scrolling can move the source under a stationary pointer.
            if drag?.needsEndpointRefresh == true { refreshSelection() }
            return .unchanged
        })
    }

    private func refreshSelection() {
        guard let drag, let position = drag.position, let source = selectionSource else { return }
        self.drag?.needsEndpointRefresh = false
        let atStart = position.column == drag.start.column && position.row == drag.start.row
        if atStart, !drag.hasScrolled {
            selectedRange = nil
        } else if let endpoint = source.endpoint(at: position) {
            selectedRange = atStart && endpoint == drag.anchor ? nil
                : min(drag.anchor.lowerBound, endpoint.lowerBound) ..< max(drag.anchor.upperBound, endpoint.upperBound)
        }
        source.highlight(selectedRange)
    }

    private func scrollSelection(wheelRows: Int?) -> InteractionOutcome? {
        guard let step = selectionScroll(wheelRows: wheelRows) else { return nil }
        drag?.hasScrolled = true
        drag?.needsEndpointRefresh = true
        return applyScroll(step)
    }

    private func selectionScroll(wheelRows: Int?) -> PointerScroll? {
        guard let position = drag?.position, wheelRows != nil || position.kind == .drag else { return nil }
        return selectionSource?.scroll(at: position, wheelRows: wheelRows)
    }

    private func requestScroll(_ step: PointerScroll) {
        states.requestScroll(to: step.offset, in: step.key, suppressingRevealIn: step.suppressingRevealIn)
    }

    private func applyScroll(_ step: PointerScroll) -> InteractionOutcome {
        requestScroll(step)
        return .pointer(step.damage)
    }
}
