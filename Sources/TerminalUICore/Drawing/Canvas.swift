import Foundation

// Coordinates conventionally use x and y.
// swiftlint:disable identifier_name
/// A clipped drawing surface. Text is always sanitized before entering the grid.
public struct Canvas {
    public private(set) var grid: CellGrid
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int
    private let rowOffset: Int
    private let allowsImages: Bool
    /// Indexed by grid-local row and column, like the cells in the backing grid.
    package private(set) var selectableCells: [Int: [Int: SelectableCell]] = [:]
    private var horizontalStrokes: [Int: IndexSet] = [:]
    package var visibleRows: Range<Int> { rowOffset..<(rowOffset + grid.height) }

    public init(width: Int, height: Int) {
        let grid = CellGrid(width: width, height: height)
        self.grid = grid
        x = 0
        y = 0
        self.width = grid.width
        self.height = grid.height
        rowOffset = 0
        allowsImages = true
    }

    public init(grid: CellGrid) {
        self.grid = grid
        x = 0
        y = 0
        width = grid.width
        height = grid.height
        rowOffset = 0
        allowsImages = true
    }

    /// Keeps content coordinates while allocating storage only for the viewport.
    package init(width: Int, height: Int, viewport: Range<Int>) {
        grid = CellGrid(width: width, height: viewport.count)
        x = 0
        y = 0
        self.width = grid.width
        self.height = height
        rowOffset = viewport.lowerBound
        allowsImages = false
    }

    mutating func registerImage(_ image: ImagePlacement) {
        let frame = MouseRect(column: 0, row: 0, width: width, height: height)
        guard allowsImages, frame.intersecting(image.bounds) == image.bounds else { return }
        grid.imagePlacements.append(image)
    }

    private mutating func obscureImages(columns: Range<Int>, rows: Range<Int>) {
        guard !grid.imagePlacements.isEmpty, !columns.isEmpty, !rows.isEmpty else { return }
        grid.imagePlacements.removeAll { image in
            let bounds = image.bounds
            return columns.overlaps(bounds.column ..< bounds.column + bounds.width)
                && rows.overlaps(bounds.row ..< bounds.row + bounds.height)
        }
    }

    package func cell(atX column: Int, y row: Int) -> Cell? { grid[column, row - rowOffset] }

    /// Draws a single-cell stroke that can join another outline at either end.
    package mutating func drawHorizontalStroke(_ glyph: String, columns: Range<Int>, row: Int, style: TextStyle) {
        guard visibleRows.contains(row) else { return }
        let visible = columns.clamped(to: 0 ..< width)
        guard !visible.isEmpty else { return }
        write(String(repeating: glyph, count: visible.count), x: visible.lowerBound, y: row, style: style)
        horizontalStrokes[row - rowOffset, default: []].insert(integersIn: visible)
    }

    package func hasHorizontalStroke(columns: Range<Int>, row: Int) -> Bool {
        horizontalStrokes[row - rowOffset]?.contains(integersIn: columns) == true
    }

    /// Composites the visible rows of a surface, including cell metadata.
    package mutating func composite(_ source: Self, x: Int, y: Int) {
        let columns = (x ..< x + source.grid.width).clamped(to: 0 ..< width)
        guard !columns.isEmpty else { return }
        obscureImages(columns: columns, rows: (y ..< y + source.grid.height).clamped(to: visibleRows))
        let sourceColumns = (columns.lowerBound - x) ..< (columns.upperBound - x)
        for row in 0 ..< source.grid.height where visibleRows.contains(y + row) {
            let destination = y + row - rowOffset
            eraseFootprint(x: columns.lowerBound, y: destination)
            eraseFootprint(x: columns.upperBound - 1, y: destination)
            grid.copyRow(from: source.grid, row: row, columns: sourceColumns, to: columns.lowerBound, row: destination)
            eraseStrokes(columns, row: destination)
            eraseSelection(columns, row: destination)
            if let selection = source.selectableCells[row] {
                for (column, cell) in selection where sourceColumns.contains(column) {
                    selectableCells[destination, default: [:]][x + column] = cell
                }
            }
            guard let strokes = source.horizontalStrokes[row] else { continue }
            for span in strokes.rangeView {
                let visible = ((x + span.lowerBound) ..< (x + span.upperBound)).clamped(to: columns)
                if !visible.isEmpty {
                    horizontalStrokes[destination, default: []].insert(integersIn: visible)
                }
            }
        }
    }

