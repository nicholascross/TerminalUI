import TerminalUICore

/// Changes layout direction without replacing the mounted content.
public struct Stack<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let axis: StackLayout.Axis
    let spacing: Int
    let alignment: Alignment
    let content: Content
    public init(axis: StackLayout.Axis, spacing: Int = 0, alignment: Alignment = .leading, @ViewBuilder content: () -> Content) {
        self.axis = axis
        self.spacing = spacing
        self.alignment = alignment
        self.content = content()
    }
    package func lower(path: [CompositionAddress]) -> [Element] {
        var element = Element.layout(StackLayout(axis: axis, spacing: spacing, alignment: alignment), children: lowerView(content, path: path))
        element.compositionPath = path
        return [element]
    }
}

public struct Column<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let spacing: Int
    let alignment: Alignment
    let content: Content
    public init(spacing: Int = 0, alignment: Alignment = .leading, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = content()
    }
    package func lower(path: [CompositionAddress]) -> [Element] {
        var element = Element.layout(StackLayout(axis: .vertical, spacing: spacing, alignment: alignment), children: lowerView(content, path: path))
        element.compositionPath = path
        return [element]
    }
}

public struct Row<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let spacing: Int
    let alignment: Alignment
    let content: Content
    public init(spacing: Int = 0, alignment: Alignment = .leading, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = content()
    }
    package func lower(path: [CompositionAddress]) -> [Element] {
        var element = Element.layout(StackLayout(axis: .horizontal, spacing: spacing, alignment: alignment), children: lowerView(content, path: path))
        element.compositionPath = path
        return [element]
    }
}

public struct Panel<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let title: String
    let content: Content
    private let tabConfiguration: PanelTabConfiguration?
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        self.tabConfiguration = nil
    }

    /// Shows the selected page and places the tab strip beside the panel title.
    public init(_ title: String, selection: Binding<String?>, @PanelTabBuilder content: () -> [PanelTab])
    where Content == EmptyView {
        self.title = title
        self.content = EmptyView()
        self.tabConfiguration = PanelTabConfiguration(title: title, tabs: content(), selection: selection)
    }

    public init(_ title: String, selection: Binding<String>, @PanelTabBuilder content: () -> [PanelTab])
    where Content == EmptyView {
        self.init(title, selection: selection.optionalSelection, content: content)
    }

    package func lower(path: [CompositionAddress]) -> [Element] {
        var element: Element
        if let tabConfiguration {
            element = .component(ViewDescriptor(value: tabConfiguration))
        } else {
            element = .panel(title: title, content: rootElement(lowerView(content, path: path)))
        }
        element.compositionPath = path
        return [element]
    }
}

public struct ScrollView<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let id: String
    let followsEnd: Bool
    let showsScrollbar: Bool
    let content: Content
    public init(id: String, followsEnd: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(id: id, followsEnd: followsEnd, showsScrollbar: false, content: content)
    }

    /// An enabled scrollbar reserves one trailing column when space permits and appears when content overflows.
    public init(id: String, followsEnd: Bool = false, showsScrollbar: Bool, @ViewBuilder content: () -> Content) {
        self.id = id
        self.followsEnd = followsEnd
        self.showsScrollbar = showsScrollbar
        self.content = content()
    }
    package func lower(path: [CompositionAddress]) -> [Element] {
        var element = Element.scrollView(id: id, content: rootElement(lowerView(content, path: path)),
                                         followsEnd: followsEnd, showsScrollbar: showsScrollbar)
        element.compositionPath = path
        return [element]
    }
}

public struct Dialog<Content: TerminalView>: PrimitiveView {
    public typealias Body = Never
    let id: String
    let title: String
    let content: Content
    private let compact: Bool
    public init(id: String, title: String, @ViewBuilder content: () -> Content) {
        self.init(id: id, title: title, compact: false, content: content)
    }

    /// A compact dialog displays over the workspace when used as the content of an overlay.
    public init(id: String, title: String, compact: Bool, @ViewBuilder content: () -> Content) {
        self.id = id
        self.title = title
        self.compact = compact
        self.content = content()
    }
    package func lower(path: [CompositionAddress]) -> [Element] {
        var element = Element.dialog(id: id, title: title, content: rootElement(lowerView(content, path: path)))
        element.isCompactDialog = compact
        element.compositionPath = path
        return [element]
    }
}
