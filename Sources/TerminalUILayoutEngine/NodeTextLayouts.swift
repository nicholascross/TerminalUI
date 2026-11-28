import TerminalUICore
import TerminalUIText

/// Bridges retained layout nodes to a terminal-independent text cache.
package struct NodeTextLayouts {
    let cache: TextLayoutCache
    package let tracksSource: Bool
    package var layoutCount: Int {
        cache.layoutCount
    }

    package init(cache: TextLayoutCache, tracksSource: Bool = false) {
        self.cache = cache
        self.tracksSource = tracksSource
    }

    func measure(_ text: TextContent, width: Int, retaining node: LayoutNode) -> WidgetSize {
        switch text {
        case let .line(text):
            return WidgetSize(width: min(width, CellWidth.length(of: TextContent.firstLine(of: text))), height: 1)
        case let .paragraph(.plain(text)):
            let wrapped = layout(text, width: width, retaining: node)
            let measuredWidth = node.element.wrapsParagraph ? min(width, wrapped.width) : wrapped.width
            return WidgetSize(width: measuredWidth, height: wrapped.lines.count)
        case let .paragraph(.styled(spans)):
            let wrapped = layout(spans, width: width, retaining: node)
            return WidgetSize(width: wrapped.width, height: wrapped.lines.count)
        }
    }

    package func layout(_ text: String, width: Int, retaining node: LayoutNode) -> WrappedText {
        let entry = cache.entry(text, width: node.element.wrapsParagraph ? width : nil,
                                tracksSource: tracksSource && node.element.isTextSelectable,
                                reusing: node.textLayout)
        node.textLayout = entry
        guard case let .plain(layout) = entry.layout else { preconditionFailure("Expected plain text layout") }
        return layout
    }

    package func layout(_ spans: [TextSpan], width: Int, retaining node: LayoutNode) -> WrappedStyledText {
        let entry = cache.entry(spans, width: node.element.wrapsParagraph ? width : nil,
                                tracksSource: tracksSource && node.element.isTextSelectable,
                                reusing: node.textLayout)
        node.textLayout = entry
        guard case let .styled(layout) = entry.layout else { preconditionFailure("Expected styled text layout") }
        return layout
    }
}
