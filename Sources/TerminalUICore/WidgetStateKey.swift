package struct WidgetStateKey: Hashable {
    package enum Kind: String, CaseIterable {
        case field, editor, list, table, scroll
        case panelWidth = "panelResize:width"
        case panelHeight = "panelResize:height"
    }

    package let kind: Kind
    package let id: String

    package init(_ kind: Kind, _ id: String) {
        self.kind = kind
        self.id = id
    }

    package init(field id: String, multiline: Bool) {
        self.init(multiline ? .editor : .field, id)
    }
}
