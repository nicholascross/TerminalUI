struct PlotPoint {
    let x: Double
    let y: Double

    var isInside: Bool { (0 ... 1).contains(x) && (0 ... 1).contains(y) }

    /// Clip the continuous segment before rounding positions to cells.
    func clipped(to other: Self) -> (Self, Self)? {
        if isInside, other.isInside { return (self, other) }
        // Bound very distant offscreen coordinates before computing their differences.
        func bounded(_ value: Double) -> Double { min(1e12, max(-1e12, value)) }
        let x = bounded(x), y = bounded(y)
        let dx = bounded(other.x) - x, dy = bounded(other.y) - y
        var start = 0.0, end = 1.0
        for (direction, distance) in [(-dx, x), (dx, 1 - x), (-dy, y), (dy, 1 - y)] {
            if direction == 0 {
                if distance < 0 { return nil }
            } else if direction < 0 {
                start = max(start, distance / direction)
            } else {
                end = min(end, distance / direction)
            }
            if start > end { return nil }
        }
        func point(at t: Double) -> Self {
            Self(x: min(1, max(0, x.addingProduct(dx, t))), y: min(1, max(0, y.addingProduct(dy, t))))
        }
        return (point(at: start), point(at: end))
    }
}

struct ChartArea {
    let column: Int
    let row: Int
    let width: Int
    let height: Int
    let xInset: Int
    let yInset: Int
    let xCategorical: Bool
    let yCategorical: Bool

    var columns: Range<Int> { column ..< column + width }
    var rows: Range<Int> { row ..< row + height }

    func x(_ fraction: Double) -> Int {
        return column + Int(projectedX(fraction).rounded())
    }

    func y(_ fraction: Double) -> Int {
        return row + Int(projectedY(fraction).rounded())
    }

    func projectedX(_ fraction: Double) -> Double {
        if xCategorical { return Double(min(width - 1, Int(fraction * Double(width)))) }
        return Double(xInset) + fraction * Double(width - 1 - 2 * xInset)
    }

    func projectedY(_ fraction: Double) -> Double {
        if yCategorical { return Double(min(height - 1, Int(fraction * Double(height)))) }
        return Double(yInset) + (1 - fraction) * Double(height - 1 - 2 * yInset)
    }
}
