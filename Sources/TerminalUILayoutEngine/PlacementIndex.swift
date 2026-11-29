import TerminalUICore

/// A spatial query over immutable child rectangles. Ordinals always refer to composition order.
final class PlacementIndex {
    private enum Storage {
        case linear
        case empty
        case uniform(MouseRect, Ordinals)
        case ordered(vertical: Bool, ordinals: Ordinals)
        case spatial(ordinals: [Int], branches: [Branch])
    }

    private enum Ordinals {
        case contiguous(Range<Int>)
        case sparse([Int])

        var count: Int {
            switch self {
            case let .contiguous(range): range.count
            case let .sparse(indices): indices.count
            }
        }

        subscript(_ index: Int) -> Int {
            switch self {
            case let .contiguous(range): range.lowerBound + index
            case let .sparse(indices): indices[index]
            }
        }
    }

    private struct Branch {
        let bounds: MouseRect
        let range: Range<Int>
        let right: Int? // The left branch, if any, immediately follows this branch.
    }

    private let storage: Storage

    init(_ children: [ChildPlacement]) {
        guard children.count > 16 else {
            storage = .linear
            return
        }
        var rowsOrdered = true
        var columnsOrdered = true
        var first: Int?, last: Int?
        var count = 0
        for (index, child) in children.enumerated() where child.rect.width > 0 && child.rect.height > 0 {
            let b = child.rect
            if let last {
                let a = children[last].rect
                rowsOrdered = rowsOrdered && a.row <= b.row && a.row + a.height <= b.row + b.height
                columnsOrdered = columnsOrdered && a.column <= b.column && a.column + a.width <= b.column + b.width
            }
            if first == nil { first = index }
            last = index
            count += 1
        }
        guard let first, let last else {
            storage = .empty
            return
        }
        let a = children[first].rect, b = children[last].rect
        let uniform = rowsOrdered && columnsOrdered && a == b
        if uniform || (rowsOrdered && a.row < b.row) || (columnsOrdered && a.column < b.column) {
            let range = first ..< last + 1
            let ordinals = count == range.count ? Ordinals.contiguous(range) : .sparse(range.filter {
                let rect = children[$0].rect
                return rect.width > 0 && rect.height > 0
            })
            let vertical = rowsOrdered && (!columnsOrdered || b.row - a.row >= b.column - a.column)
            storage = uniform ? .uniform(a, ordinals) : .ordered(vertical: vertical, ordinals: ordinals)
        } else {
            // Packing nearby rectangles together makes bounds useful even when a layout emits
            // placements in an order unrelated to their positions.
            let ordinals = children.enumerated().compactMap { index, child -> (Int, Int)? in
                let rect = child.rect
                guard rect.width > 0, rect.height > 0 else { return nil }
                return (index, Self.spatialKey(rect))
            }.sorted { $0.1 < $1.1 }.map(\.0)
            var branches: [Branch] = []
            if !ordinals.isEmpty {
                Self.pack(ordinals.indices, ordinals: ordinals, children: children, branches: &branches)
            }
            storage = .spatial(ordinals: ordinals, branches: branches)
        }
    }

    func intersecting(_ area: MouseRect, in children: [ChildPlacement], checks: inout Int) -> [Int] {
        guard area.width > 0, area.height > 0 else { return [] }
        switch storage {
        case .empty:
            return []
        case let .uniform(bounds, ordinals):
            checks += 1
            return Self.intersects(bounds, area) ? (0 ..< ordinals.count).map { ordinals[$0] } : []
        case .linear:
            checks += children.count
            return children.indices.filter { Self.intersects(children[$0].rect, area) }
        case let .ordered(vertical, ordinals):
            let start = vertical ? area.row : area.column
            let end = start + (vertical ? area.height : area.width)
            var lower = 0, upper = ordinals.count
            while lower < upper {
                checks += 1
                let middle = lower + (upper - lower) / 2
                let rect = children[ordinals[middle]].rect
                let farEdge = vertical ? rect.row + rect.height : rect.column + rect.width
                if farEdge <= start { lower = middle + 1 } else { upper = middle }
            }
            var hits: [Int] = []
            for offset in lower ..< ordinals.count {
                checks += 1
                let index = ordinals[offset]
                let rect = children[index].rect
                if (vertical ? rect.row : rect.column) >= end { break }
                if Self.intersects(rect, area) { hits.append(index) }
            }
            return hits
        case let .spatial(ordinals, branches):
            guard !branches.isEmpty else { return [] }
            var hits: [Int] = []
            func visit(_ index: Int) {
                checks += 1
                let branch = branches[index]
                guard Self.intersects(branch.bounds, area) else { return }
                if let right = branch.right {
                    visit(index + 1)
                    visit(right)
                } else {
                    for ordinal in ordinals[branch.range] {
                        checks += 1
                        if Self.intersects(children[ordinal].rect, area) { hits.append(ordinal) }
                    }
                }
            }
            visit(0)
            return hits.sorted()
        }
    }

    static func intersects(_ a: MouseRect, _ b: MouseRect) -> Bool {
        a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0
            && a.column < b.column + b.width && b.column < a.column + a.width
            && a.row < b.row + b.height && b.row < a.row + a.height
    }

    // Interleave the center's coordinates. Allocated content is at most 4,096 cells on each axis.
    private static func spatialKey(_ rect: MouseRect) -> Int {
        let x = rect.column + rect.width / 2, y = rect.row + rect.height / 2
        var key = 0
        for bit in 0 ..< 13 {
            key |= ((x >> bit) & 1) << (bit * 2)
            key |= ((y >> bit) & 1) << (bit * 2 + 1)
        }
        return key
    }

    @discardableResult
    private static func pack(
        _ range: Range<Int>, ordinals: [Int], children: [ChildPlacement], branches: inout [Branch],
    ) -> MouseRect {
        let index = branches.count
        var bounds = children[ordinals[range.lowerBound]].rect
        branches.append(Branch(bounds: bounds, range: range, right: nil))
        if range.count <= 8 {
            for offset in range.dropFirst() { bounds = union(bounds, children[ordinals[offset]].rect) }
            branches[index] = Branch(bounds: bounds, range: range, right: nil)
        } else {
            let middle = range.lowerBound + range.count / 2
            let left = pack(range.lowerBound ..< middle, ordinals: ordinals, children: children, branches: &branches)
            let right = branches.count
            bounds = union(left, pack(middle ..< range.upperBound, ordinals: ordinals, children: children, branches: &branches))
            branches[index] = Branch(bounds: bounds, range: range, right: right)
        }
        return bounds
    }

    private static func union(_ a: MouseRect, _ b: MouseRect) -> MouseRect {
        let left = min(a.column, b.column), top = min(a.row, b.row)
        return MouseRect(column: left, row: top, width: max(a.column + a.width, b.column + b.width) - left,
                         height: max(a.row + a.height, b.row + b.height) - top)
    }
}
