import TerminalUICore
import TerminalUILayoutEngine

/// Immutable inputs shared by built-in painters for one assigned content rectangle.
struct ElementPaintContext {
    let element: Element
    let theme: Theme
    let inherited: StyleOverride
    let active: Bool
    let focusedID: String?
    let content: MouseRect
    let bounds: MouseRect
    let manuallyScrolled: Set<WidgetStateKey>

    var originX: Int { content.column }
    var originY: Int { content.row }
    var contentWidth: Int { content.width }
    var contentHeight: Int { content.height }

    func placingContent(in rect: MouseRect, scope: PaintScope) -> Self {
        Self(element: element, theme: theme, inherited: inherited, active: active, focusedID: focusedID,
             content: rect, bounds: scope.terminalBounds(of: rect), manuallyScrolled: manuallyScrolled)
    }

    func resolved(_ role: TextRole, state: TextRole? = nil) -> TextStyle {
        let descendants = inherited.merging(element.styleOverride)
        var style = inherited.applying(to: theme[role])
        if let state { style = theme[state] }
        if !active { style = theme.disabled }
        if style.background == .default { style.background = descendants.background ?? theme.normal.background }
        return element.styleOverride.applying(to: style)
    }

    func write(_ text: String, row: Int, column: Int = 0, style: TextStyle? = nil, canvas: inout Canvas,
               selection: Canvas.SelectionSource? = nil) {
        guard row >= 0, row < contentHeight, column >= 0, column < contentWidth else { return }
        canvas.write(text, x: originX + column, y: originY + row,
                     style: style ?? resolved(element.textRole), clipWidth: contentWidth - column, selection: selection)
    }
}
