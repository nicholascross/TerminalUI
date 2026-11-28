import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine
import TerminalUIText

/// Paints a single frame using the resolved child placements and drawing scopes.
struct FramePainter {
    let states: WidgetStateStore
    let tree: ElementTree
    let metrics: TextMetrics
    let placement: FramePlacement
    let painters: BuiltInPainters
    let panelResizingEnabled: Bool
    let backdropFaintEnabled: Bool
    let statistics: RenderingStatistics
    let environment: RenderEnvironment

    func paint(_ root: LayoutNode, canvas: inout Canvas, repaintPath: ArraySlice<LayoutNode>?) {
        let bounds = MouseRect(column: 0, row: 0, width: canvas.width, height: canvas.height)
        let scope = PaintScope(clip: bounds, repaintPath: repaintPath)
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
        node.mouse = nil
        guard element.isVisible, width > 0, height > 0 else { return }
        statistics.metrics.paints += 1
        if !scope.descendsToRepaintTarget, element.styleOverride.background != nil {
            canvas.fill(x: rect.column, y: rect.row, width: width, height: height,
                        style: inherited.merging(element.styleOverride).applying(to: theme.normal))
        }
        let content = rect.inset(by: element.insets)
        guard content.width > 0, content.height > 0 else { return }
        let active = scope.enabled && element.isEnabled
        let bounds = scope.terminalBounds(of: content)
        let clip = scope.clip.intersecting(bounds)
        node.mouse = MouseGeometry(bounds: bounds, clip: clip, enabled: active)
        let intersectsViewport = content.row < canvas.visibleRows.upperBound && content.row + content.height > canvas.visibleRows.lowerBound
        guard intersectsViewport || placement.containsTarget(node) else { return }
        let context = ElementPaintContext(element: element, theme: theme, inherited: inherited, active: active,
                                          focusedID: focusedID, content: content, bounds: bounds,
                                          manuallyScrolled: states.manuallyScrolled)
        let children = scope.childScope(
            clip: clip, style: inherited.merging(element.styleOverride), enabled: active,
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
        if let background = container.decoration {
            UIEvaluationPhase.perform("painting") { painters.custom.draw(background, context: context, canvas: &canvas) }
        }
        if let viewport = container.viewport {
            paintViewport(viewport, layout: container.layout, node: node, context: context, scope: children,
                          canvas: &canvas)
        } else {
            paintContent(container.layout, node: node, context: context, children: children,
                         targeted: targeted, canvas: &canvas)
        }
    }

    private func paintContent(
        _ layout: ElementContainer.Layout, node: LayoutNode, context: ElementPaintContext, children: PaintScope,
        targeted: Bool, canvas: inout Canvas,
    ) {
        let placed = placement.content(layout, of: node, size: context.content.size)
        let repaintTarget = children.repaintPath?.first
        for child in placed.unplaced where repaintTarget == nil || child === repaintTarget { child.mouse = nil }
        switch layout {
        case let .frame(title):
            paintFrame(title: title, placement: placed, context: context, children: children, canvas: &canvas)
        case .overlay:
            paintOverlay(placed, context: context, children: children, targeted: targeted, canvas: &canvas)
        default:
            for child in placed.children { paint(child, context: context, scope: children, canvas: &canvas) }
            if panelResizingEnabled, context.active, let resize = placed.resize {
                paintResizeHandles(node, allocation: resize, context: context, scope: children, canvas: &canvas)
            }
        }
    }

    private func paint(_ child: ChildPlacement, context: ElementPaintContext, scope: PaintScope, canvas: inout Canvas) {
        let rect = child.rect.translated(column: context.originX, row: context.originY)
        paint(child.node, in: rect, canvas: &canvas, scope: scope)
    }

    private func paintFrame(
        title: String, placement: ContentPlacement, context: ElementPaintContext, children: PaintScope,
        canvas: inout Canvas,
    ) {
        let element = context.element, theme = context.theme, focusedID = context.focusedID
        let originX = context.originX, originY = context.originY
        let contentWidth = context.contentWidth, contentHeight = context.contentHeight
        func write(_ text: String, _ row: Int, _ column: Int = 0, style: TextStyle) {
            context.write(text, row: row, column: column, style: style, canvas: &canvas)
        }
        let borderRole: TextRole = element.modalID == nil ? .border : .dialog
        let panelFocused = tree.containsFocus(element, id: focusedID)
        let borderStyle = context.resolved(borderRole, state: panelFocused ? .activeBorder : nil)
        let horizontal = String(repeating: theme.borders.horizontal, count: max(0, contentWidth - 2))
        // A scroll repaint reuses the title and tabs from the previous frame.
        if children.repaintPath == nil {
            write(theme.borders.topLeft + horizontal + (contentWidth > 1 ? theme.borders.topRight : ""), 0, style: borderStyle)
            let marker = panelFocused ? ">" : " "
            if let titleWidth = placement.titleWidth, let header = placement.children.first {
                if titleWidth > 0 {
                    write(marker + metrics.truncate(title, width: titleWidth) + " ", 0, 1, style: context.resolved(.heading))
                }
                paint(header, context: context, scope: children, canvas: &canvas)
            } else if contentWidth > 4 {
                canvas.write(marker + title + " ", x: originX + 1, y: originY, style: context.resolved(.heading), clipWidth: contentWidth - 2)
            }
        }
        if contentHeight > 1 {
            write(
                theme.borders.bottomLeft + horizontal + (contentWidth > 1 ? theme.borders.bottomRight : ""),
                contentHeight - 1,
                style: borderStyle,
            )
        }
        if contentHeight > 2 {
            for line in 1 ..< (contentHeight - 1) {
                write(theme.borders.vertical, line, style: borderStyle)
                if contentWidth > 1 { write(theme.borders.vertical, line, contentWidth - 1, style: borderStyle) }
            }
            if contentWidth > 2, let body = placement.children.last {
                paint(body, context: context, scope: children, canvas: &canvas)
            }
            // A stroke spanning the interior meets both sides of the outline.
            if contentWidth > 2 {
                let interior = (originX + 1) ..< (originX + contentWidth - 1)
                for line in 1 ..< (contentHeight - 1)
                    where canvas.hasHorizontalStroke(columns: interior, row: originY + line) {
                    let style = canvas.cell(atX: originX + 1, y: originY + line)?.style ?? context.resolved(borderRole)
                    write(theme.borders.leftJoin, line, style: style)
                    write(theme.borders.rightJoin, line, contentWidth - 1, style: style)
                }
            }
        }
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
        if placement.backdrop == .dimmed {
            canvas.dimBackdrop(x: rect.column, y: rect.row, width: rect.width, height: rect.height, faintEnabled: backdropFaintEnabled)
        }
        let box = top.rect.translated(column: rect.column, row: rect.row)
        canvas.fill(x: box.column, y: box.row, width: box.width, height: box.height, style: style)
        paint(top, context: context, scope: complete, canvas: &canvas)
    }

    private func paintResizeHandles(
        _ node: LayoutNode, allocation: StackResizeAllocation, context: ElementPaintContext, scope: PaintScope, canvas: inout Canvas,
    ) {
        let style = context.resolved(.accent), glyph = context.theme.borders.cross
        let children = node.children.filter(\.element.isVisible)
        let handles = children.enumerated().compactMap { index, child -> PanelResizeHandle? in
            guard let range = allocation.travel(for: index), range.lowerBound < range.upperBound,
                  let panel = child.resizablePanel, let edge = panel.element.panelResize?.edge,
                  let geometry = panel.mouse, geometry.enabled, let clip = child.mouse?.clip else { return nil }
            let bounds = geometry.bounds
            let border: MouseRect
            if edge.vertical {
                guard bounds.width > 1, bounds.height > 1 else { return nil }
                let row = edge.isEnd ? bounds.row + bounds.height - 1 : bounds.row
                border = MouseRect(column: bounds.column, row: row, width: bounds.width, height: 1)
            } else {
                guard bounds.width > 1, bounds.height > 2 else { return nil }
                let column = edge.isEnd ? bounds.column + bounds.width - 1 : bounds.column
                border = MouseRect(column: column, row: bounds.row + 1, width: 1, height: bounds.height - 2)
            }
            let hit = border.intersecting(geometry.clip).intersecting(clip)
            guard hit.width > 0, hit.height > 0 else { return nil }
            if panel.element.showsPanelResizeHandle {
                let column = edge == .top ? hit.column + hit.width - 1 : hit.column + hit.width / 2
                let row = hit.row + hit.height / 2
                let canvasColumn = column - scope.columnOffset, canvasRow = row - scope.rowOffset
                var markerStyle = panel.element.styleOverride.applying(to: style)
                if let cell = canvas.cell(atX: canvasColumn, y: canvasRow) { markerStyle.background = cell.style.background }
                canvas.write(glyph, x: canvasColumn, y: canvasRow, style: markerStyle, clipWidth: 1)
            }
            return PanelResizeHandle(index: index, panel: panel, bounds: hit)
        }
        if !handles.isEmpty { node.mouse?.resize = StackResizeGeometry(allocation: allocation, handles: handles) }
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
        let offset = placed.offset, limit = placed.limit
        let childScope = scope.viewport(column: originX, row: originY - offset)
        var inner = Canvas(width: width, height: placed.content.height, viewport: offset ..< (offset + height))
        inner.fill(x: 0, y: offset, width: width, height: height, style: context.resolved(.normal))
        paintContent(layout, node: node, context: context.placingContent(in: placed.content, scope: childScope),
                     children: childScope, targeted: false, canvas: &inner)
        var state = states[viewport.stateKey]
        state.viewport.height = height
        state.viewport.limit = limit
        state.viewport.offset = offset
        states[viewport.stateKey] = state
        canvas.composite(inner, x: originX, y: originY)
        if width < context.contentWidth { paintScrollbar(context, offset: offset, limit: limit, canvas: &canvas) }
    }

    func paintScrollbar(_ context: ElementPaintContext, offset: Int, limit: Int, canvas: inout Canvas) {
        let column = context.originX + context.contentWidth - 1
        let height = context.contentHeight
        guard limit > 0 else {
            canvas.fill(x: column, y: context.originY, width: 1, height: height, style: context.resolved(.normal))
            return
        }
        let thumbHeight = max(1, height * height / (height + limit))
        let thumbStart = context.originY + (offset * (height - thumbHeight) + limit / 2) / limit
        let thumb = thumbStart ..< thumbStart + thumbHeight
        let rows = (context.originY ..< context.originY + height).clamped(to: canvas.visibleRows)
        let trackStyle = context.resolved(.muted), thumbStyle = context.resolved(.accent)
        let borders = context.theme.borders
        for row in rows {
            let onThumb = thumb.contains(row)
            canvas.write(onThumb ? borders.scrollbarThumb : borders.vertical, x: column, y: row,
                         style: onThumb ? thumbStyle : trackStyle, clipWidth: 1)
        }
    }
}
