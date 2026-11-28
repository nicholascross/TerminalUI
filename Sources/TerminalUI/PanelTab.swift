import TerminalUICore

/// A page in a tabbed panel. IDs must be unique within the panel.
@MainActor
public struct PanelTab {
    public let id: String
    public let title: String
    let content: AnyTerminalView
    private(set) var shortcuts: [KeyEvent] = []

    public init<Content: TerminalView>(_ title: String, id: String, @ViewBuilder content: () -> Content) {
        self.id = id
        self.title = title
        self.content = AnyTerminalView(content())
    }

    /// Selects this page from anywhere in the active screen or dialog.
    public func keyboardShortcut(_ key: KeyEvent) -> Self {
        var copy = self
        copy.shortcuts.append(key.validatedGlobalShortcut())
        return copy
    }
}

@MainActor
@resultBuilder
public enum PanelTabBuilder {
    public static func buildExpression(_ tab: PanelTab) -> [PanelTab] { [tab] }
    public static func buildBlock(_ parts: [PanelTab]...) -> [PanelTab] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [PanelTab]?) -> [PanelTab] { part ?? [] }
    public static func buildEither(first: [PanelTab]) -> [PanelTab] { first }
    public static func buildEither(second: [PanelTab]) -> [PanelTab] { second }
    public static func buildArray(_ parts: [[PanelTab]]) -> [PanelTab] { parts.flatMap { $0 } }
}

struct PanelTabConfiguration: PrimitiveView {
    typealias Body = Never
    let title: String
    let tabs: [PanelTab]
    let selection: Binding<String?>

    func lower(path: [CompositionAddress]) -> [Element] {
        let ids = Set(tabs.map(\.id))
        precondition(ids.count == tabs.count, "PanelTab IDs must be unique within the panel")
        guard let first = tabs.first else { return [.panel(title: title, content: .column([]))] }
        let selected = selection.wrappedValue.flatMap { ids.contains($0) ? $0 : nil } ?? first.id
        let pages = tabs.flatMap { tab in
            lowerView(tab.content.id(tab.id).visible(tab.id == selected), path: path + [.slot(1)])
        }
        let body = Element.layout(StackLayout(axis: .vertical), children: pages)
        return [.panel(title: title, content: body, header: header(selected: selected))]
    }

    private func header(selected: String) -> Element {
        let id = "@panel-tabs"
        var hints: [String: String] = [:]
        for tab in tabs { hints[tab.id] = tab.shortcuts.first?.focusedShortcutLabel }
        var strip = Element.panelTabStrip(
            id: id, tabs: tabs.map { Tab(id: $0.id, title: $0.title) }, selection: selected, shortcutHints: hints,
        )
        strip.scopeKeyActions = tabs.flatMap { tab in
            tab.shortcuts.map { ($0, tab.id == selected ? nil : .selectionChanged(id, tab.id)) }
        }
        return bound(strip, event: .selection, id: id, tracked: selection.tracksState) {
            selection.wrappedValue = $0
        }
    }
}
