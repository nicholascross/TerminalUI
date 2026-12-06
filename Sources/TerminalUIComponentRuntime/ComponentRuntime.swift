import Foundation
import TerminalUICore

struct LocalIdentity: Hashable {
    let path: [CompositionAddress]
    let type: ObjectIdentifier
}

fileprivate struct ObservedFocusValue: Equatable {
    let type: ObjectIdentifier
    let value: AnyHashable?
}

private struct FocusSelection: Equatable {
    var value: ViewID?
    var scopes: [String] = []
}

@MainActor
final class MountedComponent {
    let identity: String
    weak var parent: MountedComponent?
    var descriptor: (any ComponentDescriptor)?
    var envelope: Element = .spacer()
    var state: [String: any AnyStateSlot] = [:]
    var tasks: [String: Task<Void, Never>] = [:]
    var frameSchedule: FrameSchedule?
    var dependencies: [ObjectIdentifier: any AnyStateSlot] = [:]
    var children: [LocalIdentity: MountedComponent] = [:]
    var orderedChildren: [MountedComponent] = []
    var order = 0
    var focusChildren: [MountedComponent] = []
    var content: Element = .spacer()
    var output: Element = .spacer()
    var revision: UInt64 = 0
    var contentRevision: UInt64 = 0
    var envelopeObserverCount = 0
    var registrations: [BehaviorAddress: ElementBehavior] = [:]
    var actionHandlers: [@MainActor (UIAction) -> Bool] = []
    var localIDs: [String: String] = [:]
    var actionIDs: [String: String] = [:]
    var focusTargets: [(value: ViewID, id: String)] = []
    var focusValueObservers: [FocusValueObserver] = []
    fileprivate var observedFocusValues: [Int: ObservedFocusValue] = [:]

    var participatesInFocus: Bool {
        !focusTargets.isEmpty || !focusValueObservers.isEmpty || !focusChildren.isEmpty
            || registrations[BehaviorAddress(event: .focus, id: "")] != nil
    }

    init(identity: String, parent: MountedComponent?, descriptor: (any ComponentDescriptor)? = nil) {
        self.identity = identity
        self.parent = parent
        self.descriptor = descriptor
    }

    func unsubscribe() {
        for slot in dependencies.values {
            slot.subscribers.remove(identity)
        }
        dependencies.removeAll()
    }

    func unmount(driver: UpdateDriver) {
        if descriptor != nil { driver.metrics.unmounts += 1 }
        driver.dirty.remove(identity)
        driver.mounts.removeValue(forKey: identity)
        unsubscribe()
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        frameSchedule?.cancel()
        frameSchedule = nil
        for slot in state.values {
            slot.detach()
        }
        state.removeAll()
        for child in orderedChildren {
            child.unmount(driver: driver)
        }
        children.removeAll()
        orderedChildren.removeAll()
        focusChildren.removeAll()
        registrations.removeAll()
        actionHandlers.removeAll()
        localIDs.removeAll()
        actionIDs.removeAll()
        focusTargets.removeAll()
        focusValueObservers.removeAll()
        observedFocusValues.removeAll()
        content = .spacer()
        output = .spacer()
    }
}

struct BehaviorAddress: Hashable {
    let event: ElementBehaviorEvent
    let id: String
}

