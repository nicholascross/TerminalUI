import TerminalUICore

/// Binds a layout strategy to the children it measures, places and optionally resizes.
package struct ChildLayout {
    struct Resize {
        let strategy: any ResizableElementLayout
        let panels: [Int: StackPanelResize]
        let previous: StackResizeAllocation?

        func plan(_ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?)
            -> (size: WidgetSize, placements: [LayoutPlacement], resize: StackResizeAllocation?) {
            strategy.planResize(proposal, subviews: subviews, alignment: alignment, panels: panels, previous: previous)
        }
    }

    let strategy: any ElementLayout
    package let children: [LayoutNode]
    let subviews: [LayoutSubview]
    let alignment: Alignment?
    let resize: Resize?

    package func sizeThatFits(_ proposal: LayoutProposal) -> WidgetSize {
        if let resize { return resize.plan(proposal, subviews: subviews, alignment: alignment).size }
        return strategy.sizeThatFits(proposal, subviews: subviews)
    }

    package func place(in size: WidgetSize) -> (placements: [LayoutPlacement], resize: StackResizeAllocation?) {
        if let resize {
            let plan = resize.plan(LayoutProposal(width: size.width, height: size.height), subviews: subviews, alignment: alignment)
            return (plan.placements, plan.resize)
        }
        return (strategy.placeSubviews(in: size, subviews: subviews, alignment: alignment), nil)
    }
}

package extension LayoutNode {
    /// Component boundaries preserve a panel’s relationship to the containing stack.
    var resizablePanel: LayoutNode? {
        if element.panelResize != nil { return self }
        if case .boundary = element.kind, let child = children.first, child.element.isVisible { return child.resizablePanel }
        return nil
    }

    func resizeDecoration(vertical: Bool) -> Int {
        let insets = element.insets
        let padding = vertical ? insets.top + insets.bottom : insets.leading + insets.trailing
        let inner = if case .boundary = element.kind { children[0].resizeDecoration(vertical: vertical) } else { 2 }
        return min(4096, padding + inner)
    }
}

package extension LayoutMeasurer {
    /// Raw rows and columns offer width-based measurement until panel resizing needs negotiated sizing.
    func childLayout(
        _ layout: ElementContainer.Layout, of node: LayoutNode, theme: Theme, negotiatedOnly: Bool = false,
    ) -> ChildLayout? {
        let strategy: any ElementLayout
        let resizable: (any ResizableElementLayout)?
        let alignment = node.element.alignment
        let children: [LayoutNode]
        switch layout {
        case let .custom(custom):
            strategy = custom
            resizable = custom as? any ResizableElementLayout
            children = node.children.filter(\.element.isVisible)
        case let .stack(axis, spacing):
            strategy = RawStackLayout(axis: axis, spacing: spacing)
            resizable = StackLayout(axis: axis, spacing: spacing, alignment: alignment ?? .leading)
            children = node.children.filter(\.element.isVisible)
        default: return nil
        }
        var resize: ChildLayout.Resize?
        if let resizable {
            let vertical = resizable.resizeAxis == .vertical
            var panels: [Int: StackPanelResize] = [:]
            for (index, child) in children.enumerated() {
                guard let panel = child.resizablePanel?.element.panelResize, panel.edge.vertical == vertical else { continue }
                panels[index] = StackPanelResize(panel: panel, policy: preference(of: child, vertical: vertical, theme: theme),
                                                 decoration: child.resizeDecoration(vertical: vertical), preferred: panelSize(panel.stateKey))
            }
            if !panels.isEmpty {
                resize = ChildLayout.Resize(strategy: resizable, panels: panels, previous: node.panelResizeAllocation)
            }
        }
        let subviews: [LayoutSubview]
        if case .stack = layout, resize == nil {
            guard !negotiatedOnly else { return nil }
            subviews = rawSubviews(children, theme: theme)
        } else {
            subviews = self.subviews(for: children, theme: theme)
        }
        return ChildLayout(strategy: strategy, children: children, subviews: subviews, alignment: alignment, resize: resize)
    }

    private func rawSubviews(_ children: [LayoutNode], theme: Theme) -> [LayoutSubview] {
        children.map { child in
            LayoutSubview(width: child.element.widthRule.preference, height: child.element.heightRule.preference) { proposal in
                let measured = measure(child, width: proposal.width ?? 4096, theme: theme)
                return WidgetSize(width: measured.0, height: measured.1)
            }
        }
    }
}
