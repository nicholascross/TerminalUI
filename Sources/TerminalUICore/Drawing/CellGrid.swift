// Coordinates conventionally use x and y.
// swiftlint:disable identifier_name
/// A complete terminal frame. All dimensions are bounded to avoid excessive allocations.
public struct CellGrid: Equatable, Sendable {
    public let width: Int
    public let height: Int
    private var cells: [Cell]
    package internal(set) var imagePlacements: [ImagePlacement] = []

    public init(width: Int, height: Int) {
        self.width = max(0, min(width, 4096))
        let maximumRows = self.width == 0 ? 4096 : 1_048_576 / self.width
        self.height = max(0, min(height, 4096, maximumRows))
        cells = Array(repeating: .blank, count: self.width * self.height)
    }

    public subscript(x: Int, y: Int) -> Cell? {
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        return cells[y * width + x]
    }

    internal mutating func put(_ cell: Cell, x: Int, y: Int) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        cells[y * width + x] = cell
    }

    /// The caller clips the range and erases wide glyphs at its boundaries.
    mutating func fill(_ columns: Range<Int>, row: Int, style: TextStyle) {
        let cell = Cell(grapheme: " ", width: 1, style: style)
        for column in columns { cells[row * width + column] = cell }
    }

    /// The cell frame always carries the fallback until the terminal writer selects native images.
    package mutating func hideImageFallback(_ image: ImagePlacement) {
        let bounds = image.bounds
        var style = image.style
        // Clear ink effects that can make spaces visible beneath a transparent image.
        if style.reversed { style.background = style.foreground }
        style = TextStyle(background: style.background)
        for row in bounds.row ..< bounds.row + bounds.height {
            fill(bounds.column ..< bounds.column + bounds.width, row: row, style: style)
        }
    }

    /// Copies already sanitized cells. The caller clips both ranges and clears the destination edges.
    mutating func copyRow(
        from source: Self, row sourceRow: Int, columns: Range<Int>, to column: Int, row: Int,
    ) {
        let sourceStart = sourceRow * source.width + columns.lowerBound
        let start = row * width + column, end = start + columns.count
        cells.replaceSubrange(start ..< end, with: source.cells[sourceStart ..< sourceStart + columns.count])
        if cells[start].width == 0 {
            cells[start].grapheme = "�"
            cells[start].width = 1
        }
        if cells[end - 1].width == 2 {
            cells[end - 1].grapheme = "�"
            cells[end - 1].width = 1
        }
    }

    mutating func dimBackdrop(_ columns: Range<Int>, rows: Range<Int>, faintEnabled: Bool) {
        for row in rows {
            let offset = row * width
            // Ignore any partial wide glyph at the edge of the backdrop.
            let start = cells[offset + columns.lowerBound].width == 0 ? columns.lowerBound + 1 : columns.lowerBound
            let end = cells[offset + columns.upperBound - 1].width == 2 ? columns.upperBound - 1 : columns.upperBound
            for index in (offset + start) ..< (offset + max(start, end)) {
                let cell = cells[index]
                if cell.grapheme == " ", !cell.style.underline, !cell.style.reversed { continue }
                let style = cell.style.dimmedForBackdrop(faintEnabled: faintEnabled)
                if style != cell.style { cells[index].style = style }
            }
        }
    }

    /// Paints selection styling on a snapshot while retaining graphemes and their footprints.
    package func highlighting(
        _ selection: SelectableCell, in cells: [Int: [Int: SelectableCell]], style: TextStyle,
    ) -> Self {
        var result = self
        for (row, columns) in cells {
            for (column, cell) in columns where cell.owner == selection.owner && cell.source.overlaps(selection.source) {
                guard var painted = self[column, row] else { continue }
                painted.style = style
                result.put(painted, x: column, y: row)
            }
        }
        return result
    }

    /// Plain text rows for snapshots; continuation cells are represented by the leading glyph.
    public var lines: [String] {
        (0..<height).map { y in
            (0..<width).compactMap { x -> String? in
                guard let cell = self[x, y], cell.width != 0 else { return nil }
                return cell.grapheme
            }.joined()
        }
    }
}

// swiftlint:enable identifier_name
