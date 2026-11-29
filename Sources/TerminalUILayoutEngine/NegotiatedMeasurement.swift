import TerminalUICore

package extension LayoutMeasurer {
    func subviews(for children: [LayoutNode], theme: Theme, measuresAtWidth: Bool = false) -> [LayoutSubview] {
        children.map { child in
            if measuresAtWidth {
                return LayoutSubview(width: .automatic, height: .automatic, isSpacer: child.element.isSpacer,
                                     measureAtWidth: { width in
                                         let size = measure(child, width: width, theme: theme)
                                         return WidgetSize(width: size.0, height: size.1)
                                     }, preferences: { vertical in
                                         preference(of: child, vertical: vertical, theme: theme)
                                     }) { proposal in
                    measure(child, proposal: proposal, theme: theme)
                }
            }
            return LayoutSubview(width: preference(of: child, vertical: false, theme: theme),
                                 height: preference(of: child, vertical: true, theme: theme),
                                 isSpacer: child.element.isSpacer) { proposal in
                measure(child, proposal: proposal, theme: theme)
            }
        }
    }

    func measure(_ node: LayoutNode, proposal: LayoutProposal, theme: Theme) -> WidgetSize {
        node.statistics.metrics.measurementLookups += 1
        if let cached = node.measurement(for: proposal) { return cached }
        node.statistics.metrics.measurements += 1
        let element = node.element
        guard element.isVisible else { return WidgetSize(width: 0, height: 0) }
        let widthPreference = preference(of: node, vertical: false, theme: theme)
        let heightPreference = preference(of: node, vertical: true, theme: theme)
        if case let .fixed(width) = widthPreference, case let .fixed(height) = heightPreference {
            let size = WidgetSize(width: constrained(width, by: widthPreference), height: constrained(height, by: heightPreference))
            node.remember(size, for: proposal)
            return size
        }
        // A child's own width constraint must affect wrapping before its height is measured.
        let offeredWidth = offered(proposal.width, preference: widthPreference)
        let offeredHeight = offered(proposal.height, preference: heightPreference)
        let horizontal = min(4096, element.insets.leading + element.insets.trailing)
        let vertical = min(4096, element.insets.top + element.insets.bottom)
        let inner = LayoutProposal(width: offeredWidth.map { max(0, $0 - horizontal) },
                                   height: offeredHeight.map { max(0, $0 - vertical) })
        var size: WidgetSize
        if let container = element.container,
                  let content = measureContainer(container, in: node, proposal: inner, theme: theme) {
            size = WidgetSize(width: content.width + horizontal, height: content.height + vertical)
        } else if element.isComponentBoundary, let content = measureContent(.fill, in: node, proposal: inner, theme: theme) {
            size = WidgetSize(width: content.width + horizontal, height: content.height + vertical)
        } else {
            let measured = measure(node, width: offeredWidth ?? 4096, theme: theme)
            size = WidgetSize(width: measured.0, height: measured.1)
        }
        // Explicit dimensions and caps apply to the complete element, including decoration.
        size.width = constrained(size.width, by: widthPreference)
        size.height = constrained(size.height, by: heightPreference)
        node.remember(size, for: proposal)
        return size
    }

    private func measureContainer(
        _ container: ElementContainer, in node: LayoutNode, proposal: LayoutProposal, theme: Theme,
    ) -> WidgetSize? {
        guard let viewport = container.viewport else {
            return measureContent(container.layout, in: node, proposal: proposal, theme: theme)
        }
        if let width = proposal.width, let height = proposal.height {
            return WidgetSize(width: width, height: height)
        }
        let gutter = viewport.gutterWidth(for: proposal.width)
        let contentProposal = LayoutProposal(width: proposal.width.map { $0 - gutter })
        let content: WidgetSize
        if let measured = measureContent(container.layout, in: node, proposal: contentProposal, theme: theme) {
            content = measured
        } else {
            let measured = measureContent(container.layout, in: node, width: contentProposal.width ?? 4096, theme: theme)
            content = WidgetSize(width: measured.0, height: measured.1)
        }
        return WidgetSize(width: proposal.width ?? content.width + gutter, height: proposal.height ?? content.height)
    }

    private func measureContent(
        _ layout: ElementContainer.Layout, in node: LayoutNode, proposal: LayoutProposal, theme: Theme,
    ) -> WidgetSize? {
        switch layout {
        case .fill:
            return node.children.first.map { measure($0, proposal: proposal, theme: theme) }
        case .custom:
            guard let layout = childLayout(layout, of: node, theme: theme, negotiatedOnly: true) else { return nil }
            node.statistics.metrics.aggregateMeasurements += 1
            return layout.sizeThatFits(proposal)
        case .overlay:
            return nil
        }
    }

    private func offered(_ available: Int?, preference: LayoutPreference) -> Int? {
        let limit: Int?
        switch preference {
        case let .fixed(value), let .fit(value): limit = max(0, min(4096, value))
        case let .flexible(minimum, maximum, _):
            limit = maximum.map { max(max(0, min(4096, minimum)), max(0, min(4096, $0))) }
        default: limit = nil
        }
        if let limit { return min(available ?? limit, limit) }
        return available
    }

    private func constrained(_ size: Int, by preference: LayoutPreference) -> Int {
        switch preference {
        case let .fixed(value): return max(0, min(4096, value))
        case let .fit(maximum): return min(size, max(0, min(4096, maximum)))
        case let .flexible(minimum, maximum, _):
            let lower = max(0, min(4096, minimum))
            return min(max(size, lower), max(lower, min(4096, maximum ?? 4096)))
        default: return size
        }
    }

    func preference(of node: LayoutNode, vertical: Bool, theme: Theme) -> LayoutPreference {
        if let cached = node.preference(vertical: vertical) { return cached }
        let result = inferPreference(of: node, vertical: vertical, theme: theme)
        node.remember(result, vertical: vertical)
        return result
    }

    private func inferPreference(of node: LayoutNode, vertical: Bool, theme: Theme) -> LayoutPreference {
        let element = node.element
        let override = vertical ? element.layoutHeight : element.layoutWidth
        if override != .automatic { return override }
        let rule = vertical ? element.heightRule : element.widthRule
        let explicit = vertical ? element.hasExplicitHeight : element.hasExplicitWidth
        if explicit || rule != .content {
            return rule.preference
        }
        switch element.kind {
        case .boundary: return preference(of: node.children[0], vertical: vertical, theme: theme)
        case let .surface(surface): return surface.content.layoutPreference(vertical)
        case let .container(container):
            if container.viewport != nil { return .flexible() }
            return containerPreference(container.layout, of: node, vertical: vertical, theme: theme)
        default: return .content
        }
    }

    private func containerPreference(_ layout: ElementContainer.Layout, of node: LayoutNode, vertical: Bool, theme: Theme) -> LayoutPreference {
        switch layout {
        case let .custom(strategy):
            let structural = strategy as? any ContainerLayout
            let children = structural?.preservesChildSlots == true ? node.children : node.children.filter(\.element.isVisible)
            let subviews = subviews(for: children, theme: theme, measuresAtWidth: structural != nil)
            let sizing = structural?.sizing(subviews: subviews, insets: node.element.insets) ?? strategy.sizing(subviews: subviews)
            let result = vertical ? sizing.height : sizing.width
            return result == .automatic ? .content : result
        default: return .content
        }
    }
}
