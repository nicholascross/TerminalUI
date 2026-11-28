import TerminalUICore

@MainActor
extension ComponentRuntime {
    func scope(_ element: Element, owner: MountedComponent) -> Element {
        var value = element
        owner.actionHandlers.append(contentsOf: element.actionHandlers)
        value.actionHandlers.removeAll()
        func scoped(_ id: String) -> String {
            let result = owner.descriptor == nil ? id : owner.identity + ":" + id
            owner.localIDs[id] = result
            owner.actionIDs[result] = id
            return result
        }
        if let focusValue = element.focusValue, let id = element.controlID {
            owner.focusTargets.append((focusValue, scoped(id)))
        }
        owner.focusValueObservers.append(contentsOf: element.focusValueObservers)
        value.focusValue = nil
        value.focusValueObservers.removeAll()
        switch element.kind {
        case .surface(var surface):
            surface.id = surface.id.map(scoped)
            surface.actionIDs = element.localActivationIDs.mapValues(scoped)
            value.kind = .surface(surface)
        case .container(var container):
            if let id = container.modalID { container.modalID = scoped(id) }
            if let id = container.viewport?.id { container.viewport?.id = scoped(id) }
            value.kind = .container(container)
        case .custom(let widget):
            if let id = widget.id {
                let actions = element.localActivationIDs.mapValues(scoped)
                value.kind = .custom(ScopedWidget(base: widget, id: scoped(id), actions: actions))
            }
        default: break
        }
        value.activationControlID = value.activationControlID.map(scoped)
        if let id = value.visibilityID { value.visibilityID = scoped(id) }
        if let resize = value.layoutResize, owner.descriptor != nil {
            value.layoutResize?.id = owner.identity + ":" + resize.id
        }
        value.focusKeyActions = element.focusKeyActions.map { ($0.key, scoped($0.destination)) }
        if let id = value.submitID { value.submitID = scoped(element.localActivationIDs[id] ?? id) }
        func scopeActivation(_ id: String) -> String {
            guard let local = element.localActivationIDs[id] ?? (id == element.activationControlID ? id : nil) else { return id }
            return scoped(local)
        }
        value.scopeKeyActions = element.scopeKeyActions.map { binding in
            let action: UIAction? = switch binding.action {
            case let .activated(id): .activated(scopeActivation(id))
            case let .selectionChanged(id, selection) where id == element.controlID: .selectionChanged(scoped(id), selection)
            default: binding.action
            }
            return (binding.key, action)
        }
        value.unavailableActionIDs = Set(element.unavailableActionIDs.map(scopeActivation))
        value.keyActions = value.keyActions.map { binding in
            (binding.key, scoped(element.localActivationIDs[binding.actionID] ?? binding.actionID), binding.hint)
        }
        for behavior in element.behaviors {
            let event: ElementBehaviorEvent
            let id: String
            if behavior.event == .focus {
                event = .focus
                id = ""
            } else if behavior.event == .submit {
                event = .activate
                id = scoped("@submit:" + behavior.controlID)
                value.submitID = id
            } else {
                event = behavior.event
                id = scoped(behavior.controlID)
            }
            var registration = behavior
            if behavior.acceptsActivationObservers, let observers = element.activationObservers {
                registration.beforeInvoke.append(contentsOf: observers)
            }
            owner.registrations[BehaviorAddress(event: event, id: id)] = registration
        }
        value.behaviors.removeAll()
        value.activationObservers = nil
        return value
    }
}

/// Control addresses and declared callback actions are scoped; other payloads retain their application meaning.
private struct ScopedWidget: CustomWidget {
    let base: any CustomWidget
    let id: String?
    let actions: [String: String]
    var isFocusable: Bool {
        base.isFocusable
    }

    func measure(context: WidgetMeasureContext) -> WidgetSize {
        base.measure(context: context)
    }

    func draw(in canvas: inout Canvas, context: WidgetDrawContext) {
        base.draw(in: &canvas, context: context)
    }

    func mouseTarget(at mouse: MouseEvent, context: WidgetMouseContext) -> String? {
        base.mouseTarget(at: mouse, context: context)
    }

    func respond(to key: KeyEvent, context: WidgetEventContext) -> WidgetResponse {
        translate(base.respond(to: key, context: context))
    }

    func respond(to mouse: MouseEvent, context: WidgetMouseContext) -> WidgetResponse {
        translate(base.respond(to: mouse, context: context))
    }

    private func translate(_ result: WidgetResponse) -> WidgetResponse {
        guard case .action(let action) = result, let old = base.id, let id else { return result }
        switch action {
        case .selectionChanged(let control, let value) where control == old: return .action(.selectionChanged(id, value))
        case .textChanged(let control, let value) where control == old: return .action(.textChanged(id, value))
        case .activated(let action): return .action(.activated(actions[action] ?? (action == old ? id : action)))
        default: return result
        }
    }
}
