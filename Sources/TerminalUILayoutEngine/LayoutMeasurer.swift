import TerminalUICore

/// Resolves intrinsic measurements and untranslated child assignments for the retained tree.
package struct LayoutMeasurer {
    private let resources: SurfaceResources
    let preferredLayoutSize: (WidgetStateKey) -> Int?
    private let surfaceState: (WidgetStateKey) -> SurfaceState

    package init(resources: SurfaceResources = SurfaceResources(), preferredLayoutSize: @escaping (WidgetStateKey) -> Int? = { _ in nil },
                 surfaceState: @escaping (WidgetStateKey) -> SurfaceState = { _ in SurfaceState() }) {
        self.resources = resources
        self.preferredLayoutSize = preferredLayoutSize
        self.surfaceState = surfaceState
    }

    package func measure(_ node: LayoutNode, width: Int, theme: Theme) -> (Int, Int) {
        node.statistics.metrics.measurementLookups += 1
        if let cached = node.measurement(at: width) { return (cached.width, cached.height) }
        node.statistics.metrics.measurements += 1
        let element = node.element
        guard element.isVisible else { return (0, 0) }
        if case let .fixed(width) = element.widthRule, case let .fixed(height) = element.heightRule {
            let size = WidgetSize(width: min(4096, max(0, width)), height: min(4096, max(0, height)))
            // A raw fixed size does not consume intrinsic content.
            return (size.width, size.height)
        }
        let available = max(1, width - min(width, element.insets.leading + element.insets.trailing))
        let measured = intrinsicSize(of: node, width: available, theme: theme)
        var result = (min(4096, measured.0 + min(4096, element.insets.leading + element.insets.trailing)),
                      min(4096, measured.1 + min(4096, element.insets.top + element.insets.bottom)))
        if case let .fixed(width) = element.widthRule { result.0 = min(4096, max(0, width)) }
        if case let .fixed(height) = element.heightRule { result.1 = min(4096, max(0, height)) }
        if case let .fit(maximum) = element.widthRule { result.0 = min(result.0, max(0, maximum)) }
        if case let .fit(maximum) = element.heightRule { result.1 = min(result.1, max(0, maximum)) }
        node.remember(WidgetSize(width: result.0, height: result.1), at: width)
        return result
    }

    private func intrinsicSize(of node: LayoutNode, width available: Int, theme: Theme) -> (Int, Int) {
        let element = node.element
        let measured: (Int, Int)
        switch element.kind {
        case let .surface(surface):
            let context = SurfaceMeasureContext(width: available, theme: theme, enabled: element.isEnabled, resources: resources,
                                                tracksTextSource: resources.tracksSelectableText && element.isTextSelectable,
                                                state: surface.stateKey.map(surfaceState) ?? SurfaceState())
            let size = UIEvaluationPhase.perform("measurement") { surface.content.measure(context) }
            measured = (size.width, size.height)
        case .component: preconditionFailure("Resolve components with ComponentApplication before rendering")
        case .boundary: measured = measureContent(.fill, in: node, width: available, theme: theme)
        case let .container(container):
            let gutter = container.viewport?.gutterWidth(for: available) ?? 0
            let content = measureContent(container.layout, in: node, width: available - gutter, theme: theme)
            measured = (content.0 + gutter, content.1)
        }
        return measured
    }

    /// Measures the content in its own coordinate space, independent of the visible viewport.
    package func measureContent(_ layout: ElementContainer.Layout, in node: LayoutNode, width available: Int, theme: Theme) -> (Int, Int) {
        switch layout {
        case .fill, .overlay:
            guard let child = node.children.first else { return (0, 0) }
            return measure(child, width: available, theme: theme)
        case .custom:
            node.statistics.metrics.aggregateMeasurements += 1
            let size = childLayout(layout, of: node, theme: theme)?.sizeThatFits(width: available)
            return (size?.width ?? 0, size?.height ?? 0)
        }
    }
}
