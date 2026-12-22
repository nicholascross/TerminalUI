import TerminalUICore

enum BoxShape {
    case rectangle, rounded, decision
}

/// Rows contain positioned text runs. Roles are resolved against the active theme at draw time.
struct DiagramPlan: RetainedSurfacePlacement {
    typealias Input = Void

    private struct Run {
        let column: Int
        let text: String
        let role: TextRole
        var colors = StyleOverride()
    }

    let size: WidgetSize
    private var rows: [[Run]]

    init?(width: Int, height: Int) {
        guard width > 0, height > 0, width <= 4096, height <= 4096, width * height <= 1048576 else { return nil }
        size = WidgetSize(width: width, height: height)
        rows = Array(repeating: [], count: height)
    }

    init(source: WrappedText, width: Int) {
        size = WidgetSize(width: min(width, source.width), height: source.lines.count)
        rows = source.lines.prefix(size.height).map { [Run(column: 0, text: $0, role: .normal)] }
    }

    mutating func write(_ text: String, at column: Int, _ row: Int, role: TextRole = .normal, colors: StyleOverride = .init()) {
        rows[row].append(Run(column: column, text: text, role: role, colors: colors))
    }

    mutating func box(_ label: WrappedText, shape: BoxShape, colors: DiagramColors = .init(), column: Int, row: Int, width: Int, height: Int) {
        let top, bottom: (String, String)
        switch shape {
        case .rectangle: (top, bottom) = (("┌", "┐"), ("└", "┘"))
        case .rounded, .decision: (top, bottom) = (("╭", "╮"), ("╰", "╯"))
        }
        let border = StyleOverride(foreground: colors.stroke)
        let interior = StyleOverride(foreground: colors.text, background: colors.fill)
        let bar = String(repeating: "─", count: width - 2)
        write(top.0 + bar + top.1, at: column, row, role: .border, colors: border)
        write(bottom.0 + bar + bottom.1, at: column, row + height - 1, role: .border, colors: border)
        let fill = colors.fill.map { _ in String(repeating: " ", count: width - 2) }
        for offset in 1 ..< height - 1 {
            if let fill { write(fill, at: column + 1, row + offset, colors: interior) }
            write("│", at: column, row + offset, role: .border, colors: border)
            write("│", at: column + width - 1, row + offset, role: .border, colors: border)
        }
        for (offset, line) in label.lines.enumerated() {
            write(line, at: column + (width - CellWidth.length(of: line)) / 2, row + (height - label.lines.count) / 2 + offset,
                  role: shape == .decision ? .accent : .heading, colors: interior)
        }
    }

    func draw(in drawing: inout SurfaceDrawing) {
        let offset = Alignment.offset(drawing.alignment, in: drawing.size.width - size.width)
        for row in drawing.visibleRows.clamped(to: rows.indices) {
            for run in rows[row] {
                drawing.write(run.text, row: row, column: offset + run.column,
                              style: run.colors.applying(to: drawing.resolved(run.role == .normal ? drawing.role : run.role)))
            }
        }
    }
}
