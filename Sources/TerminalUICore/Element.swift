/// A value describing a terminal interface. Rebuild it from application state after actions.
public struct Element {
    package indirect enum Kind {
        case text(TextContent)
        case button(String, String)
        case field(String, String, String, Bool)
        case list(String, [ListRow], String?)
        case table(String, [TableColumn], [TableRow], String?, Bool)
        case custom(any CustomWidget)
        case spacer, divider
        case container(ElementContainer)
        case component(any ComponentDescriptor)
        case boundary(ComponentBoundary, Element)
    }
    package var deferredModifiers: [@MainActor (Element) -> Element] = []
    package var compositionPath: [CompositionAddress]?
    package var viewID: AnyHashable?
    package var scopeID: AnyHashable?
    package var kind: Kind
    package var actionHandlers: [@MainActor (UIAction) -> Bool] = []
    package var behaviors: [ElementBehavior] = []
    package var widthRule: LayoutSize = .content
    package var heightRule: LayoutSize = .content
    package var insets = Insets()
    package var textRole: TextRole = .normal
    package var styleOverride = StyleOverride()
    package var alignment: Alignment?
    package var visibilityID: String?
    package var isVisible = true
    package var isEnabled = true
    package var isTextSelectable = false
    package var wrapsParagraph = true
    package var submitID: String?
    package var menuResultsID: String?
    package var dismissalButtonID: String?
    package var allowsFocus = true
    package var prefersInitialFocus = false
    package var focusValue: ViewID?
    package var focusValueObservers: [FocusValueObserver] = []
    /// Callback menu actions are local addresses; ordinary MenuItem payloads remain application IDs.
    package var localMenuActionIDs: [String: String] = [:]
    package var isCollectionMenu = false
    package var menuActivationObservers: [@MainActor () -> Void] = []
    package var listLineLimit = 1
    package var listRowSpacing = 0
    package var listAxis: StackLayout.Axis = .vertical
    package var multiSelection: Set<String>?
    package var listPrefixWidth: Int { multiSelection == nil ? 2 : 6 }
    package var keyActions: [(key: KeyEvent, actionID: String, hint: String?)] = []
    package var shortcutHints = ""
    package var menuShortcutItems: [MenuItem] = []
    package var selectionShortcuts: [(key: KeyEvent, value: String?)] = []
    package var layoutWidth: LayoutPreference = .automatic
    package var layoutHeight: LayoutPreference = .automatic
    package var hasExplicitWidth = false
    package var hasExplicitHeight = false
    package var panelResize: PanelResize?
    package var panelTabLabelWidth = 0
    package var showsPanelResizeHandle = true
    package var panelResizeDidEnd: (@MainActor (Int) -> Void)?

    public static func text(_ value: String) -> Self { .init(kind: .text(.line(value))) }
    public static func paragraph(_ value: String) -> Self { .init(kind: .text(.paragraph(.plain(value)))) }
    public static func paragraph(_ spans: [TextSpan]) -> Self { .init(kind: .text(.paragraph(.styled(spans)))) }
    /// Set to false to give each source line one row and clip overflow at the right edge.
    public func wrapping(_ enabled: Bool) -> Self {
        switch kind {
        case .text(.paragraph):
            var copy = self
            copy.wrapsParagraph = enabled
            return copy
        default:
            return self
        }
    }
    public static func statusBar(_ value: String) -> Self { .text(value).role(.secondary) }
    public static func column(spacing: Int = 0, _ children: [Self]) -> Self {
        .container(.init(layout: .stack(axis: .vertical, spacing: max(0, spacing)), children: children))
    }

    public static func row(spacing: Int = 0, _ children: [Self]) -> Self {
        .container(.init(layout: .stack(axis: .horizontal, spacing: max(0, spacing)), children: children))
    }
    public static func panel(title: String, content: Self) -> Self { panel(title: title, content: content, header: nil) }

    package static func panel(title: String, content: Self, header: Self?) -> Self {
        .container(.init(layout: .frame(title: title), children: header.map { [$0, content] } ?? [content]))
    }

    /// Enables dragging one border of this panel in a row or column. Sizes include borders and padding.
    /// Set `showsHandle` to false to keep the standard border while allowing dragging.
    /// Supply a saved `preferredSize` to restore it. A terminal host calls `onResize` after a changed size is committed.
    public func resizable(
        id: String, edge: PanelResizeEdge, minimum: Int = 0, maximum: Int? = nil,
        preferredSize: Int? = nil, showsHandle: Bool = true, onResize: (@MainActor (Int) -> Void)? = nil,
    ) -> Self {
        guard let container, container.frameTitle != nil, container.modalID == nil else { return self }
        var copy = self
        copy.panelResize = PanelResize(id: id, edge: edge, minimum: minimum, maximum: maximum, preferredSize: preferredSize)
        copy.showsPanelResizeHandle = showsHandle
        copy.panelResizeDidEnd = onResize
        return copy
    }
    public static func button(_ title: String, id: String) -> Self { button(title, id: id, focusable: true) }

