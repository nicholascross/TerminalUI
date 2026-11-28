import TerminalUICore

/// An assigned rectangle in the parent's content coordinates.
package struct ChildPlacement {
    package let node: LayoutNode
    package let rect: MouseRect

    init(node: LayoutNode, rect: MouseRect) {
        self.node = node
        self.rect = rect
    }
}

/// Allocation in content coordinates, independent of clipping and viewport translation.
package struct ContentPlacement {
    package let children: [ChildPlacement]
    package let unplaced: [LayoutNode]
    let nonparticipating: [LayoutNode]
    package let resize: StackResizeAllocation?
    package let resizeChildren: [LayoutNode]
    package let backdrop: ElementContainer.LayerPresentation.Backdrop?

    init(children: [ChildPlacement] = [], unplaced: [LayoutNode] = [],
                 resize: StackResizeAllocation? = nil, resizeChildren: [LayoutNode] = [],
                 backdrop: ElementContainer.LayerPresentation.Backdrop? = nil) {
        self.children = children
        self.unplaced = unplaced
        var excluded = unplaced
        for child in children {
            let content = child.rect.inset(by: child.node.element.insets)
            if content.width == 0 || content.height == 0 { excluded.append(child.node) }
        }
        nonparticipating = excluded
        self.resize = resize
        self.resizeChildren = resizeChildren
        self.backdrop = backdrop
    }

    func hasSameAssignments(as other: Self) -> Bool {
        children.count == other.children.count && zip(children, other.children).allSatisfy {
            $0.node === $1.node && $0.rect == $1.rect
        }
    }
}

package enum RepaintTarget: Equatable {
    case node(LayoutNode)
    case state(WidgetStateKey)

    package static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.node(left), .node(right)): left === right
        case let (.state(left), .state(right)): left == right
        default: false
        }
    }
}

