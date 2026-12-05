/// Horizontal actions with application-owned focus and current-destination state.
struct MenuBarWidget: RetainedSurface {
    typealias State = Void
    let id: String
    let items: [MenuItem]
    let selection: String?
    let focusedItem: String?
    let compact: Bool
    var isFocusable: Bool { !items.isEmpty }

    private var focusIndex: Int {
        items.firstIndex { $0.id == focusedItem } ?? items.firstIndex { $0.id == selection } ?? 0
    }

    private func shortcut(_ item: MenuItem) -> String {
        item.shortcut.map { String($0).uppercased() + (compact ? "" : " ") } ?? ""
    }

    private func label(_ item: MenuItem) -> String {
        shortcut(item) + String(item.title.prefix(4096))
    }

    private func width(_ text: String) -> Int {
        text.prefix(4096).reduce(0) { min(4096, $0 + max(1, CellWidth.width(of: $1))) }
    }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        let labels = items.map { label($0) }.joined(separator: " ")
        let markers = items.contains { $0.id == selection } ? 2 : 1
        return WidgetSize(width: min(context.width, width(labels) + markers), height: 1)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Placement {
        let labels = items.map { ($0.id == selection ? "*" : "") + label($0) }
        var widths = labels.map { width($0) + 1 }
        let selectedIndex = items.firstIndex { $0.id == selection } ?? 0
        let focusIndex = self.focusIndex
        let available = context.size.width
        let unfocused = itemLayout(widths: widths, target: selectedIndex, available: available)
        // Focus is resolved separately from allocation. The marker can shift later targets.
        if !items.isEmpty { widths[focusIndex] = width(">" + labels[focusIndex]) + 1 }
        let focused = itemLayout(widths: widths, target: focusIndex, available: available)
        return Placement(widget: self, focusIndex: focusIndex, geometry: .init(unfocused: unfocused, focused: focused))
    }

    private func itemLayout(widths: [Int], target: Int, available: Int) -> [Placement.Item] {
        guard !items.isEmpty else { return [] }
        var start = 0
        var used = 0
        for index in 0...target {
            used += widths[index]
            while used - 1 > available && start < index {
                used -= widths[start]
                start += 1
            }
        }
        var column = 0
        var placed: [Placement.Item] = []
        for index in start..<items.count {
            guard column < available else { break }
            let end = min(column + widths[index] - 1, available)
            placed.append(.init(index: index, id: items[index].id, columns: column..<end))
            column += widths[index]
        }
        return placed
    }

    func respond(to event: TerminalEvent, context: SurfaceInput<Placement.Geometry>, state: inout Void) -> UIEventResult? {
        switch event {
        case let .key(key):
            return respond(to: key, context: context)
        case let .mouse(mouse):
            guard let id = context.hit?.id else {
                return mouse.kind == .press ? .rebuild(action: nil) : nil
            }
            switch mouse.kind {
            case .press:
                return .rebuild(action: .selectionChanged(context.id, id))
            case .release:
                guard let item = items.first(where: { $0.id == id }) else { return nil }
                return .rebuild(action: item.unavailableReason == nil ? activation(id, context: context) : nil)
            default:
                return nil
            }
        }
    }

    private func activation(_ itemID: String, context: SurfaceInput<Placement.Geometry>) -> UIAction {
        context.activation(itemID, fallback: itemID == id ? context.id : itemID)
    }

    struct Placement: RetainedSurfacePlacement {
        struct Item {
            let index: Int
            let id: String
            let columns: Range<Int>
        }

        struct Geometry {
            let unfocused: [Item]
            let focused: [Item]

            func items(focused: Bool) -> [Item] { focused ? self.focused : unfocused }
        }

        let widget: MenuBarWidget
        let focusIndex: Int
        let geometry: Geometry

        var input: Geometry? { geometry }

        static func hit(at mouse: MouseEvent, input: Geometry, context: SurfaceTargetContext) -> SurfaceHit? {
            guard mouse.row == 0 else { return nil }
            return input.items(focused: context.focused).first { $0.columns.contains(mouse.column) }
                .map { SurfaceHit(id: $0.id, matchesRelease: true) }
        }

        func draw(in drawing: inout SurfaceDrawing) {
            let background = drawing.resolved(.normal)
            let baseStyle = drawing.resolved(drawing.role)
            drawing.fill(style: background)
            for entry in geometry.items(focused: drawing.focused) {
                let item = widget.items[entry.index]
                let column = entry.columns.lowerBound
                let focused = drawing.focused && entry.index == focusIndex
                let selected = item.id == widget.selection
                let available = drawing.enabled && item.unavailableReason == nil
                var style = !available ? drawing.theme.disabled :
                    focused ? drawing.theme.focused : selected ? drawing.theme.selection : baseStyle
                if style.background == .default {
                    style.background = baseStyle.background == .default ? background.background : baseStyle.background
                }
                let prefix = (focused ? ">" : "") + (selected ? "*" : "")
                drawing.write(prefix, row: 0, column: column, style: style)
                var shortcutStyle = style
                if available {
                    shortcutStyle.foreground = drawing.theme.muted.foreground
                    shortcutStyle.bold = false
                }
                let shortcut = widget.shortcut(item)
                drawing.write(shortcut, row: 0, column: column + widget.width(prefix), style: shortcutStyle)
                drawing.write(String(item.title.prefix(4096)), row: 0, column: column + widget.width(prefix + shortcut), style: style)
            }
        }
    }

    private func respond(to key: KeyEvent, context: SurfaceInput<Placement.Geometry>) -> UIEventResult? {
        guard !items.isEmpty else { return nil }
        let focusIndex = self.focusIndex
        let next: Int
        switch key {
        case .left: next = max(0, focusIndex - 1)
        case .right: next = min(items.count - 1, focusIndex + 1)
        case .home: next = 0
        case .end: next = items.count - 1
        case .enter, .character(" "):
            guard items[focusIndex].unavailableReason == nil else { return .rebuild(action: nil) }
            return .rebuild(action: activation(items[focusIndex].id, context: context))
        case .character(let character):
            guard let item = items.first(where: { $0.shortcut.map { String($0).lowercased() } == String(character).lowercased() })
            else { return nil }
            guard item.unavailableReason == nil else { return .rebuild(action: nil) }
            return .rebuild(action: activation(item.id, context: context))
        default: return nil
        }
        return .rebuild(action: .selectionChanged(context.id, items[next].id))
    }
}
