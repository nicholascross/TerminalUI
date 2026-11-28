import TerminalUICore
import TerminalUIText

/// Retains intrinsic measurements while a rebuilt element tree has the same layout inputs.
/// Custom widgets are measured anew when the tree is rebuilt because their state and theme can affect size.
package final class LayoutNode {
    package var panelHeader: LayoutNode? {
        if element.container?.header != nil { return children.first }
        return nil
    }
    package private(set) var element: Element
    package private(set) var children: [LayoutNode]
    package weak var textLayout: TextLayoutCache.Entry?
    package var mouse: MouseGeometry?
    package var panelResizeAllocation: StackResizeAllocation?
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
        var changed = !hasSameMeasurement(as: next)
        if changed { textLayout = nil }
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

    /// Repaint enclosing scroll views and overlays together so clipping and compositing stay intact.
    package func repaintPath(toScroll id: String) -> [LayoutNode]? {
        guard element.isVisible else { return nil }
        if element.viewportID == id { return [self] }
        for child in children {
            guard let path = child.repaintPath(toScroll: id) else { continue }
            return element.container?.repaintAsUnit == true ? [self] : [self] + path
        }
        return nil
    }

    private func hasSameMeasurement(as next: Element) -> Bool {
        guard element.isVisible == next.isVisible, element.isEnabled == next.isEnabled,
              element.widthRule == next.widthRule, element.heightRule == next.heightRule,
              element.insets == next.insets,
              element.layoutWidth == next.layoutWidth, element.layoutHeight == next.layoutHeight,
              element.panelResize == next.panelResize,
              element.hasExplicitWidth == next.hasExplicitWidth, element.hasExplicitHeight == next.hasExplicitHeight else { return false }
        switch (element.kind, next.kind) {
        case let (.text(old), .text(new)):
            return element.wrapsParagraph == next.wrapsParagraph && old.hasSameLayout(as: new)
        case let (.button(old, _), .button(new, _)): return old == new
        case let (.field(_, old, oldPlaceholder, oldMultiline), .field(_, new, newPlaceholder, newMultiline)):
            return old == new && oldPlaceholder == newPlaceholder && oldMultiline == newMultiline
        case let (.list(_, old, _), .list(_, new, _)):
            return element.listAxis == next.listAxis && element.listPrefixWidth == next.listPrefixWidth
                && element.listLineLimit == next.listLineLimit && element.listRowSpacing == next.listRowSpacing
                && old.count == new.count && zip(old, new).allSatisfy { $0.displayTitle == $1.displayTitle }
        case let (.table(_, _, old, _, oldBorder), .table(_, _, new, _, newBorder)):
            return old.count == new.count && oldBorder == newBorder
        case (.boundary, .boundary): return true
        case let (.container(old), .container(new)):
            guard old.viewport?.showsScrollbar == new.viewport?.showsScrollbar else { return false }
            switch (old.layout, new.layout) {
            case (.fill, .fill): return true
            case let (.stack(oldAxis, oldSpacing), .stack(newAxis, newSpacing)):
                return oldAxis == newAxis && oldSpacing == newSpacing
            case let (.frame(oldTitle), .frame(newTitle)):
                return oldTitle == newTitle || old.header == nil && new.header == nil
            case (.overlay, .overlay): return true
            default: return false
            }
        case (.spacer, .spacer), (.divider, .divider): return true
        default: return false
        }
    }
}