    /// Draw on one row. A wide glyph crossing the clip boundary becomes a replacement cell.
    public mutating func write(_ text: String, x: Int, y: Int, style: TextStyle = TextStyle(),
                               clipWidth: Int? = nil) {
        write(text, x: x, y: y, style: style, clipWidth: clipWidth, selection: nil)
    }

    package struct SelectionSource {
        let owner: ObjectIdentifier
        let map: TextSourceMap

        package init(owner: ObjectIdentifier, map: TextSourceMap) {
            self.owner = owner
            self.map = map
        }
    }

    package mutating func write(_ text: String, x: Int, y: Int, style: TextStyle,
                                clipWidth: Int?, selection: SelectionSource?) {
        guard visibleRows.contains(y) else { return }
        let y = y - rowOffset
        let limit = min(width, max(0, clipWidth.map { x.addingReportingOverflow($0).overflow ? width : x + $0 } ?? width))
        var column = x
        var spans = selection?.map.spans[...] ?? []
        var byteOffset = 0
        for char in text {
            guard column < limit else { break }
            var source: SelectableCell?
            if let selection {
                let end = byteOffset + char.utf8.count
                var range: Range<Int>?
                while let span = spans.first, span.drawn.lowerBound < end {
                    let source = span.sourceRange(for: byteOffset ..< end)
                    range = (range?.lowerBound ?? source.lowerBound) ..< source.upperBound
                    if span.drawn.upperBound > end { break }
                    spans.removeFirst()
                }
                source = range.map { SelectableCell(owner: selection.owner, source: $0) }
                byteOffset = end
            }
            let safe: Character = CellWidth.isSafe(char) && CellWidth.width(of: char) > 0 ? char : "�"
            let characterWidth = CellWidth.width(of: safe)
            if column == -1 && characterWidth == 2 && limit > 0 {
                eraseFootprint(x: 0, y: y)
                grid.put(Cell(grapheme: "�", width: 1, style: style), x: 0, y: y)
                if let source { selectableCells[y, default: [:]][0] = source }
            } else if column >= 0 {
                eraseFootprint(x: column, y: y)
                if characterWidth == 2, column + 1 < limit {
                    eraseFootprint(x: column + 1, y: y)
                    grid.put(Cell(grapheme: String(safe), width: 2, style: style), x: column, y: y)
                    grid.put(Cell(grapheme: "", width: 0, style: style), x: column + 1, y: y)
                    if let source { selectableCells[y, default: [:]][column + 1] = source }
                } else {
                    grid.put(Cell(grapheme: characterWidth == 2 ? "�" : String(safe), width: 1, style: style), x: column, y: y)
                }
                if let source { selectableCells[y, default: [:]][column] = source }
            }
            column += characterWidth
        }
        if max(0, x) < min(column, limit) {
            obscureImages(columns: max(0, x) ..< min(column, limit), rows: y ..< y + 1)
        }
    }

    /// Selecting through the rightmost painted glyph of a clipped line reaches its source end.
    package mutating func extendSelection(through sourceEnd: Int, owner: ObjectIdentifier, row: Int, columns: Range<Int>) {
        let y = row - rowOffset
        let visible = columns.clamped(to: 0 ..< width)
        guard let column = visible.reversed().first(where: { selectableCells[y]?[$0]?.owner == owner }),
              let cell = selectableCells[y]?[column], cell.source.upperBound < sourceEnd else { return }
        let extended = SelectableCell(owner: owner, source: cell.source.lowerBound ..< sourceEnd)
        selectableCells[y]?[column] = extended
        if column > visible.lowerBound, grid[column, y]?.width == 0 {
            selectableCells[y]?[column - 1] = extended
        }
    }