/// A terminal-independent mounted tree, dependency tracker and synchronous consistency barrier.
@MainActor
package final class ComponentRuntime {
    package typealias Scheduler = @MainActor (@escaping @MainActor () -> Void) -> Void

    private let root = MountedComponent(identity: UUID().uuidString, parent: nil)
    private let makeRoot: () -> Element
    private let driver: UpdateDriver
    private var initialized = false
    private var invalidated = false
    private var currentFocus: ScopedFocusTarget?
    private var focusSelection: StateSlot<FocusSelection>?
    private var shortcutHintsSlot: StateSlot<String>?
    private var currentTerminalSize = TerminalSize(columns: 0, rows: 0)
    private var terminalSizeSlot: StateSlot<TerminalSize>?
    private var generation: UInt64 = 0
    private var dirtyChildren: [String: [MountedComponent]] = [:]
    private var rebuildingRoot = false
    package private(set) var revision: UInt64 = 0
    package var hasPendingUpdates: Bool {
        !initialized || invalidated || !driver.dirty.isEmpty
    }

    package var hasPendingFrame: Bool {
        driver.transactionDepth == 0 && !driver.pendingFrames.isEmpty
    }

    package func prepareFrame() {
        guard hasPendingFrame else { return }
        let now = ContinuousClock.now
        let pending = driver.pendingFrames
        driver.pendingFrames.removeAll()
        for schedule in pending.values { schedule.prepare(at: now) }
    }

    package var metrics: ComponentMetrics {
        driver.metrics
    }

    package init(
        makeRoot: @escaping () -> Element,
        schedule: @escaping Scheduler,
        diagnostic: @escaping @MainActor (String) -> Void,
    ) {
        self.makeRoot = makeRoot
        driver = UpdateDriver(schedule: schedule, diagnostic: diagnostic)
    }

    package func connect(application: any ApplicationServices, requestUpdate: @escaping () -> Void) {
        driver.applicationServices = application
        driver.wake = requestUpdate
    }

    package func invalidate() {
        invalidated = true
        driver.requestFlush()
    }

    /// Writes take effect immediately. Resolution and output wait until the outermost transaction exits.
    package func transaction<Result>(_ work: () throws -> Result) rethrows -> Result {
        try driver.transaction(work)
    }

    package var terminalSize: TerminalSize {
        let slot = terminalSizeSlot ?? StateSlot(currentTerminalSize, driver: driver, equals: ==)
        terminalSizeSlot = slot
        return slot.read()
    }

    package func sizeDidChange(_ size: TerminalSize) {
        currentTerminalSize = size
        terminalSizeSlot?.write(size)
    }

    package func resolve(invalidateRoot: Bool = false) -> Element {
        // A transaction permits the first mount and defers any pending invalidation.
        let canRebuild = driver.transactionDepth == 0
        if !canRebuild, initialized { return root.output }
        let rebuildRoot = canRebuild && (invalidateRoot || invalidated)
        if canRebuild { invalidated = false }
        driver.consume()
        let previousRevision = revision
        rebuildingRoot = rebuildRoot
        var marked: Set<String> = []
        for id in driver.dirty {
            var record = driver.mounts[id] ?? (id == root.identity ? root : nil)
            while let current = record, marked.insert(current.identity).inserted, let parent = current.parent {
                dirtyChildren[parent.identity, default: []].append(current)
                record = parent
            }
        }
        if rebuildRoot || !initialized {
            evaluate(root)
            initialized = true
            revision &+= 1
        } else if refresh(root) {
            revision &+= 1
        }
        rebuildingRoot = false
        dirtyChildren.removeAll(keepingCapacity: true)
        if revision != previousRevision {
            focusSelection?.write(currentFocusSelection())
            shortcutHintsSlot?.write(currentShortcutHints())
            for notify in focusValueNotifications(root) { notify() }
        }
        return root.output
    }

    private func evaluate(_ record: MountedComponent) {
        record.unsubscribe()
        record.registrations.removeAll()
        record.actionHandlers.removeAll()
        record.localIDs.removeAll()
        record.actionIDs.removeAll()
        record.focusTargets.removeAll()
        record.focusValueObservers = record.envelope.focusValueObservers
        record.envelopeObserverCount = record.focusValueObservers.count
        driver.dirty.remove(record.identity)
        let raw: Element
        if let descriptor = record.descriptor {
            driver.metrics.bodyEvaluations += 1
            driver.evaluating = record
            raw = UIEvaluationPhase.perform("component body evaluation") {
                descriptor.body(context: MountContext(record: record, driver: driver))
            }
            driver.evaluating = nil
        } else {
            driver.evaluating = record
            raw = UIEvaluationPhase.perform("component body evaluation") { makeRoot() }
            driver.evaluating = nil
        }
        var nextChildren: [LocalIdentity: MountedComponent] = [:]
        var order: [MountedComponent] = []
        let decorated = record.envelope.deferredModifiers.reduce(raw) { $0.applyingDeferredModifier($1) }
        record.content = mount(decorated, owner: record, path: [], next: &nextChildren, order: &order)
        for (id, old) in record.children where nextChildren[id] == nil {
            old.unmount(driver: driver)
        }
        record.children = nextChildren
        record.orderedChildren = order
        record.observedFocusValues = record.observedFocusValues.filter { $0.key < record.focusValueObservers.count }
        revise(record)
    }

    private func mount(
        _ element: Element,
        owner: MountedComponent,
        path: [CompositionAddress],
        next: inout [LocalIdentity: MountedComponent],
        order: inout [MountedComponent],
    ) -> Element {
        let path = element.compositionPath ?? path
        if case .component(let descriptor) = element.kind {
            let local = LocalIdentity(path: path, type: descriptor.componentType)
            let child: MountedComponent
            var retainsBody = false
            if let old = owner.children[local] {
                child = old
                if !rebuildingRoot, element.deferredModifiers.isEmpty, old.envelope.deferredModifiers.isEmpty,
                   let previous = old.descriptor, !driver.dirty.contains(old.identity) {
                    retainsBody = UIEvaluationPhase.perform("component input comparison") {
                        descriptor.hasSameInputs(as: previous)
                    }
                }
            } else {
                generation &+= 1
                driver.metrics.mounts += 1
                child = MountedComponent(identity: root.identity + "/" + String(generation), parent: owner, descriptor: descriptor)
                driver.mounts[child.identity] = child
            }
            driver.metrics.componentReconciliations += 1
            child.descriptor = descriptor
            child.envelope = element
            if element.viewID != nil { child.envelope.visibilityID = child.identity + "/@view" }
            next[local] = child
            child.order = order.count
            order.append(child)
            if retainsBody {
                // The incoming envelope and observers are current even when the body can be reused.
                child.focusValueObservers.replaceSubrange(0..<child.envelopeObserverCount, with: element.focusValueObservers)
                if child.envelopeObserverCount != element.focusValueObservers.count { child.observedFocusValues.removeAll() }
                child.envelopeObserverCount = element.focusValueObservers.count
                if !refresh(child) { publish(child) }
            } else {
                evaluate(child)
            }
            return child.output
        }
        var value = scope(element, owner: owner)
        value = value.replacingChildren(
            element.children.enumerated().map { index, child in
                mount(child, owner: owner, path: path + [.slot(index)], next: &next, order: &order)
            })
        return value
    }

    @discardableResult
    private func refresh(_ record: MountedComponent) -> Bool {
        if driver.dirty.contains(record.identity) {
            evaluate(record)
            return true
        }
        guard let affected = dirtyChildren[record.identity] else { return false }
        var replacements: [String: Element] = [:]
        for child in affected.sorted(by: { $0.order < $1.order }) where refresh(child) {
            replacements[child.identity] = child.output
        }
        guard !replacements.isEmpty else { return false }
        func replace(_ value: Element) -> Element {
            if case .boundary(let boundary, _) = value.kind {
                if let replacement = replacements[boundary.identity] { return replacement }
                return value
            }
            let indices = value.childIndices(for: .component)
            guard !indices.isEmpty else { return value }
            var children = value.children
            for index in indices { children[index] = replace(children[index]) }
            return value.replacingChildren(children)
        }
        record.content = replace(record.content)
        revise(record)
        return true
    }

    private func revise(_ record: MountedComponent) {
        record.focusChildren = record.orderedChildren.filter(\.participatesInFocus)
        record.contentRevision &+= 1
        publish(record)
    }

    private func publish(_ record: MountedComponent) {
        record.revision &+= 1
        if record.descriptor == nil {
            record.output = record.content
        } else {
            let boundary = ComponentBoundary(identity: record.identity, revision: record.revision, contentRevision: record.contentRevision)
            record.output = record.envelope.resolvedBoundary(boundary, body: record.content)
        }
    }

    package func focusDidChange(_ target: ScopedFocusTarget?) {
        currentFocus = target
        focusSelection?.write(currentFocusSelection())
        shortcutHintsSlot?.write(currentShortcutHints())
        let address = BehaviorAddress(event: .focus, id: "")
        func handlers(_ record: MountedComponent) -> [ElementBehavior] {
            let own = record.registrations[address].map { [$0] } ?? []
            return own + record.focusChildren.flatMap(handlers)
        }
        // A callback may resolve new output. Snapshot registrations and values before delivery.
        let raw = handlers(root)
        let typed = focusValueNotifications(root)
        for handler in raw { handler.invoke(target?.engineID) }
        for notify in typed { notify() }
    }

    private func focusValueNotifications(_ record: MountedComponent) -> [@MainActor () -> Void] {
        let targets = record.focusValueObservers.isEmpty ? [] : focusRecords(from: record).flatMap(\.focusTargets)
        var notifications: [@MainActor () -> Void] = []
        for (index, observer) in record.focusValueObservers.enumerated() {
            let value = targets.first {
                $0.id == currentFocus?.engineID && $0.value.type == observer.valueType
            }?.value.value
            let observed = ObservedFocusValue(type: observer.valueType, value: value)
            guard record.observedFocusValues[index] != observed else { continue }
            record.observedFocusValues[index] = observed
            notifications.append { [weak record] in
                // An earlier callback can unmount this observer or request newer focus.
                guard record?.observedFocusValues[index] == observed else { return }
                observer.invoke(value)
            }
        }
        return notifications + record.focusChildren.flatMap(focusValueNotifications)
    }

    package func handle(_ action: UIAction) -> Bool {
        let event: ElementBehaviorEvent
        let id: String
        let payload: String?
        switch action {
        case .textChanged(let control, let value):
            event = .text
            id = control
            payload = value
        case .selectionChanged(let control, let value):
            event = .selection
            id = control
            payload = value
        case .activated(let control):
            event = .activate
            id = control
            payload = nil
        case .dismissRequested(let control):
            event = .dismiss
            id = control
            payload = nil
        default: return dispatchFallback(action, id: nil)
        }
        func dispatch(_ record: MountedComponent) -> Bool {
            if let handler = record.registrations[BehaviorAddress(event: event, id: id)] {
                for observe in handler.beforeInvoke { observe() }
                handler.invoke(payload)
                if handler.requiresRefresh {
                    driver.dirty.insert(record.identity)
                    driver.requestFlush()
                }
                return true
            }
            return record.orderedChildren.contains(where: dispatch)
        }
        if dispatch(root) { return true }
        return dispatchFallback(action, id: id)
    }

    private func dispatchFallback(_ action: UIAction, id: String?) -> Bool {
        let ownerID = id ?? currentFocus?.engineID
        func owner(_ record: MountedComponent) -> MountedComponent? {
            if let ownerID, record.actionIDs[ownerID] != nil { return record }
            return record.orderedChildren.lazy.compactMap { owner($0) }.first
        }
        var record: MountedComponent? = owner(root) ?? (root.orderedChildren.count == 1 ? root.orderedChildren.first : root)
        let local = unscoped(action)
        while let current = record {
            if current.actionHandlers.reversed().contains(where: { $0(local) }) { return true }
            record = current.parent
        }
        return false
    }

    package func unscoped(_ action: UIAction) -> UIAction {
        var ids: [String: String] = [:]
        func collect(_ record: MountedComponent) {
            ids.merge(record.actionIDs) { _, new in new }
            for child in record.orderedChildren {
                collect(child)
            }
        }
        collect(root)
        switch action {
        case .textChanged(let id, let value): return .textChanged(ids[id] ?? id, value)
        case .selectionChanged(let id, let value): return .selectionChanged(ids[id] ?? id, value)
        case .activated(let id): return .activated(ids[id] ?? id)
        case .dismissRequested(let id): return .dismissRequested(ids[id] ?? id)
        default: return action
        }
    }

    private func records(from start: MountedComponent) -> [MountedComponent] {
        [start] + start.orderedChildren.flatMap { records(from: $0) }
    }

    private func focusRecords(from start: MountedComponent) -> [MountedComponent] {
        [start] + start.focusChildren.flatMap { focusRecords(from: $0) }
    }

    private func lookupRoot(_ scope: ViewScope?) -> MountedComponent? {
        if let scope { return records(from: root).first { $0.identity == scope.identity } }
        return root
    }

    private func currentFocusSelection() -> FocusSelection {
        for record in focusRecords(from: root) {
            guard let value = record.focusTargets.first(where: { $0.id == currentFocus?.engineID })?.value else { continue }
            var scopes: [String] = []
            var ancestor: MountedComponent? = record
            while let current = ancestor {
                scopes.append(current.identity)
                ancestor = current.parent
            }
            return FocusSelection(value: value, scopes: scopes)
        }
        return FocusSelection()
    }

    package func focusedValue(of type: ObjectIdentifier, in scope: ViewScope?) -> AnyHashable? {
        // A read during evaluation subscribes to focus without reentering resolution.
        if driver.evaluating == nil { _ = resolve() }
        let selection = focusSelection ?? StateSlot(currentFocusSelection(), driver: driver, equals: ==)
        focusSelection = selection
        let focused = selection.read()
        if let scope, !focused.scopes.contains(scope.identity) { return nil }
        guard focused.value?.type == type else { return nil }
        return focused.value?.value
    }

    package var focusedShortcutHints: String {
        let slot = shortcutHintsSlot ?? StateSlot(currentShortcutHints(), driver: driver, equals: ==)
        shortcutHintsSlot = slot
        return slot.read()
    }

    private func currentShortcutHints() -> String {
        guard let id = currentFocus?.engineID else { return "" }
        func hints(in element: Element) -> String? {
            if element.controlID == id { return element.focusedShortcutHints }
            let children = element.children
            for index in element.childIndices(for: .navigation) {
                if let result = hints(in: children[index]) { return result }
            }
            return nil
        }
        return hints(in: root.output) ?? ""
    }

    package func focusTarget(value: ViewID, in scope: ViewScope?) -> ScopedFocusTarget? {
        guard let start = lookupRoot(scope) else { return nil }
        let matches = focusRecords(from: start).flatMap(\.focusTargets).filter { $0.value == value }
        guard matches.count <= 1 else {
            driver.diagnostic("Ambiguous focus target")
            return nil
        }
        return matches.first.map { ScopedFocusTarget(engineID: $0.id) }
    }

    package func scope(id: AnyHashable, in parent: ViewScope?) -> ViewScope? {
        guard let start = lookupRoot(parent) else { return nil }
        let matches = records(from: start).filter { $0.envelope.scopeID == id }
        guard matches.count <= 1 else {
            driver.diagnostic("Ambiguous view scope")
            return nil
        }
        return matches.first.map { ViewScope(identity: $0.identity) }
    }

    package func focusTarget(path: [AnyHashable], id: String, in scope: ViewScope? = nil) -> ScopedFocusTarget? {
        guard var record = lookupRoot(scope) else { return nil }
        func identifiedChildren(_ record: MountedComponent) -> [MountedComponent] {
            record.orderedChildren.flatMap { child in
                child.envelope.viewID == nil ? identifiedChildren(child) : [child]
            }
        }
        for id in path {
            let viewID = AnyHashable(ViewID(id))
            let matches = identifiedChildren(record).filter { $0.envelope.viewID == viewID }
            guard matches.count <= 1 else {
                driver.diagnostic("Ambiguous view ID path")
                return nil
            }
            guard let child = matches.first else { return nil }
            record = child
        }
        func controls(_ record: MountedComponent) -> [String] {
            let own = record.localIDs[id].map { [$0] } ?? []
            return own + record.orderedChildren.filter { $0.envelope.viewID == nil }.flatMap(controls)
        }
        let matches = controls(record)
        guard matches.count <= 1 else {
            driver.diagnostic("Ambiguous focus target")
            return nil
        }
        return matches.first.map { ScopedFocusTarget(engineID: $0) }
    }

    package func revealTarget(id: AnyHashable, in scope: ViewScope?) -> String? {
        guard let start = lookupRoot(scope) else { return nil }
        let matches = records(from: start).filter { $0.envelope.viewID == id }
        guard matches.count <= 1 else {
            driver.diagnostic("Ambiguous reveal target")
            return nil
        }
        guard let record = matches.first else { return nil }
        // Visibility on any primitive ancestor, including one outside the selected scope, applies.
        func visibleID(_ element: Element, visible: Bool) -> Bool {
            let visible = visible && element.isVisible
            if element.visibilityID == record.identity + "/@view" { return visible }
            let children = element.children
            return element.childIndices(for: .reveal).contains { visibleID(children[$0], visible: visible) }
        }
        return visibleID(root.output, visible: true) ? record.identity + "/@view" : nil
    }

    package func unmount() {
        root.unmount(driver: driver)
        driver.dirty.removeAll()
        driver.consume()
        initialized = false
        currentFocus = nil
        focusSelection?.detach()
        focusSelection = nil
        shortcutHintsSlot?.detach()
        shortcutHintsSlot = nil
        terminalSizeSlot?.detach()
        terminalSizeSlot = nil
    }
}
