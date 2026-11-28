/// Drawing coordinates and inherited appearance for one assigned content rectangle.
package struct ElementPaintContext {
    package let element: Element
    package let theme: Theme
    package let inherited: StyleOverride
    package let active: Bool
    package let focusedID: String?
    package let content: MouseRect
    package let selectionOwner: ObjectIdentifier?

    package init(element: Element, theme: Theme, inherited: StyleOverride, active: Bool, focusedID: String?, content: MouseRect,
                 selectionOwner: ObjectIdentifier? = nil) {
        self.element = element
        self.theme = theme
        self.inherited = inherited
        self.active = active
        self.focusedID = focusedID
        self.content = content
        self.selectionOwner = selectionOwner
    }

    package var originX: Int { content.column }
    package var originY: Int { content.row }
    package var contentWidth: Int { content.width }
    package var contentHeight: Int { content.height }

    package func placingContent(in rect: MouseRect) -> Self {
        Self(element: element, theme: theme, inherited: inherited, active: active, focusedID: focusedID,
             content: rect, selectionOwner: selectionOwner)
    }

    package func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
        let descendants = inherited.merging(element.styleOverride)
        var style = inherited.applying(to: theme[role])
        if let state { style = theme[state] }
        if !active { style = theme.disabled }
        if style.background == .default { style.background = descendants.background ?? theme.normal.background }
        return element.styleOverride.applying(to: style)
    }

    package func write(_ text: String, row: Int, column: Int = 0, style: TextStyle? = nil, canvas: inout Canvas,
               selection: Canvas.SelectionSource? = nil) {
        guard row >= 0, row < contentHeight, column >= 0, column < contentWidth else { return }
        canvas.write(text, x: originX + column, y: originY + row,
                     style: style ?? resolved(element.textRole), clipWidth: contentWidth - column, selection: selection)
    }

    /// Composites a widget with local drawing coordinates and the content's inherited background.
    package func draw(_ widget: any CustomWidget, in canvas: inout Canvas, focused: Bool? = nil) {
        var surface = Canvas(width: contentWidth, height: contentHeight)
        let background = resolved(.normal)
        surface.fill(x: 0, y: 0, width: surface.width, height: surface.height, style: background)
        let context = WidgetDrawContext(size: content.size, focused: focused ?? (widget.id != nil && widget.id == focusedID),
                                        theme: theme, style: resolved(element.textRole), enabled: active)
        widget.draw(in: &surface, context: context)
        canvas.composite(surface, x: originX, y: originY, fallbackBackground: background.background)
    }
}