    public mutating func clear(x: Int, y: Int, width: Int, height: Int) {
        guard width > 0, height > 0 else { return }
        let startX = max(0, min(self.width, x))
        let startY = max(rowOffset, min(self.height, y))
        let endX = min(self.width, x.addingReportingOverflow(width).overflow ? self.width : x + width)
        let endY = min(visibleRows.upperBound, y.addingReportingOverflow(height).overflow ? self.height : y + height)
        guard startX < endX, startY < endY else { return }
        obscureImages(columns: startX ..< endX, rows: startY ..< endY)
        for row in startY..<endY {
            for column in startX..<endX { eraseFootprint(x: column, y: row - rowOffset) }
        }
    }

    /// Fills complete rows, including blank cells, using the same clipping as text.
    public mutating func fill(x: Int, y: Int, width: Int, height: Int, style: TextStyle) {
        let startX = max(0, x), startY = max(rowOffset, y)
        let endX = min(self.width, x.addingReportingOverflow(max(0, width)).overflow ? self.width : x + max(0, width))
        let endY = min(visibleRows.upperBound, y.addingReportingOverflow(max(0, height)).overflow ? self.height : y + max(0, height))
        guard startX < endX, startY < endY else { return }
        obscureImages(columns: startX ..< endX, rows: startY ..< endY)
        for row in startY..<endY {
            let localRow = row - rowOffset
            eraseFootprint(x: startX, y: localRow)
            eraseFootprint(x: endX - 1, y: localRow)
            grid.fill(startX..<endX, row: localRow, style: style)
            eraseStrokes(startX ..< endX, row: localRow)
            eraseSelection(startX ..< endX, row: localRow)
        }
    }

    package mutating func dimBackdrop(x: Int, y: Int, width: Int, height: Int, faintEnabled: Bool) {
        let columns = (x ..< (x + width)).clamped(to: 0 ..< self.width)
        let rows = (y ..< (y + height)).clamped(to: visibleRows)
        guard !columns.isEmpty, !rows.isEmpty else { return }
        obscureImages(columns: columns, rows: rows)
        grid.dimBackdrop(columns, rows: (rows.lowerBound - rowOffset) ..< (rows.upperBound - rowOffset), faintEnabled: faintEnabled)
    }

    private mutating func eraseFootprint(x: Int, y: Int) {
        guard let old = grid[x, y] else { return }
        if old.width == 0 {
            grid.put(.blank, x: x - 1, y: y)
            selectableCells[y]?[x - 1] = nil
        }
        if old.width == 2 {
            grid.put(.blank, x: x + 1, y: y)
            selectableCells[y]?[x + 1] = nil
        }
        grid.put(.blank, x: x, y: y)
        selectableCells[y]?[x] = nil
        if !horizontalStrokes.isEmpty { eraseStrokes(x ..< x + 1, row: y) }
    }

    private mutating func eraseStrokes(_ columns: Range<Int>, row: Int) {
        guard horizontalStrokes[row] != nil else { return }
        horizontalStrokes[row]?.remove(integersIn: columns)
        if horizontalStrokes[row]?.isEmpty == true { horizontalStrokes[row] = nil }
    }

    private mutating func eraseSelection(_ columns: Range<Int>, row: Int) {
        guard selectableCells[row] != nil else { return }
        for column in columns { selectableCells[row]?[column] = nil }
        if selectableCells[row]?.isEmpty == true { selectableCells[row] = nil }
    }
}

// swiftlint:enable identifier_name