/// Retains intrinsic measurements while a rebuilt element tree has the same layout inputs.
/// Custom widgets are measured anew when the tree is rebuilt because their state and theme can affect size.
package final class LayoutNode {
    package private(set) var element: Element
    package private(set) var children: [LayoutNode]
    package private(set) var mouse: MouseGeometry?
    /// A layout that can change paint order also supplies hit and overlap order.
    package var customPlacements: [ChildPlacement]? {
        guard case let .custom(strategy) = element.container?.layout,
              (strategy as? any ContainerLayout)?.hasOrderedDisjointPlacements != true else { return nil }
        return contentPlacement?.children
    }
    private(set) var contentPlacement: ContentPlacement? {
        didSet {
            let current = contentPlacement?.nonparticipating ?? []
            let previous = oldValue?.nonparticipating ?? []
            let omitted = !current.isEmpty
            let previouslyOmitted = !previous.isEmpty
            if omitted != previouslyOmitted { changeOmissionCount(by: omitted ? 1 : -1) }
            if current.count != previous.count || zip(current, previous).contains(where: { $0 !== $1 }) {
                statistics.placementOmissionRevision &+= 1
            }
        }
    }
    private final class PointerOccurrence {}
    private var occurrence: PointerOccurrence?
    private weak var parent: LayoutNode?
    private var omittingLayouts = 0
    private var hasNavigationParticipants = false
    private var requiresParticipationPlacement = false
    private var participationSize: WidgetSize?
    var damageBaseline: ContentPlacement?
    private var placementSize: WidgetSize?
    package private(set) var resizeAllocation: StackResizeAllocation?
    let statistics: RenderingStatistics
    private var measurements: [Int: WidgetSize] = [:]
    private var proposals: [LayoutProposal: WidgetSize] = [:]
    private var widthPreference: LayoutPreference?
    private var heightPreference: LayoutPreference?

    package init(_ element: Element, statistics: RenderingStatistics = RenderingStatistics()) {
        self.element = element
        self.statistics = statistics
        statistics.metrics.reconciliations += 1
        children = element.children.map { LayoutNode($0, statistics: statistics) }
        for child in children { child.parent = self }
        updateNavigationRequirements()
    }

    @discardableResult
    package func update(_ next: Element) -> Bool {
        if case let .boundary(old, _) = element.kind,
           case let .boundary(new, _) = next.kind, old == new { return false }
        statistics.metrics.reconciliations += 1
        if occurrence != nil, element.pointerIdentity != next.pointerIdentity { occurrence = nil }
        mouse = nil
        contentPlacement = nil
        placementSize = nil
        participationSize = nil
        damageBaseline = nil
        var changed = !hasSameMeasurement(as: next)
        let nextChildren = next.children
        var keyed: [String: LayoutNode] = [:]
        for child in children {
            if case let .boundary(boundary, _) = child.element.kind { keyed[boundary.identity] = child }
        }
        var reconciled: [LayoutNode] = []
        for (index, nextChild) in nextChildren.enumerated() {
            let retained: LayoutNode?
            if case let .boundary(boundary, _) = nextChild.kind {
                retained = keyed[boundary.identity]
            } else if children.indices.contains(index), case .boundary = children[index].element.kind {
                retained = nil
            } else {
                retained = children.indices.contains(index) ? children[index] : nil
            }
            if let retained {
                if retained.update(nextChild) { changed = true }
                reconciled.append(retained)
            } else {
                let child = LayoutNode(nextChild, statistics: statistics)
                child.parent = self
                reconciled.append(child)
                changed = true
            }
        }
        if changed || children.count != reconciled.count {
            let reused = Set(reconciled.map(ObjectIdentifier.init))
            for child in children where !reused.contains(ObjectIdentifier(child)) {
                changeOmissionCount(by: -child.omittingLayouts)
                child.parent = nil
            }
        }
        if children.count != reconciled.count || zip(children, reconciled).contains(where: { $0 !== $1 }) { changed = true }
        children = reconciled
        element = next
        updateNavigationRequirements()
        if changed {
            measurements.removeAll(keepingCapacity: true)
            proposals.removeAll(keepingCapacity: true)
            widthPreference = nil
            heightPreference = nil
        }
        return changed
    }

    private func updateNavigationRequirements() {
        guard element.isVisible else {
            hasNavigationParticipants = false
            requiresParticipationPlacement = false
            return
        }
        let descendantsNavigate = children.contains(where: \.hasNavigationParticipants)
        requiresParticipationPlacement = descendantsNavigate
        hasNavigationParticipants = descendantsNavigate || element.focusableControlID != nil
            || !element.scopeKeyActions.isEmpty || element.modalID != nil || element.focusDelegation != nil
            || element.isTextSelectable || element.visibilityID != nil
    }

    /// Resolve the assignments needed for navigation even when a positive-sized branch is clipped.
    package func resolveParticipation(at size: WidgetSize, using content: (LayoutNode, WidgetSize) -> ContentPlacement) {
        guard requiresParticipationPlacement, participationSize != size, size.width > 0, size.height > 0 else { return }
        let placed = content(self, size)
        for child in placed.children where child.node.requiresParticipationPlacement {
            child.node.resolveParticipation(at: child.rect.inset(by: child.node.element.insets).size, using: content)
        }
        participationSize = size
    }

    func measurement(at width: Int) -> WidgetSize? {
        measurements[width]
    }

    func remember(_ size: WidgetSize, at width: Int) {
        // A node can be proposed several widths by rows, panels and alignment.
        if measurements.count >= 4 { measurements.removeAll(keepingCapacity: true) }
        measurements[width] = size
    }

    func measurement(for proposal: LayoutProposal) -> WidgetSize? { proposals[proposal] }

    func preference(vertical: Bool) -> LayoutPreference? { vertical ? heightPreference : widthPreference }

    func remember(_ preference: LayoutPreference, vertical: Bool) {
        if vertical { heightPreference = preference } else { widthPreference = preference }
    }

    func placement(at size: WidgetSize) -> ContentPlacement? {
        placementSize == size ? contentPlacement : nil
    }

    func remember(_ placement: ContentPlacement, at size: WidgetSize) {
        placementSize = size
        contentPlacement = placement
    }

    private func changeOmissionCount(by delta: Int) {
        guard delta != 0 else { return }
        omittingLayouts += delta
        parent?.changeOmissionCount(by: delta)
    }

    /// Identity for a compatible interactive occurrence. No storage or navigation is available from it.
    package func pointerOccurrence() -> AnyObject {
        if let occurrence { return occurrence }
        let token = PointerOccurrence()
        occurrence = token
        return token
    }

    package func isPointerOccurrence(_ token: AnyObject) -> Bool { occurrence === token }

    package func clearGeometry() {
        mouse = nil
        damageBaseline = nil
    }

    /// The terminal bounds are viewport coordinates. Only ordinary containers cache
    /// assignments at the visible size. Scrolling content has its own allocation.
    package func beginPlacement(contentSize size: WidgetSize) {
        if element.viewport == nil, let placementSize, placementSize != size { contentPlacement = nil }
    }

    package func publishGeometry(bounds: MouseRect, clip: MouseRect, enabled: Bool) {
        mouse = MouseGeometry(bounds: bounds, clip: clip, enabled: enabled)
    }

    /// A local input refresh preserves the placed bounds and their effective clip.
    package func publishSurfaceInput(_ input: SurfaceInputGeometry?) {
        mouse?.surface = input
    }

    package func publishResizeHandles(_ handles: [PlacedResizeHandle], allocation: StackResizeAllocation) {
        if !handles.isEmpty { mouse?.resize = StackResizeGeometry(allocation: allocation, handles: handles) }
    }

    /// Until assignments resolve, the declaration provisionally admits its children.
    package func admits(_ child: LayoutNode) -> Bool {
        contentPlacement?.nonparticipating.contains(where: { $0 === child }) != true
    }

    /// Project the current admissions onto a declaration supplied by the caller. Keeping the
    /// slots preserves focus delegation indices. Clipping never changes an admission.
    package func navigationProjection(of declaration: Element) -> Element? {
        guard omittingLayouts > 0 else { return nil }
        let declaredChildren = declaration.children
        guard !children.isEmpty, children.count == declaredChildren.count else { return nil }
        let matches: Bool
        switch (declaration.kind, element.kind) {
        case let (.container(declared), .container(current)):
            matches = declared.declarationIdentity === current.declarationIdentity
        case let (.boundary(declared, _), .boundary(current, _)):
            matches = declared == current
        default:
            matches = false
        }
        let unplaced = matches ? Set(contentPlacement?.nonparticipating.map(ObjectIdentifier.init) ?? []) : []
        var projected: [Element]?
        for (index, node) in children.enumerated() where declaredChildren[index].isVisible {
            var replacement: Element
            if unplaced.contains(ObjectIdentifier(node)) {
                replacement = declaredChildren[index]
                replacement.isVisible = false
            } else if let descendant = node.navigationProjection(of: declaredChildren[index]) {
                replacement = descendant
            } else {
                continue
            }
            if projected == nil { projected = declaredChildren }
            projected?[index] = replacement
        }
        guard let projected else { return nil }
        var result = declaration
        switch result.kind {
        case var .container(container):
            container.children = projected
            result.kind = .container(container)
        case let .boundary(boundary, _): result.kind = .boundary(boundary, projected[0])
        default: return nil
        }
        return result
    }

    /// Invalidate measurement and allocation along the affected path.
    @discardableResult
    package func invalidateLayout(at node: LayoutNode? = nil) -> Bool {
        if let node {
            guard let path = path(to: node) else { return false }
            invalidateLayout(along: path, endingAt: node)
        } else {
            invalidateAllocation()
            for child in children { child.invalidateLayout() }
        }
        return true
    }

    /// Install a live resize allocation and retire measurements and assignments on its path together.
    package func applyResize(_ allocation: StackResizeAllocation?, to node: LayoutNode) -> Bool {
        guard let path = path(to: node) else { return false }
        node.resizeAllocation = allocation
        invalidateLayout(along: path, endingAt: node)
        return true
    }

    private func invalidateLayout(along path: [LayoutNode], endingAt node: LayoutNode) {
        for ancestor in path { ancestor.invalidateAllocation() }
    }

    private func invalidateAllocation() {
        if damageBaseline == nil { damageBaseline = contentPlacement }
        participationSize = nil
        measurements.removeAll(keepingCapacity: true)
        proposals.removeAll(keepingCapacity: true)
        widthPreference = nil
        heightPreference = nil
        placementSize = nil
    }

    private func path(to node: LayoutNode) -> [LayoutNode]? {
        var path = [node]
        while let current = path.last, current !== self {
            guard let parent = current.parent else { return nil }
            path.append(parent)
        }
        return path.reversed()
    }

    package func invalidateMeasurements() {
        participationSize = nil
        measurements.removeAll(keepingCapacity: true)
        proposals.removeAll(keepingCapacity: true)
        widthPreference = nil
        heightPreference = nil
        placementSize = nil
        for child in children { child.invalidateMeasurements() }
    }

    func remember(_ size: WidgetSize, for proposal: LayoutProposal) {
        if proposals.count >= 8 { proposals.removeAll(keepingCapacity: true) }
        proposals[proposal] = size
    }

    package func node(with stateKey: WidgetStateKey) -> LayoutNode? {
        if element.stateKey == stateKey { return self }
        for child in children {
            if let match = child.node(with: stateKey) { return match }
        }
        return nil
    }

    /// Recompose enclosing surfaces and overlapping placements with the damaged child.
    package func repaintPath(to target: RepaintTarget) -> [LayoutNode]? {
        guard mouse != nil else { return nil }
        if case let .node(node) = target {
            if node === self { return [self] }
            guard let path = path(to: node), path.allSatisfy({ $0.mouse != nil }) else { return nil }
            for (index, pair) in zip(path, path.dropFirst()).enumerated() {
                let (parent, child) = pair
                if let placements = parent.customPlacements {
                    guard let placement = placements.first(where: { $0.node === child }) else { return nil }
                    if parent.overlapsSibling(placement, among: placements) { return Array(path.prefix(index + 1)) }
                }
                if parent.element.container?.repaintAsUnit == true { return Array(path.prefix(index + 1)) }
            }
            return path
        }
        return repaintPathToState(target)
    }

    private func repaintPathToState(_ target: RepaintTarget) -> [LayoutNode]? {
        guard mouse != nil else { return nil }
        if case let .state(key) = target, key == element.stateKey { return [self] }
        if let placements = customPlacements {
            for child in placements {
                guard let path = child.node.repaintPathToState(target) else { continue }
                return overlapsSibling(child, among: placements) || element.container?.repaintAsUnit == true ? [self] : [self] + path
            }
            return nil
        }
        for child in children {
            guard let path = child.repaintPathToState(target) else { continue }
            return element.container?.repaintAsUnit == true ? [self] : [self] + path
        }
        return nil
    }

    private func overlapsSibling(_ child: ChildPlacement, among placements: [ChildPlacement]) -> Bool {
        placements.contains { sibling in
            guard sibling.node !== child.node else { return false }
            let intersection = child.rect.intersecting(sibling.rect)
            return intersection.width > 0 && intersection.height > 0
        }
    }

    private func hasSameMeasurement(as next: Element) -> Bool {
        guard element.isVisible == next.isVisible, element.isEnabled == next.isEnabled,
              element.widthRule == next.widthRule, element.heightRule == next.heightRule,
              element.insets == next.insets, element.isSpacer == next.isSpacer,
              element.layoutWidth == next.layoutWidth, element.layoutHeight == next.layoutHeight,
              element.layoutResize == next.layoutResize,
              element.hasExplicitWidth == next.hasExplicitWidth, element.hasExplicitHeight == next.hasExplicitHeight else { return false }
        switch (element.kind, next.kind) {
        case let (.surface(old), .surface(new)):
            return old.content.hasSameMeasurement(as: new.content)
        case (.boundary, .boundary): return true
        case let (.container(old), .container(new)):
            guard old.viewport?.decoration?.width == new.viewport?.decoration?.width,
                  old.decorationInsets == new.decorationInsets else { return false }
            switch (old.layout, new.layout) {
            case (.fill, .fill): return true
            case let (.custom(old), .custom(new)):
                guard type(of: old) == type(of: new), let key = (old as? any ContainerLayout)?.measurementKey else { return false }
                return key == (new as? any ContainerLayout)?.measurementKey
            case (.overlay, .overlay): return true
            default: return false
            }
        default: return false
        }
    }
}

private extension Element {
    var pointerIdentity: WidgetStateKey? {
        if case let .surface(surface) = kind { return surface.identity }
        return nil
    }
}
