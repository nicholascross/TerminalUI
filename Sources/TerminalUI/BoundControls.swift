import TerminalUICore

@MainActor
func bound(
    _ element: Element,
    event: ElementBehaviorEvent,
    id: String,
    tracked: Bool,
    setter: @escaping (String) -> Void,
) -> Element {
    var value = element
    var behavior = ElementBehavior(event, id: id) { payload in if let payload { setter(payload) } }
    behavior.requiresRefresh = !tracked
    value.behaviors.append(behavior)
    return value
}

extension TextField {
    public init(id: String, text: Binding<String>, placeholder: String = "") {
        self.makeElement = {
            bound(.textField(id: id, value: text.wrappedValue, placeholder: placeholder), event: .text, id: id, tracked: text.tracksState) {
                text.wrappedValue = $0
            }
        }
    }
}

extension TextEditor {
    public init(id: String, text: Binding<String>, placeholder: String = "") {
        self.makeElement = {
            bound(.textEditor(id: id, value: text.wrappedValue, placeholder: placeholder), event: .text, id: id, tracked: text.tracksState) {
                text.wrappedValue = $0
            }
        }
    }
}

extension List {
    public init(id: String, rows: [ListRow], selection: Binding<String?>, lineLimit: Int = 1, rowSpacing: Int = 0) {
        self.makeElement = {
            bound(
                .list(id: id, rows: rows, selection: selection.wrappedValue, lineLimit: lineLimit, rowSpacing: rowSpacing),
                event: .selection,
                id: id,
                tracked: selection.tracksState,
            ) { selection.wrappedValue = $0 }
        }
    }
}

extension MultiSelectList {
    public init(
        id: String, rows: [ListRow], selection: Binding<Set<String>>, axis: StackLayout.Axis = .vertical,
        lineLimit: Int = 1, spacing: Int = 0,
    ) {
        self.makeElement = {
            let element = Element.multiSelectList(id: id, rows: rows, selection: selection.wrappedValue,
                                                  axis: axis, lineLimit: lineLimit, spacing: spacing)
            return bound(element, event: .selection, id: id, tracked: selection.tracksState) { rowID in
                var selected = selection.wrappedValue
                if !selected.insert(rowID).inserted { selected.remove(rowID) }
                selection.wrappedValue = selected
            }
        }
    }
}

extension Table {
    public init(id: String, columns: [TableColumn], rows: [TableRow], selection: Binding<String?>, bordered: Bool = false) {
        self.makeElement = {
            bound(
                .table(id: id, columns: columns, rows: rows, selection: selection.wrappedValue, bordered: bordered),
                event: .selection,
                id: id,
                tracked: selection.tracksState,
            ) { selection.wrappedValue = $0 }
        }
    }
}

extension SegmentedPicker {
    public init(id: String, tabs: [Tab], selection: Binding<String?>) {
        self.makeElement = {
            bound(
                .segmentedPicker(id: id, tabs: tabs, selection: selection.wrappedValue)
                    .layoutSizing(width: .flexible(), height: .fixed(1)),
                event: .selection,
                id: id,
                tracked: selection.tracksState,
            ) { selection.wrappedValue = $0 }
        }
    }
}

extension List {
    public init(id: String, rows: [ListRow], selection: Binding<String>, lineLimit: Int = 1, rowSpacing: Int = 0) {
        self.init(id: id, rows: rows, selection: selection.optionalSelection, lineLimit: lineLimit, rowSpacing: rowSpacing)
    }
}

extension Table {
    public init(id: String, columns: [TableColumn], rows: [TableRow], selection: Binding<String>, bordered: Bool = false) {
        self.init(id: id, columns: columns, rows: rows, selection: selection.optionalSelection, bordered: bordered)
    }
}

extension SegmentedPicker {
    public init(id: String, tabs: [Tab], selection: Binding<String>) { self.init(id: id, tabs: tabs, selection: selection.optionalSelection) }
}

extension Binding where Value == String {
    var optionalSelection: Binding<String?> {
        var binding = Binding<String?>(get: { wrappedValue }, set: { if let value = $0 { wrappedValue = value } })
        binding.tracksState = tracksState
        return binding
    }
}
