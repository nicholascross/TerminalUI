/// A controlled tab strip. The application applies selection actions to its next view.
struct TabsWidget: RetainedSurface {
    typealias State = Void
    let tabs: [Tab]
    let selection: String?
    var headerShortcutHints: [String: String]? = nil
    var isFocusable: Bool { !tabs.isEmpty }
    var selectedLabelWidth: Int {
        tabs.first(where: { $0.id == selection }).map { min(4096, width(of: $0.title) + 2) } ?? 0
    }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        let width = totalWidth(of: visibleLabels(width: context.width))
        return WidgetSize(width: min(4096, context.width, width), height: 1)
    }

    private func labels(includeHints: Bool = false) -> [String] {
        tabs.map { tab in
            let selected = tab.id == selection
            guard let headerShortcutHints else {
                return " " + (selected ? "*" : " ") + tab.title + " "
            }
            let hint = includeHints ? headerShortcutHints[tab.id].map { " " + $0 } ?? "" : ""
            return " " + tab.title + hint + " "
        }
    }

    private func width(of label: String) -> Int {
        label.prefix(4096).reduce(0) { $0 + max(1, CellWidth.width(of: $1)) }
    }

    private func totalWidth(of labels: [String]) -> Int {
        labels.reduce(0) { min(4097, $0 + width(of: $1)) }
    }

    private func visibleLabels(width available: Int) -> [String] {
        let hintedLabels = labels(includeHints: true)
        return headerShortcutHints != nil && totalWidth(of: hintedLabels) > available
            ? labels() : hintedLabels
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Placement {
        let available = context.size.width
        let labels = visibleLabels(width: available)
        let widths = labels.map { width(of: $0) }
        let selectedIndex = tabs.firstIndex { $0.id == selection } ?? 0
        let focusID = headerShortcutHints == nil && !tabs.isEmpty ? tabs[selectedIndex].id : nil
        var start = 0
        var used = 0
        if !tabs.isEmpty {
            for index in 0...selectedIndex {
                used += widths[index]
                while used > available && start < index {
                    used -= widths[start]
                    start += 1
                }
            }
        }
        var column = 0
        var items: [Placement.Item] = []
        for index in start..<tabs.count {
            guard column < available else { break }
            let id = tabs[index].id
            let end = min(column + widths[index], available)
            items.append(.init(id: id, columns: column..<end, label: labels[index],
                               selected: id == selection, showsFocusMarker: id == focusID))
            column += widths[index]
        }
        return Placement(items: items)
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<[Placement.Item]>, state: inout Void) -> UIEventResult? {
        switch event {
        case let .key(key):
            return respond(to: key, context: context)
        case let .mouse(mouse):
            guard mouse.kind == .press else { return nil }
            let action = context.hit.flatMap { $0.id == selection ? nil : UIAction.selectionChanged(context.id, $0.id) }
            return .rebuild(action: action)
        }
    }

    struct Placement: RetainedSurfacePlacement {
        struct Item {
            let id: String
            let columns: Range<Int>
            let label: String
            let selected: Bool
            let showsFocusMarker: Bool
        }

        let items: [Item]
        var input: [Item]? { items }

        static func hit(at mouse: MouseEvent, input: [Item], context: SurfaceTargetContext) -> SurfaceHit? {
            guard mouse.row == 0 else { return nil }
            return input.first { $0.columns.contains(mouse.column) }.map { SurfaceHit(id: $0.id) }
        }

        func draw(in drawing: inout SurfaceDrawing) {
            let background = drawing.resolved(.normal)
            let baseStyle = drawing.resolved(drawing.role)
            drawing.fill(style: background)
            for item in items {
                var style = !drawing.enabled ? drawing.theme.disabled : item.selected ? drawing.theme.selection : baseStyle
                if style.background == .default { style.background = background.background }
                let label = drawing.focused && item.showsFocusMarker ? ">" + item.label.dropFirst() : item.label
                drawing.write(label, row: 0, column: item.columns.lowerBound, style: style, width: item.columns.count)
            }
        }
    }

    private func respond(to key: KeyEvent, context: SurfaceInput<[Placement.Item]>) -> UIEventResult? {
        guard !tabs.isEmpty else { return nil }
        let current = tabs.firstIndex { $0.id == selection }
        let next: Int
        switch key {
        case .left: next = max(0, (current ?? 0) - 1)
        case .right: next = min(tabs.count - 1, (current ?? -1) + 1)
        case .home: next = 0
        case .end: next = tabs.count - 1
        default: return nil
        }
        return .rebuild(action: tabs[next].id == selection ? nil : .selectionChanged(context.id, tabs[next].id))
    }
}
