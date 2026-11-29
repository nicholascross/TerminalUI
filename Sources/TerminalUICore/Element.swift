/// A value describing a terminal interface. Rebuild it from application state after actions.
public struct Element {
    package indirect enum Kind {
        case surface(SurfaceElement)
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
    package var isSpacer = false
    package var textRole: TextRole = .normal
    package var styleOverride = StyleOverride()
    package var alignment: Alignment?
    package var visibilityID: String?
    package var isVisible = true
    package var isEnabled = true
    package var isTextSelectable = false
    package var activationControlID: String?
    package var submitID: String?
    package var focusKeyActions: [(key: KeyEvent, destination: String)] = []
    package var dismissalActionID: String?
    package var allowsFocus = true
    package var prefersInitialFocus = false
    package var focusValue: ViewID?
    package var focusValueObservers: [FocusValueObserver] = []
    /// Maps declared local activation addresses while leaving other payloads intact.
    package var localActivationIDs: [String: String] = [:]
    /// An aggregate control can observe accepted child actions through onActivate.
    package var activationObservers: [@MainActor () -> Void]?
    package var keyActions: [(key: KeyEvent, actionID: String, hint: String?)] = []
    package var shortcutHints = ""
    package var scopeKeyActions: [(key: KeyEvent, action: UIAction?)] = []
    package var unavailableActionIDs: Set<String> = []
    package var layoutWidth: LayoutPreference = .automatic
    package var layoutHeight: LayoutPreference = .automatic
    package var hasExplicitWidth = false
    package var hasExplicitHeight = false
    package var layoutResize: LayoutResize?
    package var panelTabLabelWidth = 0
    package var layoutResizeHandle: LayoutResizeHandle?
    package var layoutResizeDidEnd: (@MainActor (Int) -> Void)?

    public static func text(_ value: String) -> Self { .surface(TextSurface(content: .line(value))) }
    public static func paragraph(_ value: String) -> Self { .surface(TextSurface(content: .paragraph(.plain(value)))) }
    public static func paragraph(_ spans: [TextSpan]) -> Self { .surface(TextSurface(content: .paragraph(.styled(spans)))) }
    /// Set to false to give each source line one row and clip overflow at the right edge.
    public func wrapping(_ enabled: Bool) -> Self {
        guard case var .surface(surface) = kind, var text = surface.content.value(as: TextSurface.self),
              case .paragraph = text.content else { return self }
        var copy = self
        text.wraps = enabled
        surface.content = SurfaceImplementation(text)
        copy.kind = .surface(surface)
        return copy
    }
    public static func statusBar(_ value: String) -> Self { .text(value).role(.secondary) }
    public static func column(spacing: Int = 0, _ children: [Self]) -> Self {
        layout(RawStackLayout(axis: .vertical, spacing: max(0, spacing)), children: children)
    }

    public static func row(spacing: Int = 0, _ children: [Self]) -> Self {
        layout(RawStackLayout(axis: .horizontal, spacing: max(0, spacing)), children: children)
    }
    public static func panel(title: String, content: Self) -> Self { panel(title: title, content: content, header: nil) }

    package static func panel(title: String, content: Self, header: Self?) -> Self {
        var container = outlinedContainer(title: title, children: header.map { [$0, content] } ?? [content],
                                          minimumHeaderWidth: header?.panelTabLabelWidth ?? 0)
        if header != nil {
            container.focusDelegation = ElementContainer.FocusDelegation(childIndex: 0, fallbackKeys: [.left, .right], requestsFocusOnPress: true) {
                action, id in
                if case let .selectionChanged(control, _) = action { return control == id }
                return false
            }
        }
        return .container(container)
    }

    private static func outlinedContainer(title: String, children: [Self], minimumHeaderWidth: Int = 0) -> ElementContainer {
        let outline = Outline(title: title, hasHeader: children.count > 1, minimumHeaderWidth: minimumHeaderWidth)
        var container = ElementContainer(layout: .custom(outline), children: children)
        container.decoration = outline.decoration
        container.decorationInsets = outline.decoration.insets
        container.focusesDescendantOnPress = true
        return container
    }

    /// Enables dragging one border of this panel in a row or column. Sizes include borders and padding.
    /// Set `showsHandle` to false to keep the standard border while allowing dragging.
    /// Supply a saved `preferredSize` to restore it. A terminal host calls `onResize` after a changed size is committed.
    public func resizable(
        id: String, edge: PanelResizeEdge, minimum: Int = 0, maximum: Int? = nil,
        preferredSize: Int? = nil, showsHandle: Bool = true, onResize: (@MainActor (Int) -> Void)? = nil,
    ) -> Self {
        guard let container, container.decorationInsets != nil, container.modalID == nil else { return self }
        return resizable(id: id, edge: edge, minimum: minimum, maximum: maximum, preferredSize: preferredSize,
                         handle: Outline.resizeHandle(edge: edge, visible: showsHandle), onResize: onResize)
    }

    /// Offers this child's allocation for negotiation by its parent layout.
    public func resizable(
        id: String, edge: PanelResizeEdge, minimum: Int = 0, maximum: Int? = nil, preferredSize: Int? = nil,
        handle: LayoutResizeHandle, onResize: (@MainActor (Int) -> Void)? = nil,
    ) -> Self {
        resizingLayout(LayoutResize(id: id, edge: edge, minimum: minimum, maximum: maximum, preferredSize: preferredSize),
                       handle: handle, onResize: onResize)
    }

    private func resizingLayout(_ resize: LayoutResize, handle: LayoutResizeHandle,
                                onResize: (@MainActor (Int) -> Void)? = nil) -> Self {
        var copy = self
        copy.layoutResize = resize
        copy.layoutResizeHandle = handle
        copy.layoutResizeDidEnd = onResize
        return copy
    }

    public static func button(_ title: String, id: String) -> Self { button(title, id: id, focusable: true) }

    /// Set `focusable` to false to exclude the button from focus while keeping it clickable.
    public static func button(_ title: String, id: String, focusable: Bool) -> Self {
        var element = Self.surface(ButtonSurface(title: title), id: id, focusable: focusable)
        element.activationControlID = id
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
    public static func textField(id: String, value: String, placeholder: String = "") -> Self {
        .retainedSurface(EditorSurface(value: value, placeholder: placeholder, multiline: false),
                         id: id, focusable: true, stateVariant: false)
    }

    public static func textEditor(id: String, value: String, placeholder: String = "") -> Self {
        .retainedSurface(EditorSurface(value: value, placeholder: placeholder, multiline: true),
                         id: id, focusable: true, scrollable: true, stateVariant: true)
    }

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
        .surface(ListSurface(rows: rows, selection: selection, checkedIDs: nil, axis: .vertical,
                             lineLimit: min(4096, max(1, lineLimit)), rowSpacing: min(4096, max(0, rowSpacing))),
                 id: id, focusable: true, scrollable: true)
    }

    /// Displays checkable rows along an axis. Space and primary clicks emit `.selectionChanged` with the toggled row ID.
    public static func multiSelectList(
        id: String, rows: [ListRow], selection: Set<String>, axis: StackLayout.Axis = .vertical,
        lineLimit: Int = 1, spacing: Int = 0,
    ) -> Self {
        .surface(ListSurface(rows: rows, selection: nil, checkedIDs: selection, axis: axis,
                             lineLimit: min(4096, max(1, lineLimit)), rowSpacing: min(4096, max(0, spacing))),
                 id: id, focusable: true, scrollable: true)
    }

    /// A table with a fixed header and application-owned row selection.
    /// Set `bordered` to draw an outline, column dividers and a header separator.
    public static func table(id: String, columns: [TableColumn], rows: [TableRow], selection: String?, bordered: Bool = false) -> Self {
        .surface(TableSurface(columns: columns, rows: rows, selection: selection, bordered: bordered),
                 id: id, focusable: true, scrollable: true)
    }
    /// When following the end, appended content stays visible until the user scrolls up.
    public static func scrollView(id: String, content: Self, followsEnd: Bool = false) -> Self {
        scrollView(id: id, content: content, followsEnd: followsEnd, showsScrollbar: false)
    }

    /// An enabled scrollbar reserves one trailing column when space permits and appears when content overflows.
    public static func scrollView(id: String, content: Self, followsEnd: Bool = false, showsScrollbar: Bool) -> Self {
        .container(.init(layout: .fill, children: [content],
                         viewport: .init(id: id, followsEnd: followsEnd, decoration: showsScrollbar ? Scrollbar.decoration : nil)))
    }

    public static func dialog(id: String, title: String, content: Self) -> Self {
        dialog(id: id, title: title, content: content, compact: false)
    }

    package static func dialog(id: String, title: String, content: Self, compact: Bool) -> Self {
        let dim: ElementContainer.LayerPresentation.Backdrop = { canvas, bounds, permitsFaint in
            canvas.dimBackdrop(x: bounds.column, y: bounds.row, width: bounds.width, height: bounds.height, faintEnabled: permitsFaint)
        }
        let presentation: ElementContainer.LayerPresentation? = compact ? .init(horizontal: .center, vertical: .center, backdrop: dim) {
            available, intrinsic, fitting in
            let maxWidth = min(64, available.width > 8 ? available.width - 2 : available.width)
            let maxHeight = available.height > 6 ? available.height - 2 : available.height
            let width = min(maxWidth, max(CellWidth.length(of: title) + 4, intrinsic(maxWidth).width))
            let height = min(maxHeight, fitting(LayoutProposal(width: width, height: maxHeight)).height)
            return WidgetSize(width: width, height: height)
        } : nil
        var container = outlinedContainer(title: title, children: [content])
        container.modalID = id
        container.layerPresentation = presentation
        return .container(container)
    }
    public static func custom(_ widget: any CustomWidget) -> Self {
        .surface(LegacyWidgetSurface(widget: widget), id: widget.id, focusable: widget.isFocusable,
                 identityType: type(of: widget), receivesUnaddressedInput: true)
    }
    /// Hosts ordinary children using a custom measurement and placement strategy.
    public static func layout(_ strategy: any ElementLayout, children: [Self]) -> Self {
        .container(.init(layout: .custom(strategy), children: children))
    }

    /// Draws around this container's real children. The layout supplies their positions.
    public func decorated(_ decoration: ContainerDecoration, focusesDescendantOnPress: Bool = false) -> Self {
        guard var container else { return self }
        var copy = self
        container.decoration = decoration
        container.decorationInsets = decoration.insets
        container.focusesDescendantOnPress = focusesDescendantOnPress
        copy.kind = .container(container)
        return copy
    }

    /// Lets a child represent this group and handle keys left unhandled by its peers.
    public func focusDelegating(
        toChild index: Int, fallbackKeys: [KeyEvent], onPress: Bool = false,
        afterAction: @escaping (UIAction, String) -> Bool = { _, _ in false },
    ) -> Self {
        guard var container, container.children.indices.contains(index) else { return self }
        var copy = self
        container.focusDelegation = .init(childIndex: index, fallbackKeys: fallbackKeys, requestsFocusOnPress: onPress,
                                         requestsFocusAfter: afterAction)
        copy.kind = .container(container)
        return copy
    }

    /// Controls keyboard focus eligibility while preserving pointer input.
    public func focusable(_ allowed: Bool) -> Self {
        var copy = self
        copy.allowsFocus = allowed
        return copy
    }

    package static func surface(
        _ surface: some RetainedSurface, id: String? = nil, focusable: Bool = false, scrollable: Bool = false,
        retainsState: Bool = false, stateVariant: AnyHashable? = nil, identityType: Any.Type? = nil,
        receivesUnaddressedInput: Bool = false,
    ) -> Self {
        var element = Self(kind: .surface(SurfaceElement(content: SurfaceImplementation(surface, identityType: identityType), id: id,
                                                         scrollable: scrollable, retainsState: retainsState || scrollable,
                                                         stateVariant: stateVariant, receivesUnaddressedInput: receivesUnaddressedInput)))
        element.allowsFocus = focusable
        return element
    }

    package static func container(_ container: ElementContainer) -> Self { .init(kind: .container(container)) }

    public static func spacer() -> Self {
        var element = Self.surface(EmptySurface())
        element.widthRule = .fill()
        element.heightRule = .fill()
        element.isSpacer = true
        return element
    }
    public static func divider() -> Self { .surface(DividerSurface()) }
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


private struct EmptySurface: RetainedSurface, RetainedSurfacePlacement {
    typealias State = Void
    typealias Input = Void

    var measurementKey: AnyHashable? { 0 }
    var placementKey: AnyHashable? { 0 }

    func layoutPreference(vertical: Bool) -> LayoutPreference { .flexible() }

    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize {
        WidgetSize(width: 0, height: 0)
    }

    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout SurfaceDrawing) {}
}
