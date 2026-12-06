/// Joins samples on a two-by-four dot grid per terminal cell.
struct ChartLineRaster {
    private static let dotMasks: [UInt8] = [1, 2, 4, 64, 8, 16, 32, 128]

    private let area: ChartArea
    private let visibleRows: Range<Int>
    private var cells: [Int: UInt8] = [:]

    init(area: ChartArea, visibleRows: Range<Int>) {
        self.area = area
        self.visibleRows = visibleRows.clamped(to: area.rows)
    }

    mutating func stroke(from start: PlotPoint, to end: PlotPoint) {
        // Project to dots only after clipping. The dot and cell projections share cell boundaries.
        var x = Int((area.projectedX(start.x) + 0.5) * 2)
        var y = Self.dotRow(at: start.y, in: area)
        let endX = Int((area.projectedX(end.x) + 0.5) * 2)
        let endY = Self.dotRow(at: end.y, in: area)
        let columns = abs(endX - x), rows = abs(endY - y)
        let stepX = x < endX ? 1 : -1
        let stepY = y < endY ? 1 : -1
        var error = columns - rows

        while true {
            if visibleRows.contains(area.row + y / 4) {
                let index = y / 4 * area.width + x / 2
                cells[index, default: 0] |= Self.dotMasks[(x % 2) * 4 + y % 4]
            }
            if x == endX, y == endY { break }
            let twice = 2 * error
            if twice > -rows { error -= rows; x += stepX }
            if twice < columns { error += columns; y += stepY }
        }
    }

    static func drawGuide(at fraction: Double, in area: ChartArea, style: TextStyle, drawing: inout SurfaceDrawing) {
        let y = dotRow(at: fraction, in: area)
        let row = area.row + y / 4
        guard drawing.visibleRows.contains(row) else { return }
        let guide = String(repeating: glyph(dotMasks[y % 4]), count: area.width)
        drawing.write(guide, row: row, column: area.column, style: style)
    }

    func draw(style: TextStyle, in drawing: inout SurfaceDrawing) {
        for (index, dots) in cells {
            drawing.write(Self.glyph(dots), row: area.row + index / area.width, column: area.column + index % area.width, style: style)
        }
    }

    private static func dotRow(at fraction: Double, in area: ChartArea) -> Int {
        Int((area.projectedY(fraction) + 0.5) * 4)
    }

    private static func glyph(_ dots: UInt8) -> String {
        String(Unicode.Scalar(0x2800 + Int(dots))!)
    }
}