    /// Set `focusable` to false to exclude the button from focus while keeping it clickable.
    public static func button(_ title: String, id: String, focusable: Bool) -> Self {
        var element = Self(kind: .button(title, id))
        element.allowsFocus = focusable
        return element
    }
    /// Switch sections with Left/Right or Home/End; selection remains application-owned.
    public static func segmentedPicker(id: String, tabs: [Tab], selection: String?) -> Self {
        .custom(TabsWidget(id: id, tabs: tabs, selection: selection))
    }

    package static func panelTabStrip(id: String, tabs: [Tab], selection: String, shortcutHints: [String: String]) -> Self {
        let strip = TabsWidget(id: id, tabs: tabs, selection: selection, headerShortcutHints: shortcutHints)
        var element = Self.custom(strip)
        element.allowsFocus = false
        element.panelTabLabelWidth = strip.selectedLabelWidth
        return element
    }

    @available(*, deprecated, renamed: "segmentedPicker(id:tabs:selection:)")
    public static func tabs(id: String, tabs: [Tab], selection: String?) -> Self {
        segmentedPicker(id: id, tabs: tabs, selection: selection)
    }
    /// A passive, textual percentage. Values are clamped to 0...1; non-finite values display 0%.
    public static func progress(_ value: Double) -> Self {
        let fraction = value.isFinite ? min(1, max(0, value)) : 0
        return .text("\(Int((fraction * 100).rounded()))%")
    }
    public static func textField(id: String, value: String, placeholder: String = "") -> Self { .init(kind: .field(id, value, placeholder, false)) }
    public static func textEditor(id: String, value: String, placeholder: String = "") -> Self { .init(kind: .field(id, value, placeholder, true)) }
    /// Makes Enter activate the supplied action in this editor. Shift+Enter inserts a newline when reported by the terminal.
    public func onSubmit(_ id: String) -> Self {
        var copy = self
        copy.submitID = id
        return copy
    }
    /// Activates an action for this key when the control has focus. Paste remains a separate event.
    public func onKey(_ key: KeyEvent, activate id: String) -> Self {
        onKey(key, activate: id, hint: nil)
    }

    package func onKey(_ key: KeyEvent, activate id: String, hint: String?) -> Self {
        var copy = self
        copy.keyActions.append((key, id, hint))
        return copy
    }

    package var focusedShortcutHints: String {
        var seen: [KeyEvent] = []
        var hints = shortcutHints.isEmpty ? [] : [shortcutHints]
        for binding in keyActions where !seen.contains(binding.key) {
            seen.append(binding.key)
            if let hint = binding.hint { hints.append(hint) }
        }
        return hints.joined(separator: " · ")
    }
    /// Wrap titles within a bounded number of lines, with optional space between rows.
    public static func list(id: String, rows: [ListRow], selection: String?, lineLimit: Int = 1, rowSpacing: Int = 0) -> Self {
        var element = Self(kind: .list(id, rows, selection))
        element.listLineLimit = min(4096, max(1, lineLimit))
        element.listRowSpacing = min(4096, max(0, rowSpacing))
        return element
    }

    /// Displays checkable rows along an axis. Space and primary clicks emit `.selectionChanged` with the toggled row ID.
    public static func multiSelectList(
        id: String, rows: [ListRow], selection: Set<String>, axis: StackLayout.Axis = .vertical,
        lineLimit: Int = 1, spacing: Int = 0,
    ) -> Self {
        var element = list(id: id, rows: rows, selection: nil, lineLimit: lineLimit, rowSpacing: spacing)
        element.multiSelection = selection
        element.listAxis = axis
        return element
    }

    /// A table with a fixed header and application-owned row selection.
    /// Set `bordered` to draw an outline, column dividers and a header separator.
    public static func table(id: String, columns: [TableColumn], rows: [TableRow], selection: String?, bordered: Bool = false) -> Self {
        .init(kind: .table(id, columns, rows, selection, bordered))
    }
    /// When following the end, appended content stays visible until the user scrolls up.
    public static func scrollView(id: String, content: Self, followsEnd: Bool = false) -> Self {
        scrollView(id: id, content: content, followsEnd: followsEnd, showsScrollbar: false)
    }

