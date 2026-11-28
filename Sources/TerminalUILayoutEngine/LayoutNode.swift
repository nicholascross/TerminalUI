import TerminalUICore

/// An assigned rectangle in the parent's content coordinates.
package struct ChildPlacement {
    package let node: LayoutNode
    package let rect: MouseRect

    package init(node: LayoutNode, rect: MouseRect) {
        self.node = node
        self.rect = rect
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
    package var surfaceMemo = SurfaceLayoutMemo()
    package var mouse: MouseGeometry?
    /// Only custom layouts can omit or reorder children independently of the declared tree.
    package var customPlacements: [ChildPlacement]?
    package var resizeAllocation: StackResizeAllocation?
    package let statistics: RenderingStatistics
    private var measurements: [Int: WidgetSize] = [:]
    private var proposals: [LayoutProposal: WidgetSize] = [:]
    private var widthPreference: LayoutPreference?
    private var heightPreference: LayoutPreference?

    package init(_ element: Element, statistics: RenderingStatistics = RenderingStatistics()) {
        self.element = element
        self.statistics = statistics
        statistics.metrics.reconciliations += 1
        children = element.children.map { LayoutNode($0, statistics: statistics) }
    }

    @discardableResult
    package func update(_ next: Element) -> Bool {
        if case let .boundary(old, _) = element.kind,
           case let .boundary(new, _) = next.kind, old == new { return false }
        statistics.metrics.reconciliations += 1
        mouse = nil
        customPlacements = nil
        var changed = !hasSameMeasurement(as: next)
        if changed { surfaceMemo = SurfaceLayoutMemo() }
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
                reconciled.append(LayoutNode(nextChild, statistics: statistics))
                changed = true
            }
        }
        if children.count != reconciled.count || zip(children, reconciled).contains(where: { $0 !== $1 }) { changed = true }
        children = reconciled
        element = next
        if changed {
            measurements.removeAll(keepingCapacity: true)
            proposals.removeAll(keepingCapacity: true)
            widthPreference = nil
            heightPreference = nil
        }
        return changed
    }

    package func measurement(at width: Int) -> WidgetSize? {
        measurements[width]
    }

    package func remember(_ size: WidgetSize, at width: Int) {
        // A node can be proposed several widths by rows, panels and alignment.
        if measurements.count >= 4 { measurements.removeAll(keepingCapacity: true) }
        measurements[width] = size
    }

    package func measurement(for proposal: LayoutProposal) -> WidgetSize? { proposals[proposal] }

    package func preference(vertical: Bool) -> LayoutPreference? { vertical ? heightPreference : widthPreference }

    package func remember(_ preference: LayoutPreference, vertical: Bool) {
        if vertical { heightPreference = preference } else { widthPreference = preference }
    }

    /// Invalidate a stack and the measurements of its enclosing layouts.
    @discardableResult
    package func invalidateLayout(at node: LayoutNode? = nil) -> Bool {
        if let node, self !== node, !children.contains(where: { $0.invalidateLayout(at: node) }) { return false }
        measurements.removeAll(keepingCapacity: true)
        proposals.removeAll(keepingCapacity: true)
        if node == nil { for child in children { child.invalidateLayout() } }
        return true
    }

    package func invalidateMeasurements() {
        measurements.removeAll(keepingCapacity: true)
        proposals.removeAll(keepingCapacity: true)
        widthPreference = nil
        heightPreference = nil
        for child in children { child.invalidateMeasurements() }
    }

    package func remember(_ size: WidgetSize, for proposal: LayoutProposal) {
        if proposals.count >= 8 { proposals.removeAll(keepingCapacity: true) }
        proposals[proposal] = size
    }

    /// Recompose enclosing surfaces and overlapping placements with the damaged child.
    package func repaintPath(to target: RepaintTarget) -> [LayoutNode]? {
        guard mouse != nil else { return nil }
        let matches = switch target {
        case let .node(node): node === self
        case let .state(key): key == element.stateKey
        }
        if matches { return [self] }
        if let placements = customPlacements {
            for (index, child) in placements.enumerated() {
                guard let path = child.node.repaintPath(to: target) else { continue }
                let overlaps = placements.indices.contains { sibling in
                    guard sibling != index else { return false }
                    let intersection = child.rect.intersecting(placements[sibling].rect)
                    return intersection.width > 0 && intersection.height > 0
                }
                return overlaps || element.container?.repaintAsUnit == true ? [self] : [self] + path
            }
            return nil
        }
        for child in children {
            guard let path = child.repaintPath(to: target) else { continue }
            return element.container?.repaintAsUnit == true ? [self] : [self] + path
        }
        return nil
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
            guard type(of: old.content) == type(of: new.content), let key = old.content.measurementKey else { return false }
            return key == new.content.measurementKey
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
