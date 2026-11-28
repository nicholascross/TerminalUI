import TerminalUICore
import TerminalUILayoutEngine

/// Paints a single frame using the resolved child placements and drawing scopes.
struct FramePainter {
    let placement: FramePlacement
    let pointerMotionEnabled: Bool
    let backdropFaintEnabled: Bool
    let statistics: RenderingStatistics
    let environment: RenderEnvironment
    let containsFocus: (LayoutNode) -> Bool

    func paint(_ root: LayoutNode, canvas: inout Canvas, repaintPath: ArraySlice<LayoutNode>?, restoringAllocation: Bool = false) {
        let bounds = MouseRect(column: 0, row: 0, width: canvas.width, height: canvas.height)
        let scope = PaintScope(clip: bounds, blankStyle: environment.theme.normal, repaintPath: repaintPath,
                               restoringAllocation: restoringAllocation)
        paint(root, in: bounds, canvas: &canvas, scope: scope)
    }

    private func paint(
        _ node: LayoutNode, in rect: MouseRect, canvas: inout Canvas, scope: PaintScope,
    ) {
        let theme = environment.theme
        let focusedID = environment.focusedID
        if let path = scope.repaintPath, path.first !== node { return }
        let width = rect.width, height = rect.height
        let inherited = scope.inherited
        let element = node.element
        node.clearGeometry()
        guard element.isVisible, width > 0, height > 0 else {
            node.retireChildGeometry()
            return
        }
        statistics.metrics.paints += 1
        let descendantStyle = inherited.merging(element.styleOverride)
        let paintsBackground = element.styleOverride.background != nil
        let blankStyle = paintsBackground ? descendantStyle.applying(to: theme.normal) : scope.blankStyle
        let restoresDamage = scope.repaintPath?.count == 1
            && (scope.restoringAllocation || node.checksPlacementOverlap || element.container == nil)
        if !scope.descendsToRepaintTarget, paintsBackground || restoresDamage {
            canvas.fill(x: rect.column, y: rect.row, width: width, height: height,
                        style: blankStyle)
        }
        let content = rect.inset(by: element.insets)
        node.beginPlacement(contentSize: content.size)
        guard content.width > 0, content.height > 0 else {
            node.retireChildGeometry()
            return
        }
        let active = scope.enabled && element.isEnabled
        let bounds = scope.terminalBounds(of: content)
        let clip = scope.clip.intersecting(bounds)
        node.publishGeometry(bounds: bounds, clip: clip, enabled: active)
        let intersectsViewport = content.row < canvas.visibleRows.upperBound && content.row + content.height > canvas.visibleRows.lowerBound
        guard intersectsViewport || environment.capturedPath.contains(where: { $0 === node })
                || placement.containsTarget(node) else {
            node.retireChildGeometry()
            return
        }
        let context = ElementPaintContext(element: element, theme: theme, inherited: inherited, active: active,
                                          focusedID: focusedID, content: content,
                                          selectionOwner: active && placement.tracksTextSource(for: element) ? ObjectIdentifier(node) : nil)
        let children = scope.childScope(
            clip: clip, style: descendantStyle, enabled: active, blankStyle: blankStyle,
        )
        switch element.kind {
        case .component: preconditionFailure("Resolve components with ComponentApplication before rendering")
        case .boundary:
            paintContent(.fill, node: node, context: context, children: children, targeted: false, canvas: &canvas)
        case let .container(container):
            paintContainer(container, node: node, context: context, children: children,
                           targeted: scope.repaintPath != nil, canvas: &canvas)
        default:
            paintLeaf(node, context: context, canvas: &canvas)
        }
    }

    private func paintContainer(
        _ container: ElementContainer, node: LayoutNode, context: ElementPaintContext, children: PaintScope,
        targeted: Bool, canvas: inout Canvas,
    ) {
        let decoration = container.decoration
        let containsFocus = decoration != nil && containsFocus(node)
        if let background = decoration?.background, children.repaintPath == nil {
            SurfaceDrawing.draw(in: &canvas, context: context, containsFocus: containsFocus, background)
        }
        if let viewport = container.viewport {
            paintViewport(viewport, layout: container.layout, node: node, context: context, scope: children,
                          canvas: &canvas)
        } else {
            paintContent(container.layout, node: node, context: context, children: children,
                         targeted: targeted, canvas: &canvas)
        }
        if let foreground = decoration?.foreground {
            SurfaceDrawing.draw(in: &canvas, context: context, containsFocus: containsFocus, foreground)
        }
    }

    private func paintContent(
        _ layout: ElementContainer.Layout, node: LayoutNode, context: ElementPaintContext, children: PaintScope,
        targeted: Bool, canvas: inout Canvas,
    ) {
        let placed = placement.content(of: node, size: context.content.size)
        let origin = children.terminalBounds(of: context.content)
        switch layout {
        case .overlay:
            paintOverlay(placed, context: context, children: children, targeted: targeted, canvas: &canvas)
            node.publishChildGeometry(placed, origin: origin, visiting: placed.children.map(\.node), target: nil)
        default:
            let target = children.repaintPath?.first
            let canvasBounds = MouseRect(column: 0, row: canvas.visibleRows.lowerBound,
                                         width: canvas.width, height: canvas.visibleRows.count)
            let visible = children.clip.intersecting(children.terminalBounds(of: canvasBounds))
                .translated(column: -origin.column, row: -origin.row)
            let ordinals = childOrdinals(in: placed, of: node, visible: visible, target: target)
            var visited: [LayoutNode] = []
            for index in ordinals {
                let child = placed.children[index]
                paint(child, context: context, scope: children, canvas: &canvas)
                visited.append(child.node)
            }
            node.publishChildGeometry(placed, origin: origin, visiting: visited, target: target)
            if pointerMotionEnabled, context.active, let resize = placed.resize {
                paintResizeHandles(node, children: placed.resizeChildren, allocation: resize,
                                   context: context, scope: children, canvas: &canvas)
            }
        }
    }

