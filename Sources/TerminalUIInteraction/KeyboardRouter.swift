import TerminalUICore

/// Coordinates keyboard policy through injected focus, editing and collection services.
package struct KeyboardRouter {
    private let states: WidgetStateStore
    private let focus: FocusManager
    private let tree: ElementTree
    private let shortcuts: ScopeShortcutRouter

    package init(
        states: WidgetStateStore,
        focus: FocusManager,
        tree: ElementTree,
        shortcuts: ScopeShortcutRouter,
    ) {
        self.states = states
        self.focus = focus
        self.tree = tree
        self.shortcuts = shortcuts
    }

    package func handle(_ key: KeyEvent, in root: Element, theme: Theme) -> InteractionOutcome {
        let previousFocus = focus.focusedID
        focus.synchronize(root)
        var repaintTarget: WidgetStateKey?
        var logicalOnly = false
        let effects = SurfaceInputEffects()
        let result = handleKey(key, in: root, theme: theme, repaintTarget: &repaintTarget, effects: effects, logicalOnly: &logicalOnly)
        if logicalOnly, let action = result.action { return .shortcut(action) }
        if logicalOnly, previousFocus != focus.focusedID { return .focusChanged }
        if logicalOnly { return .shortcut(nil) }
        if effects.needsLayout, let repaintTarget {
            return .invalidateLayout(repaintTarget, result: result)
        }
        if result == .repaint, previousFocus == focus.focusedID, let repaintTarget {
            return .repaint(repaintTarget)
        }
        return .rebuild(result.action)
    }

    private func handleKey(_ key: KeyEvent, in root: Element, theme: Theme, repaintTarget: inout WidgetStateKey?,
                           effects: SurfaceInputEffects, logicalOnly: inout Bool) -> UIEventResult {
        let active = tree.modal(root) ?? root
        if let result = shortcuts.route(key, in: root, active: active) {
            logicalOnly = true
            if let action = result.action,
               let group = tree.focusGroup(in: active, matching: { group, delegate, policy in
                   guard let id = delegate.controlID else { return false }
                   return policy.requestsFocusAfter(action, id) && tree.containsFocus(group, id: focus.focusedID)
               }), let id = group.focusDelegate?.controlID {
                focus.focusGroupAfterUpdate(id)
            }
            return result
        }
        let controls = tree.focusables(active)
        guard !controls.isEmpty else {
            if case .escape = key, let id = active.modalID { return .rebuild(action: .dismissRequested(id)) }
            focus.setFocus(nil)
            return .rebuild(action: .unhandledKey(key))
        }
        if !controls.contains(where: { $0.0 == focus.focusedID }) { focus.setFocus(controls[0].0) }
        if key == .tab || key == .backTab {
            logicalOnly = true
            let index = controls.firstIndex(where: { $0.0 == focus.focusedID }) ?? 0
            focus.setFocus(controls[(index + (key == .tab ? 1 : controls.count - 1)) % controls.count].0)
            return .rebuild(action: nil)
        }
        if key == .escape, let id = active.modalID { return .rebuild(action: .dismissRequested(id)) }
        guard let control = controls.first(where: { $0.0 == focus.focusedID })?.1 else { return .rebuild(action: nil) }
        if let binding = control.focusKeyActions.first(where: { $0.key == key }) {
            logicalOnly = true
            if controls.contains(where: { $0.0 == binding.destination }) { focus.setFocus(binding.destination) }
            return .rebuild(action: nil)
        }
        if let binding = control.keyActions.first(where: { $0.key == key }) {
            if active.unavailableActionIDs.contains(binding.actionID) {
                return .rebuild(action: nil)
            }
            return .rebuild(action: .activated(binding.actionID))
        }
        let result = handleControl(key, control: control, theme: theme, effects: effects, repaintTarget: &repaintTarget)
        if !effects.needsLayout, result.action == .unhandledKey(key),
           let group = tree.focusGroup(in: active, matching: { group, _, policy in
               policy.fallbackKeys.contains(key) && tree.containsFocus(group, id: focus.focusedID)
           }), let delegate = group.focusDelegate, let policy = group.focusDelegation {
            return handleDelegatedKey(key, delegate: delegate, policy: policy, theme: theme, effects: effects, repaintTarget: &repaintTarget)
        }
        return result
    }

    private func handleDelegatedKey(
        _ key: KeyEvent, delegate: Element, policy: ElementContainer.FocusDelegation, theme: Theme,
        effects: SurfaceInputEffects, repaintTarget: inout WidgetStateKey?,
    ) -> UIEventResult {
        let result = handleControl(key, control: delegate, theme: theme, effects: effects, repaintTarget: &repaintTarget)
        if let action = result.action, let id = delegate.controlID, policy.requestsFocusAfter(action, id) {
            focus.focusGroupAfterUpdate(id)
        }
        return result
    }

    private func handleControl(_ key: KeyEvent, control: Element, theme: Theme, effects: SurfaceInputEffects,
                               repaintTarget: inout WidgetStateKey?) -> UIEventResult {
        switch control.kind {
        case .surface:
            let result = states.respond(to: .key(key), on: control, focused: true, theme: theme, effects: effects)
            let hasEffects = effects.needsLayout || effects.requestedOffset != nil
            if result == .repaint || hasEffects { repaintTarget = control.stateKey }
            return result ?? (hasEffects ? .repaint : .rebuild(action: .unhandledKey(key)))
        case let .container(container):
            if let delegate = control.focusDelegate, let policy = control.focusDelegation {
                return handleDelegatedKey(key, delegate: delegate, policy: policy, theme: theme,
                                          effects: effects, repaintTarget: &repaintTarget)
            }
            guard container.viewport != nil, let stateID = control.stateKey else { break }
            let viewport = states.viewport(for: stateID)
            let step = max(1, viewport.resolved?.pageSize ?? 1)
            let limit = viewport.resolved?.limit ?? 4096
            let requested: Int
            switch key {
            case .up: requested = max(0, viewport.offset - 1)
            case .down: requested = min(limit, viewport.offset + 1)
            case .pageUp: requested = max(0, viewport.offset - step)
            case .pageDown: requested = min(limit, viewport.offset + step)
            case .home: requested = 0
            case .end: requested = viewport.resolved?.limit ?? 0
            default: return .rebuild(action: .unhandledKey(key))
            }
            states.requestScroll(to: requested, in: stateID)
            repaintTarget = stateID
            return .repaint
        default: break
        }
        return .rebuild(action: .unhandledKey(key))
    }
}