    /// An enabled scrollbar reserves one trailing column when space permits and appears when content overflows.
    public static func scrollView(id: String, content: Self, followsEnd: Bool = false, showsScrollbar: Bool) -> Self {
        .container(.init(layout: .fill, children: [content],
                         viewport: .init(id: id, followsEnd: followsEnd, showsScrollbar: showsScrollbar)))
    }

    public static func dialog(id: String, title: String, content: Self) -> Self {
        dialog(id: id, title: title, content: content, compact: false)
    }

    package static func dialog(id: String, title: String, content: Self, compact: Bool) -> Self {
        let presentation: ElementContainer.LayerPresentation? = compact ? .init(horizontal: .center, vertical: .center, backdrop: .dimmed) {
            available, intrinsic, fitting in
            let maxWidth = min(64, available.width > 8 ? available.width - 2 : available.width)
            let maxHeight = available.height > 6 ? available.height - 2 : available.height
            let width = min(maxWidth, max(CellWidth.length(of: title) + 4, intrinsic(maxWidth).width))
            let height = min(maxHeight, fitting(LayoutProposal(width: width, height: maxHeight)).height)
            return WidgetSize(width: width, height: height)
        } : nil
        return .container(.init(layout: .frame(title: title), children: [content], modalID: id, layerPresentation: presentation))
    }
    public static func custom(_ widget: any CustomWidget) -> Self { .init(kind: .custom(widget)) }
    /// Hosts ordinary children using a custom measurement and placement strategy.
    public static func layout(_ strategy: any ElementLayout, children: [Self]) -> Self {
        .container(.init(layout: .custom(strategy), children: children))
    }

    package static func container(_ container: ElementContainer) -> Self { .init(kind: .container(container)) }

    public static func spacer() -> Self { .init(kind: .spacer, widthRule: .fill(), heightRule: .fill()) }
    public static func divider() -> Self { .init(kind: .divider) }
    public func overlay(_ element: Self?) -> Self {
        element.map { .container(.init(layout: .overlay, children: [self, $0], childInput: .topmost)) } ?? self
    }
    public func width(_ rule: LayoutSize) -> Self {
        var copy = self
        copy.widthRule = rule
        copy.hasExplicitWidth = true
        copy.layoutWidth = .automatic
        return copy
    }
    public func height(_ rule: LayoutSize) -> Self {
        var copy = self
        copy.heightRule = rule
        copy.hasExplicitHeight = true
        copy.layoutHeight = .automatic
        return copy
    }
    /// Supplies preferences to negotiated parents without changing ordinary stack sizing.
    public func layoutSizing(width: LayoutPreference = .automatic, height: LayoutPreference = .automatic) -> Self {
        var copy = self
        copy.layoutWidth = width
        copy.layoutHeight = height
        return copy
    }
    public func padding(_ insets: Insets) -> Self {
        var copy = self
        copy.insets = insets
        return copy
    }
    /// Identifies content for a programmatic keep-visible request.
    public func id(_ value: String) -> Self {
        var copy = self
        copy.visibilityID = value
        return copy
    }
    /// Aligns text within its width or children across a stack.
    public func alignment(_ value: Alignment) -> Self {
        var copy = self
        copy.alignment = value
        return copy
    }
    public func role(_ value: TextRole) -> Self {
        var copy = self
        copy.textRole = value
        return copy
    }
    /// Overrides only specified properties; on containers these properties are inherited.
    public func style(_ value: StyleOverride) -> Self {
        var copy = self
        copy.styleOverride = copy.styleOverride.merging(value)
        return copy
    }
    public func foreground(_ value: TextStyle.Color) -> Self { style(.init(foreground: value)) }
    public func background(_ value: TextStyle.Color) -> Self { style(.init(background: value)) }
    public func bold(_ value: Bool = true) -> Self { style(.init(bold: value)) }
    public func dim(_ value: Bool = true) -> Self { style(.init(dim: value)) }
    public func italic(_ value: Bool = true) -> Self { style(.init(italic: value)) }
    public func underline(_ value: Bool = true) -> Self { style(.init(underline: value)) }
    public func visible(_ value: Bool) -> Self {
        var copy = self
        copy.isVisible = value
        return copy
    }
    /// Allows mouse text selection on this text or paragraph when the host enables copy on select.
    public func textSelection(_ enabled: Bool = true) -> Self {
        var copy = self
        copy.isTextSelectable = enabled
        return copy
    }
    public func enabled(_ value: Bool) -> Self {
        var copy = self
        copy.isEnabled = value
        return copy
    }
}