    private func childOrdinals(
        in placed: ContentPlacement, of node: LayoutNode, visible: MouseRect, target: LayoutNode?,
    ) -> [Int] {
        if let target {
            return placed.ordinal(of: target).map { [$0] } ?? []
        }
        var ordinals = placed.intersecting(visible, checks: &statistics.metrics.paintPlacementChecks)
        var required = placement.targetChildren(of: node)
        if let index = environment.capturedPath.firstIndex(where: { $0 === node }), index + 1 < environment.capturedPath.count {
            required.append(environment.capturedPath[index + 1])
        }
        for child in required {
            if let index = placed.ordinal(of: child), !ordinals.contains(index) { ordinals.append(index) }
        }
        if !required.isEmpty { ordinals.sort() }
        return ordinals
    }

    private func paint(_ child: ChildPlacement, context: ElementPaintContext, scope: PaintScope, canvas: inout Canvas) {
        let rect = child.rect.translated(column: context.originX, row: context.originY)
        paint(child.node, in: rect, canvas: &canvas, scope: scope)
    }

    private func paintOverlay(
        _ placement: ContentPlacement, context: ElementPaintContext, children: PaintScope, targeted: Bool,
        canvas: inout Canvas,
    ) {
        let base = placement.children[0], top = placement.children[1]
        let rect = context.content
        let style = context.resolved(.normal)
        if targeted, placement.backdrop != nil || top.rect.size != rect.size {
            // Discard cells from the previous layer before dimming the backdrop again.
            canvas.fill(x: rect.column, y: rect.row, width: rect.width, height: rect.height, style: style)
        }
        let complete = children.repaintingSubtree()
        paint(base, context: context, scope: complete, canvas: &canvas)
        placement.backdrop?(&canvas, rect, backdropFaintEnabled)
        let box = top.rect.translated(column: rect.column, row: rect.row)
        canvas.fill(x: box.column, y: box.row, width: box.width, height: box.height, style: style)
        paint(top, context: context, scope: complete, canvas: &canvas)
    }

    private func paintResizeHandles(
        _ node: LayoutNode, children: [LayoutNode], allocation: StackResizeAllocation, context: ElementPaintContext,
        scope: PaintScope, canvas: inout Canvas,
    ) {
        let handles = children.enumerated().compactMap { index, child -> PlacedResizeHandle? in
            guard let travel = allocation.travel(for: index), travel.lowerBound < travel.upperBound,
                  let target = child.resizableChild, let handle = target.element.layoutResizeHandle,
                  let geometry = target.mouse, geometry.enabled, let clip = child.mouse?.clip,
                  let local = handle.bounds(geometry.bounds.size) else { return nil }
            let localBounds = MouseRect(column: 0, row: 0, width: geometry.bounds.width, height: geometry.bounds.height)
            let region = local.intersecting(localBounds)
            guard region.width > 0, region.height > 0 else { return nil }
            let bounds = region.translated(column: geometry.bounds.column, row: geometry.bounds.row)
            let hit = bounds.intersecting(geometry.clip).intersecting(clip)
            guard hit.width > 0, hit.height > 0 else { return nil }
            if let draw = handle.draw {
                let rect = hit.translated(column: -scope.columnOffset, row: -scope.rowOffset)
                let style = target.element.styleOverride.applying(to: context.resolved(.accent))
                SurfaceDrawing.draw(in: &canvas, context: context.placingContent(in: rect)) { draw(style, &$0) }
            }
            return PlacedResizeHandle(index: index, target: target, bounds: hit)
        }
        node.publishResizeHandles(handles, allocation: allocation)
    }
}

private extension FramePainter {
    func paintViewport(
        _ viewport: ElementContainer.Viewport, layout: ElementContainer.Layout, node: LayoutNode,
        context: ElementPaintContext, scope: PaintScope, canvas: inout Canvas,
    ) {
        let originX = context.originX, originY = context.originY
        let placed = placement.viewport(viewport, layout: layout, of: node, size: context.content.size)
        let width = placed.content.width, height = context.contentHeight
        let offset = placed.scroll.offset
        let childScope = scope.viewport(column: originX, row: originY - offset)
        var inner = Canvas(width: width, height: placed.content.height, viewport: offset ..< (offset + height))
        inner.fill(x: 0, y: offset, width: width, height: height, style: context.resolved(.normal))
        paintContent(layout, node: node, context: context.placingContent(in: placed.content),
                     children: childScope, targeted: false, canvas: &inner)
        placement.rememberViewport(placed, for: viewport)
        canvas.composite(inner, x: originX, y: originY)
        if width < context.contentWidth, let decoration = viewport.decoration {
            let gutter = MouseRect(column: originX + width, row: originY, width: context.contentWidth - width, height: height)
            decoration.draw(placed.scroll, context.placingContent(in: gutter), &canvas)
        }
    }
}
