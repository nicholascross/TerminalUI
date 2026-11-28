import TerminalUICore

/// Binds a layout strategy to the children it measures, places and optionally resizes.
package struct ChildLayout {
    struct Resize {
        let strategy: any ResizableElementLayout
        let panels: [Int: StackChildResize]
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

    package func sizeThatFits(width: Int) -> WidgetSize {
        if let layout = strategy as? any ContainerLayout, resize == nil {
            return layout.sizeThatFits(width: width, subviews: subviews)
        }
        return sizeThatFits(LayoutProposal(width: width))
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
    /// Component boundaries preserve a child’s relationship to its parent layout.
    var resizableChild: LayoutNode? {
        guard element.isVisible else { return nil }
        if element.layoutResize != nil { return self }
        if case .boundary = element.kind, let child = children.first, child.element.isVisible { return child.resizableChild }
        return nil
    }

    func resizeDecoration(vertical: Bool) -> Int {
        let insets = element.insets
        let padding = vertical ? insets.top + insets.bottom : insets.leading + insets.trailing
        let inner: Int
        if case .boundary = element.kind {
            inner = children[0].resizeDecoration(vertical: vertical)
        } else if let decoration = element.container?.decorationInsets {
            inner = vertical ? decoration.top + decoration.bottom : decoration.leading + decoration.trailing
        } else {
            inner = 0
        }
        return min(4096, padding + inner)
    }
}

package extension LayoutMeasurer {
    /// Width-based strategies can switch to negotiated sizing for an active resize allocation.
    func childLayout(
        _ layout: ElementContainer.Layout, of node: LayoutNode, theme: Theme, negotiatedOnly: Bool = false,
    ) -> ChildLayout? {
        guard case let .custom(strategy) = layout else { return nil }
        let resizable = strategy as? any ResizableElementLayout
        let contract = strategy as? any ContainerLayout
        let alignment = node.element.alignment
        let children = contract?.preservesChildSlots == true ? node.children : node.children.filter(\.element.isVisible)
        var resize: ChildLayout.Resize?
        if let resizable {
            let vertical = resizable.resizeAxis == .vertical
            var panels: [Int: StackChildResize] = [:]
            for (index, child) in children.enumerated() {
                guard let request = child.resizableChild?.element.layoutResize, request.edge.vertical == vertical else { continue }
                panels[index] = StackChildResize(resize: request, policy: preference(of: child, vertical: vertical, theme: theme),
                                                 decoration: child.resizeDecoration(vertical: vertical), preferred: preferredLayoutSize(request.stateKey))
            }
            if !panels.isEmpty {
                resize = ChildLayout.Resize(strategy: resizable, panels: panels, previous: node.resizeAllocation)
            }
        }
        let subviews: [LayoutSubview]
        if contract?.usesRawChildSizing == true, resize == nil {
            guard !negotiatedOnly else { return nil }
            subviews = rawSubviews(children, theme: theme)
        } else {
            subviews = self.subviews(for: children, theme: theme, measuresAtWidth: contract != nil)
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
