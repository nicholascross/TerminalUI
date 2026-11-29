/// Layout and drawing for a title, optional header, and outlined content area.
struct Outline: ElementLayout {
    let title: String
    let hasHeader: Bool
    let minimumHeaderWidth: Int

    var preservesChildSlots: Bool { true }
    var hasOrderedDisjointPlacements: Bool { true }
    var measurementKey: AnyHashable? { hasHeader ? AnyHashable(title) : AnyHashable(false) }
    var placementKey: AnyHashable? { PlacementPolicy(title: title, hasHeader: hasHeader, minimumHeaderWidth: minimumHeaderWidth) }

    private struct PlacementPolicy: Hashable {
        let title: String
        let hasHeader: Bool
        let minimumHeaderWidth: Int
    }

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

    func sizing(subviews: [LayoutSubview]) -> (width: LayoutPreference, height: LayoutPreference) {
        sizing(subviews: subviews, insets: .init())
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

    var decoration: ContainerDecoration {
        ContainerDecoration(insets: .all(1), repaintAsUnit: false, paintKey: placementKey, background: drawTitle, foreground: drawBorder)
    }

    private func drawTitle(in drawing: inout SurfaceDrawing) {
        let borders = drawing.theme.borders
        let width = drawing.size.width
        let role: TextRole = drawing.isModal ? .dialog : .border
        let border = drawing.resolved(role, state: drawing.containsFocus ? .activeBorder : nil)
        let horizontal = String(repeating: borders.horizontal, count: max(0, width - 2))
        drawing.write(borders.topLeft + horizontal + (width > 1 ? borders.topRight : ""), row: 0, style: border)
        let marker = drawing.containsFocus ? ">" : " "
        let heading = drawing.resolved(.heading)
        if hasHeader, width > 2 {
            let available = visibleTitleWidth(in: width)
            if available > 0 {
                drawing.write(marker + CellWidth.truncate(title, width: available) + " ", row: 0, column: 1, style: heading)
            }
        } else if width > 4 {
            drawing.write(marker + title + " ", row: 0, column: 1, style: heading, width: width - 2)
        }
    }

    private func drawBorder(in drawing: inout SurfaceDrawing) {
        let borders = drawing.theme.borders
        let width = drawing.size.width, height = drawing.size.height
        let role: TextRole = drawing.isModal ? .dialog : .border
        let border = drawing.resolved(role, state: drawing.containsFocus ? .activeBorder : nil)
        if height > 1 {
            let horizontal = String(repeating: borders.horizontal, count: max(0, width - 2))
            drawing.write(borders.bottomLeft + horizontal + (width > 1 ? borders.bottomRight : ""), row: height - 1, style: border)
        }
        if height > 2 {
            for row in 1 ..< height - 1 {
                if width > 2, let style = drawing.horizontalStrokeStyle(columns: 1 ..< width - 1, row: row) {
                    drawing.write(borders.leftJoin, row: row, style: style)
                    drawing.write(borders.rightJoin, row: row, column: width - 1, style: style)
                } else {
                    drawing.write(borders.vertical, row: row, style: border)
                    if width > 1 { drawing.write(borders.vertical, row: row, column: width - 1, style: border) }
                }
            }
        }
    }

    static func resizeHandle(edge: PanelResizeEdge, visible: Bool) -> LayoutResizeHandle {
        let draw: ((TextStyle, inout SurfaceDrawing) -> Void)? = visible ? { style, drawing in
            let column = edge == .top ? drawing.size.width - 1 : drawing.size.width / 2
            let row = drawing.size.height / 2
            var marker = style
            if let background = drawing.background(column: column, row: row) { marker.background = background }
            drawing.write(drawing.theme.borders.cross, row: row, column: column, style: marker, width: 1)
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
