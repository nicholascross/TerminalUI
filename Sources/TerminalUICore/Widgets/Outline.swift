/// Layout and drawing for a title, optional header, and outlined content area.
struct Outline: ContainerLayout {
    let title: String
    let hasHeader: Bool
    let minimumHeaderWidth: Int

    var preservesChildSlots: Bool { true }
    var hasOrderedDisjointPlacements: Bool { true }
    var measurementKey: AnyHashable? { hasHeader ? AnyHashable(title) : AnyHashable(false) }

    func sizeThatFits(width: Int, subviews: [LayoutSubview]) -> WidgetSize {
        let body = subviews.last?.sizeThatFits(width: max(1, width - 2)) ?? WidgetSize(width: 0, height: 0)
        return fitting(body, headerWidth(available: max(0, width - 2), subviews: subviews))
    }

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        let inner = LayoutProposal(width: proposal.width.map { max(0, $0 - 2) }, height: proposal.height.map { max(0, $0 - 2) })
        let body = subviews.last?.sizeThatFits(inner) ?? WidgetSize(width: 0, height: 0)
        return fitting(body, headerWidth(available: max(0, (proposal.width ?? 4096) - 2), subviews: subviews))
    }

    private func fitting(_ body: WidgetSize, _ heading: Int) -> WidgetSize {
        WidgetSize(width: max(body.width, heading) + 2, height: body.height + 2)
    }

    private func headerWidth(available: Int, subviews: [LayoutSubview]) -> Int {
        guard hasHeader, let header = subviews.first else { return 0 }
        let labelWidth = title.isEmpty ? 0 : CellWidth.length(of: title) + 3
        return min(available, labelWidth + header.sizeThatFits(width: max(1, available - labelWidth)).width)
    }

    func sizing(subviews: [LayoutSubview], insets: Insets) -> (width: LayoutPreference, height: LayoutPreference) {
        guard let body = subviews.last else { return (.content, .content) }
        return (addingBorder(to: body.width, padding: insets.leading + insets.trailing),
                addingBorder(to: body.height, padding: insets.top + insets.bottom))
    }

    private func addingBorder(to size: LayoutPreference, padding: Int) -> LayoutPreference {
        func adjusted(_ value: Int) -> Int { min(4096, max(0, min(4096, value)) + min(4096, padding) + 2) }
        switch size {
        case let .fixed(value): return .fixed(adjusted(value))
        case let .fit(maximum): return .fit(maximum: adjusted(maximum))
        case let .flexible(minimum, maximum, weight):
            return .flexible(minimum: adjusted(minimum), maximum: maximum.map(adjusted), weight: weight)
        default: return .content
        }
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        var result: [LayoutPlacement] = []
        if hasHeader, size.width > 2, let header = subviews.first {
            let labelWidth = visibleTitleWidth(in: size.width)
            let offset = labelWidth == 0 ? 0 : labelWidth + 3
            let width = header.sizeThatFits(width: size.width - 2 - offset).width
            result.append(LayoutPlacement(index: 0, x: 1 + offset, y: 0, size: WidgetSize(width: width, height: 1)))
        }
        if size.width > 2, size.height > 2, let body = subviews.indices.last {
            result.append(LayoutPlacement(index: body, x: 1, y: 1, size: WidgetSize(width: size.width - 2, height: size.height - 2)))
        }
        return result
    }

    private func visibleTitleWidth(in width: Int) -> Int {
        min(CellWidth.length(of: title), max(0, width - 2 - minimumHeaderWidth - 3))
    }

    func draw(_ decoration: ElementContainer.DecorationContext, canvas: inout Canvas) {
        let context = decoration.drawing
        let borders = context.theme.borders
        let width = context.contentWidth, height = context.contentHeight
        let role: TextRole = context.element.modalID == nil ? .border : .dialog
        let border = context.resolved(role, state: decoration.containsFocus ? .activeBorder : nil)
        let horizontal = String(repeating: borders.horizontal, count: max(0, width - 2))
        if !decoration.repaintingDescendant {
            context.write(borders.topLeft + horizontal + (width > 1 ? borders.topRight : ""), row: 0, style: border, canvas: &canvas)
            let marker = decoration.containsFocus ? ">" : " "
            let heading = context.resolved(.heading)
            if hasHeader, width > 2 {
                let available = visibleTitleWidth(in: width)
                if available > 0 {
                    context.write(marker + CellWidth.truncate(title, width: available) + " ", row: 0, column: 1,
                                  style: heading, canvas: &canvas)
                }
            } else if width > 4 {
                canvas.write(marker + title + " ", x: context.originX + 1, y: context.originY, style: heading, clipWidth: width - 2)
            }
        }
        if height > 1 {
            context.write(borders.bottomLeft + horizontal + (width > 1 ? borders.bottomRight : ""), row: height - 1,
                          style: border, canvas: &canvas)
        }
        if height > 2 {
            for row in 1 ..< height - 1 {
                context.write(borders.vertical, row: row, style: border, canvas: &canvas)
                if width > 1 {
                    context.write(borders.vertical, row: row, column: width - 1, style: border, canvas: &canvas)
                }
            }
        }
    }

    func joinStrokes(_ decoration: ElementContainer.DecorationContext, canvas: inout Canvas) {
        let context = decoration.drawing
        let width = context.contentWidth, height = context.contentHeight
        guard width > 2, height > 2 else { return }
        let interior = (context.originX + 1) ..< context.originX + width - 1
        let role: TextRole = context.element.modalID == nil ? .border : .dialog
        for row in 1 ..< height - 1 where canvas.hasHorizontalStroke(columns: interior, row: context.originY + row) {
            let style = canvas.cell(atX: interior.lowerBound, y: context.originY + row)?.style ?? context.resolved(role)
            context.write(context.theme.borders.leftJoin, row: row, style: style, canvas: &canvas)
            context.write(context.theme.borders.rightJoin, row: row, column: width - 1, style: style, canvas: &canvas)
        }
    }

    static func resizeHandle(edge: PanelResizeEdge, visible: Bool) -> LayoutResizeHandle {
        let draw: ((MouseRect, Theme, TextStyle, inout Canvas) -> Void)? = visible ? { rect, theme, style, canvas in
            let column = edge == .top ? rect.column + rect.width - 1 : rect.column + rect.width / 2
            let row = rect.row + rect.height / 2
            var marker = style
            if let cell = canvas.cell(atX: column, y: row) { marker.background = cell.style.background }
            canvas.write(theme.borders.cross, x: column, y: row, style: marker, clipWidth: 1)
        } : nil
        return LayoutResizeHandle(bounds: { size in
            if edge.vertical {
                guard size.width > 1, size.height > 1 else { return nil }
                return MouseRect(column: 0, row: edge.isEnd ? size.height - 1 : 0, width: size.width, height: 1)
            }
            guard size.width > 1, size.height > 2 else { return nil }
            return MouseRect(column: edge.isEnd ? size.width - 1 : 0, row: 1, width: 1, height: size.height - 2)
        }, draw: draw, prefersDescendantTargets: edge == .top)
    }
}
