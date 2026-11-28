import TerminalUICore
import TerminalUILayoutEngine

/// An ancestor's drawing constraints. Its clip is in terminal coordinates.
struct PaintScope {
    let clip: MouseRect
    let columnOffset: Int
    let rowOffset: Int
    let inherited: StyleOverride
    let enabled: Bool
    let repaintPath: ArraySlice<LayoutNode>?

    init(
        clip: MouseRect, columnOffset: Int = 0, rowOffset: Int = 0, inherited: StyleOverride = .init(),
        enabled: Bool = true, repaintPath: ArraySlice<LayoutNode>? = nil,
    ) {
        self.clip = clip
        self.columnOffset = columnOffset
        self.rowOffset = rowOffset
        self.inherited = inherited
        self.enabled = enabled
        self.repaintPath = repaintPath
    }

    var descendsToRepaintTarget: Bool { (repaintPath?.count ?? 0) > 1 }

    func childScope(clip: MouseRect, style: StyleOverride, enabled: Bool) -> Self {
        let path = descendsToRepaintTarget ? repaintPath?.dropFirst() : nil
        return Self(clip: clip, columnOffset: columnOffset, rowOffset: rowOffset, inherited: style, enabled: enabled, repaintPath: path)
    }

    func terminalBounds(of rect: MouseRect) -> MouseRect {
        rect.translated(column: columnOffset, row: rowOffset)
    }

    func viewport(column: Int, row: Int) -> Self {
        Self(clip: clip, columnOffset: columnOffset + column, rowOffset: rowOffset + row, inherited: inherited, enabled: enabled)
    }

    func repaintingSubtree() -> Self {
        Self(clip: clip, columnOffset: columnOffset, rowOffset: rowOffset, inherited: inherited, enabled: enabled)
    }
}
