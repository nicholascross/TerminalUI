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
package final class ContentPlacement {
    package let children: [ChildPlacement]
    let nonparticipating: [LayoutNode]
    package let resize: StackResizeAllocation?
    package let resizeChildren: [LayoutNode]
    package let backdrop: ElementContainer.LayerPresentation.Backdrop?
    private var spatialIndex: PlacementIndex?
    private let unplaced: [LayoutNode]

    init(children: [ChildPlacement] = [], unplaced: [LayoutNode] = [],
                 resize: StackResizeAllocation? = nil, resizeChildren: [LayoutNode] = [],
                 backdrop: ElementContainer.LayerPresentation.Backdrop? = nil) {
        self.children = children
        self.unplaced = unplaced
        var excluded = unplaced
        for (index, child) in children.enumerated() {
            child.node.allocationOrdinal = index
            let content = child.rect.inset(by: child.node.element.insets)
            if content.width == 0 || content.height == 0 { excluded.append(child.node) }
        }
        nonparticipating = excluded
        self.resize = resize
        self.resizeChildren = resizeChildren
        self.backdrop = backdrop
    }

    func index(reusing previous: ContentPlacement?, statistics: RenderingStatistics) {
        if let previous, hasSameAssignments(as: previous) {
            spatialIndex = previous.spatialIndex
        } else {
            spatialIndex = PlacementIndex(children)
            statistics.metrics.spatialIndexBuilds += 1
        }
    }

    package func ordinal(of child: LayoutNode) -> Int? {
        let index = child.allocationOrdinal
        return children.indices.contains(index) && children[index].node === child ? index : nil
    }

    package func intersecting(_ area: MouseRect, checks: inout Int) -> [Int] {
        spatialIndex?.intersecting(area, in: children, checks: &checks) ?? []
    }

    func excludes(_ node: LayoutNode) -> Bool {
        guard !nonparticipating.isEmpty else { return false }
        if let ordinal = ordinal(of: node) {
            let content = children[ordinal].rect.inset(by: node.element.insets)
            return content.width == 0 || content.height == 0
        }
        return unplaced.contains { $0 === node }
    }

    func hasSameAssignments(as other: ContentPlacement) -> Bool {
        if self === other || (spatialIndex != nil && spatialIndex === other.spatialIndex) { return true }
        return children.count == other.children.count && zip(children, other.children).allSatisfy {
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
    package private(set) var publishedChildren: PublishedChildGeometry?
    /// A reverse lookup in the current allocation. The allocation still verifies the child identity.
    fileprivate var allocationOrdinal = -1
    /// Layouts without an order/disjointness guarantee may need sibling recomposition.
    package var checksPlacementOverlap: Bool {
        guard case let .custom(strategy) = element.container?.layout else { return false }
        return (strategy as? any ContainerLayout)?.hasOrderedDisjointPlacements != true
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
    private var participationChildren: [Int] = []
    private var participationSize: WidgetSize?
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
    package func update(_ next: Element, onDamage: (LayoutNode) -> Void = { _ in }) -> Bool {
        reconcile(next, onDamage: onDamage).sizing
    }

    private struct Change {
        var sizing = false
        var participation = false
        var resize = false
        var damage = false
    }

    private func reconcile(_ next: Element, onDamage: (LayoutNode) -> Void) -> Change {
        if case let .boundary(old, _) = element.kind,
           case let .boundary(new, _) = next.kind, old == new { return Change() }
        statistics.metrics.reconciliations += 1
        if occurrence != nil, element.pointerIdentity != next.pointerIdentity { occurrence = nil }
        let previous = element
        let sameContent: Bool
        if case let .boundary(old, _) = previous.kind, case let .boundary(new, _) = next.kind {
            sameContent = old.identity == new.identity && old.contentRevision == new.contentRevision
        } else {
            sameContent = false
        }
        var sizing = !hasSameMeasurement(as: next)
        var allocation = !hasSamePlacementPolicy(as: next)
        var damage = !hasSameLocalComposition(as: next) || allocation
        var descendantDamage = false
        var participation = false
        var resize = previous.layoutResize != next.layoutResize
            || previous.insets != next.insets || previous.container?.decorationInsets != next.container?.decorationInsets
        let nextChildren = next.children
        if !sameContent && (!children.isEmpty || !nextChildren.isEmpty) {
            var keyed: [String: LayoutNode] = [:]
            for index in previous.childIndices(for: .component) {
                let child = children[index]
                if case let .boundary(boundary, _) = child.element.kind { keyed[boundary.identity] = child }
            }
            var reconciled: [LayoutNode] = []
            var reordered = children.count != nextChildren.count
            for (index, nextChild) in nextChildren.enumerated() {
                let atIndex = children.indices.contains(index) ? children[index] : nil
                let retained: LayoutNode?
                if case let .boundary(boundary, _) = nextChild.kind {
                    retained = keyed[boundary.identity]
                } else if let atIndex, !atIndex.element.isComponentBoundary {
                    retained = atIndex
                } else {
                    retained = nil
                }
                if let retained {
                    let old = retained.element
                    let change = retained.reconcile(nextChild, onDamage: onDamage)
                    if change.sizing || change.resize {
                        sizing = sizing || (measuresChild(at: index) && !next.hasFixedOuterSize)
                        allocation = allocation || allocationMeasuresChild(at: index, in: next)
                        if next.viewport != nil && measuresChild(at: index) { damage = true }
                    }
                    if old.insets != nextChild.insets || old.isVisible != nextChild.isVisible
                        || (index == 1 && old.layerPresentation !== nextChild.layerPresentation) {
                        allocation = true
                        damage = true
                    }
                    descendantDamage = descendantDamage || change.damage
                    participation = participation || change.participation
                    resize = resize || (next.isComponentBoundary && change.resize)
                    reordered = reordered || retained !== atIndex
                    reconciled.append(retained)
                } else {
                    let child = LayoutNode(nextChild, statistics: statistics)
                    child.parent = self
                    reconciled.append(child)
                    reordered = true
                }
            }
            if reordered {
                let reused = Set(reconciled.map(ObjectIdentifier.init))
                for child in children where !reused.contains(ObjectIdentifier(child)) {
                    child.retireGeometry()
                    changeOmissionCount(by: -child.omittingLayouts)
                    child.parent = nil
                }
                sizing = sizing || !next.hasFixedOuterSize
                allocation = true
                damage = true
                resize = resize || next.isComponentBoundary
            }
            children = reconciled
        }
        element = next
        let previousParticipation = participationChildren
        updateNavigationRequirements()
        if sizing { discardMeasurements() }
        if allocation { discardPlacement() }
        participation = participation || allocation || sizing || resize || previousParticipation != participationChildren
        if participation { participationSize = nil }
        if mouse != nil, damage || (allocation && !descendantDamage) {
            onDamage(self)
            descendantDamage = true
        }
        return Change(sizing: sizing, participation: participation, resize: resize, damage: descendantDamage)
    }

    private func updateNavigationRequirements() {
        participationChildren = element.isVisible ? element.childIndices(for: [.navigation, .reveal, .selection]) : []
    }

    /// Resolve the assignments needed for navigation even when a positive-sized branch is clipped.
    package func resolveParticipation(at size: WidgetSize, using content: (LayoutNode, WidgetSize) -> ContentPlacement) {
        guard !participationChildren.isEmpty, participationSize != size, size.width > 0, size.height > 0 else { return }
        let placed = content(self, size)
        for index in participationChildren {
            let child = children[index]
            if let ordinal = placed.ordinal(of: child) {
                child.resolveParticipation(at: placed.children[ordinal].rect.inset(by: child.element.insets).size, using: content)
            }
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

    func remember(_ placement: ContentPlacement, at size: WidgetSize) -> ContentPlacement {
        placement.index(reusing: contentPlacement, statistics: statistics)
        placementSize = size
        contentPlacement = placement
        return placement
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
    }

    /// Retire only the branches that actually published geometry. A large allocation
    /// can have many more children than the previous frame visited.
    package func retireGeometry() {
        clearGeometry()
        retireChildGeometry()
    }

    package func retireChildGeometry() {
        let previous = publishedChildren
        publishedChildren = nil
        for child in previous?.live ?? [] { child.retireGeometry() }
    }

    package func publishChildGeometry(
        _ placement: ContentPlacement, origin: MouseRect, visiting children: [LayoutNode], target: LayoutNode?,
    ) {
        let previous = publishedChildren?.live ?? []
        var live = children.filter { $0.mouse != nil }
        if let target {
            // Partial repaint only replaces the geometry along its damage path.
            if live.isEmpty {
                live = previous.filter { $0 !== target }
                target.retireGeometry()
            } else if previous.contains(where: { $0 === target }) {
                live = previous
            } else if let ordinal = placement.ordinal(of: target) {
                live = previous
                let insertion = live.firstIndex { (placement.ordinal(of: $0) ?? Int.max) > ordinal } ?? live.endIndex
                live.insert(target, at: insertion)
            }
        } else {
            let ids = Set(live.map(ObjectIdentifier.init))
            for child in previous where !ids.contains(ObjectIdentifier(child)) { child.retireGeometry() }
        }
        publishedChildren = PublishedChildGeometry(placement: placement, origin: origin, live: live)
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
        contentPlacement?.excludes(child) != true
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
        var projected: [Element]?
        for index in declaration.childIndices(for: .navigation) {
            let node = children[index]
            var replacement: Element
            if matches, !admits(node) {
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
            invalidateLayout(along: path)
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
        invalidateLayout(along: path)
        return true
    }

    private func invalidateLayout(along path: [LayoutNode]) {
        guard let target = path.last else { return }
        target.invalidateAllocation()
        var sizing = !target.element.hasFixedOuterSize
        for (parent, child) in zip(path, path.dropFirst()).reversed() {
            parent.participationSize = nil
            guard sizing else { continue }
            let layout = parent.element.container?.layout ?? .fill
            if case .custom = layout {
                parent.discardPlacement()
            } else if case .overlay = layout, parent.children.last === child, child.element.layerPresentation != nil {
                parent.discardPlacement()
            }
            sizing = (parent.children.first === child || layout.isCustom) && !parent.element.hasFixedOuterSize
            if sizing { parent.discardMeasurements() }
        }
    }

    private func invalidateAllocation() {
        discardPlacement()
        participationSize = nil
        discardMeasurements()
    }

    private func discardPlacement() {
        placementSize = nil
    }

    private func discardMeasurements() {
        measurements.removeAll(keepingCapacity: true)
        proposals.removeAll(keepingCapacity: true)
        widthPreference = nil
        heightPreference = nil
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
        invalidateAllocation()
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
                if parent.checksPlacementOverlap, let placement = parent.contentPlacement {
                    guard let ordinal = placement.ordinal(of: child) else { return nil }
                    if parent.overlapsSibling(at: ordinal, in: placement) { return Array(path.prefix(index + 1)) }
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
        guard let publishedChildren else { return nil }
        for child in publishedChildren.live {
            guard let path = child.repaintPathToState(target) else { continue }
            if element.container?.repaintAsUnit == true { return [self] }
            if checksPlacementOverlap, let ordinal = publishedChildren.placement.ordinal(of: child),
               overlapsSibling(at: ordinal, in: publishedChildren.placement) { return [self] }
            return [self] + path
        }
        return nil
    }

    private func overlapsSibling(at ordinal: Int, in placement: ContentPlacement) -> Bool {
        let hits = placement.intersecting(placement.children[ordinal].rect, checks: &statistics.metrics.paintPlacementChecks)
        return hits.contains { $0 != ordinal }
    }

    private func hasSameMeasurement(as next: Element) -> Bool {
        guard element.isVisible == next.isVisible,
              element.widthRule == next.widthRule, element.heightRule == next.heightRule,
              element.insets == next.insets, element.isSpacer == next.isSpacer,
              element.layoutWidth == next.layoutWidth, element.layoutHeight == next.layoutHeight,
              element.layoutResize == next.layoutResize,
              element.hasExplicitWidth == next.hasExplicitWidth, element.hasExplicitHeight == next.hasExplicitHeight else { return false }
        switch (element.kind, next.kind) {
        case let (.surface(old), .surface(new)):
            return element.isEnabled == next.isEnabled && element.isTextSelectable == next.isTextSelectable
                && old.stateKey == new.stateKey && old.content.hasSameMeasurement(as: new.content)
        case (.boundary, .boundary): return true
        case let (.container(old), .container(new)):
            guard old.viewport?.decoration?.width == new.viewport?.decoration?.width,
                  old.decorationInsets == new.decorationInsets else { return false }
            switch (old.layout, new.layout) {
            case (.fill, .fill): return true
            case let (.custom(old), .custom(new)):
                guard type(of: old) == type(of: new), let key = old.measurementKey else { return false }
                return key == new.measurementKey
            case (.overlay, .overlay): return true
            default: return false
            }
        default: return false
        }
    }

    private func hasSamePlacementPolicy(as next: Element) -> Bool {
        let oldLayout = element.container?.layout ?? .fill
        let newLayout = next.container?.layout ?? .fill
        switch (oldLayout, newLayout) {
        case (.fill, .fill), (.overlay, .overlay):
            return true
        case let (.custom(old), .custom(new)):
            guard type(of: old) == type(of: new), element.alignment == next.alignment,
                  let key = old.placementKey else { return false }
            return key == new.placementKey
        default:
            return false
        }
    }

    private func hasSameLocalComposition(as next: Element) -> Bool {
        guard element.isVisible == next.isVisible, element.isEnabled == next.isEnabled,
              element.styleOverride == next.styleOverride, element.insets == next.insets,
              element.textRole == next.textRole, element.alignment == next.alignment,
              element.modalID == next.modalID else { return false }
        switch (element.kind, next.kind) {
        case (.boundary, .boundary): return true
        case let (.container(old), .container(new)):
            if old.viewport != nil || new.viewport != nil { return false }
            // An overlay's drawing policy is owned by its top layer.
            if old.layout.isOverlay || new.layout.isOverlay { return false }
            if old.decoration == nil && new.decoration == nil { return true }
            guard let key = old.decoration?.paintKey else { return false }
            return key == new.decoration?.paintKey
        default:
            return false
        }
    }

    private func measuresChild(at index: Int) -> Bool {
        element.container?.layout.isCustom == true || index == 0
    }

    private func allocationMeasuresChild(at index: Int, in next: Element) -> Bool {
        switch next.container?.layout ?? .fill {
        case .fill: return false
        case .custom: return true
        case .overlay: return index == 1 && next.children[index].layerPresentation != nil
        }
    }
}

private extension ElementContainer.Layout {
    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }
    var isOverlay: Bool {
        if case .overlay = self { return true }
        return false
    }
}

extension Element {
    /// Both raw and negotiated measurements are independent of descendants at these dimensions.
    var hasFixedOuterSize: Bool {
        guard case .fixed = widthRule, case .fixed = heightRule else { return false }
        switch (layoutWidth, layoutHeight) {
        case (.fixed, .fixed), (.fixed, .automatic), (.automatic, .fixed), (.automatic, .automatic): return true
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
