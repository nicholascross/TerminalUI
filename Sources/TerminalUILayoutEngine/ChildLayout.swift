import TerminalUICore

/// Binds a layout strategy to the children it measures, places and optionally resizes.
struct ChildLayout {
    struct Resize {
        let strategy: any ResizableElementLayout
        let panels: [Int: StackChildResize]
        let previous: StackResizeAllocation?

        func plan(_ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?)
            -> ResizableLayoutPlacement {
            strategy.planResize(proposal, subviews: subviews, alignment: alignment,
                                constraints: LayoutResizeConstraints(panels: panels, previous: previous))
        }
    }

    let strategy: any ElementLayout
    fileprivate let children: [LayoutNode]
    let subviews: [LayoutSubview]
    let alignment: Alignment?
    let resize: Resize?

    func sizeThatFits(_ proposal: LayoutProposal) -> WidgetSize {
        if let resize { return resize.plan(proposal, subviews: subviews, alignment: alignment).size }
        return strategy.sizeThatFits(proposal, subviews: subviews)
    }

    func sizeThatFits(width: Int) -> WidgetSize {
        if let layout = strategy as? any ContainerLayout, resize == nil {
            return layout.sizeThatFits(width: width, subviews: subviews)
        }
        return sizeThatFits(LayoutProposal(width: width))
    }

    fileprivate func place(in size: WidgetSize) -> (placements: [LayoutPlacement], resize: StackResizeAllocation?) {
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

    fileprivate func resizeDecoration(vertical: Bool) -> Int {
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

extension LayoutMeasurer {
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
            let vertical = resizable.resizesVertically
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

    /// Resolve and retain child assignments in the container's untranslated content coordinates.
    package func placeContent(in node: LayoutNode, size: WidgetSize, theme: Theme) -> ContentPlacement {
        if let retained = node.placement(at: size) { return retained }
        node.statistics.metrics.placementBuilds += 1
        let resolved = resolveContent(in: node, size: size, theme: theme)
        node.remember(resolved, at: size)
        return resolved
    }

    /// Re-resolve invalidated assignments once so the next paint can reuse them.
    package func hasStableChildAssignments(in node: LayoutNode, size: WidgetSize, theme: Theme) -> Bool {
        guard let previous = node.damageBaseline ?? node.contentPlacement else { return false }
        if node.damageBaseline == nil, node.placement(at: size) != nil { return true }
        let current = placeContent(in: node, size: size, theme: theme)
        return previous.hasSameAssignments(as: current)
    }

    private func resolveContent(in node: LayoutNode, size: WidgetSize, theme: Theme) -> ContentPlacement {
        let rect = MouseRect(column: 0, row: 0, width: size.width, height: size.height)
        let layout = node.element.container?.layout ?? .fill
        switch layout {
        case .fill:
            return ContentPlacement(children: node.children.prefix(1).map { ChildPlacement(node: $0, rect: rect) },
                                    unplaced: Array(node.children.dropFirst()))
        case .custom:
            guard let strategy = childLayout(layout, of: node, theme: theme) else { return ContentPlacement() }
            let plan = strategy.place(in: size)
            return assignedContent(plan.placements, children: strategy.children, size: size, resize: plan.resize)
        case .overlay:
            let base = ChildPlacement(node: node.children[0], rect: rect)
            let top = node.children[1]
            guard let presentation = top.element.layerPresentation else {
                return ContentPlacement(children: [base, ChildPlacement(node: top, rect: rect)])
            }
            let desired = presentation.fit(size, { width in
                let measured = measure(top, width: width, theme: theme)
                return WidgetSize(width: measured.0, height: measured.1)
            }, { proposal in
                measure(top, proposal: proposal, theme: theme)
            })
            let width = min(size.width, desired.width), height = min(size.height, desired.height)
            let layer = MouseRect(column: Alignment.offset(presentation.horizontal, in: size.width - width),
                                  row: Alignment.offset(presentation.vertical, in: size.height - height),
                                  width: width, height: height)
            return ContentPlacement(children: [base, ChildPlacement(node: top, rect: layer)], backdrop: presentation.backdrop)
        }
    }

    private func assignedContent(
        _ placements: [LayoutPlacement], children: [LayoutNode], size: WidgetSize, resize: StackResizeAllocation?,
    ) -> ContentPlacement {
        var assignments: [ChildPlacement] = []
        var placed = Set<Int>()
        for placement in placements where children.indices.contains(placement.index) && placed.insert(placement.index).inserted {
            let left = min(size.width, placement.x), top = min(size.height, placement.y)
            let rect = MouseRect(column: left, row: top, width: min(size.width - left, placement.size.width),
                                 height: min(size.height - top, placement.size.height))
            assignments.append(ChildPlacement(node: children[placement.index], rect: rect))
        }
        var unplaced: [LayoutNode] = []
        if placed.count != children.count {
            unplaced = children.enumerated().compactMap { placed.contains($0.offset) ? nil : $0.element }
        }
        return ContentPlacement(children: assignments, unplaced: unplaced, resize: resize,
                                resizeChildren: resize == nil ? [] : children)
    }
}
