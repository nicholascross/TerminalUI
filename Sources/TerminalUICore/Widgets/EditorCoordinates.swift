/// A bounded working set shared by drawing, pointer placement and keyboard navigation.
package final class EditorCoordinates {
    private struct CachedLayout {
        let value: String
        let width: Int
        let multiline: Bool
        let layout: EditorTextLayout
    }

    private static let characterLimit = 100000
    private static let cacheByteLimit = 1024 * 1024
    private var cached: CachedLayout?

    package init() {}

    package func layout(_ value: String, width: Int, multiline: Bool) -> EditorTextLayout {
        if let cached, cached.width == width, cached.multiline == multiline, cached.value.utf8.elementsEqual(value.utf8) {
            return cached.layout
        }
        let end = value.index(value.startIndex, offsetBy: Self.characterLimit, limitedBy: value.endIndex) ?? value.endIndex
        let layout = EditorTextLayout(characters: Array(value[..<end]), width: width, multiline: multiline,
                                      includesAllText: end == value.endIndex)
        if value.utf8.count <= Self.cacheByteLimit {
            cached = CachedLayout(value: value, width: width, multiline: multiline, layout: layout)
        }
        return layout
    }

    package func layoutForNavigation(_ value: String, width: Int) -> EditorTextLayout {
        let displayed = layout(value, width: width, multiline: true)
        if displayed.includesAllText { return displayed }
        // The visual limit bounds painting. Keyboard editing still reaches application-owned text beyond it.
        return EditorTextLayout(characters: Array(value), width: width, multiline: true, includesAllText: true)
    }
}

package struct EditorTextLayout {
    package let characters: [Character]
    package let positions: [(column: Int, row: Int)]
    let includesAllText: Bool

    init(characters: [Character], width: Int, multiline: Bool, includesAllText: Bool) {
        self.characters = characters
        self.includesAllText = includesAllText
        positions = Self.positions(characters, width: width, multiline: multiline)
    }

    package var lastRow: Int { positions[characters.count].row }

    package func nearestCaret(column: Int, row: Int) -> Int? {
        // Coordinates are ordered by row and then column. Find the first position at or past the target.
        var lower = 0
        var upper = positions.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            let point = positions[middle]
            if (point.row, point.column) < (row, column) { lower = middle + 1 } else { upper = middle }
        }
        let before = lower > 0 && positions[lower - 1].row == row
        let after = lower < positions.count && positions[lower].row == row
        if before, !after || column - positions[lower - 1].column <= positions[lower].column - column {
            var nearest = lower - 1
            while nearest > 0, positions[nearest - 1] == positions[nearest] { nearest -= 1 }
            return nearest
        }
        return after ? lower : nil
    }

    private static func positions(_ characters: [Character], width: Int, multiline: Bool) -> [(column: Int, row: Int)] {
        var coordinates: [(column: Int, row: Int)] = []
        coordinates.reserveCapacity(characters.count + 1)
        if !multiline {
            var column = 0
            for character in characters {
                coordinates.append((column, 0))
                column += max(1, CellWidth.width(of: character))
            }
            coordinates.append((column, 0))
            return coordinates
        }
        var column = 0
        var row = 0
        for character in characters {
            if character == "\n" {
                if column >= width {
                    row += 1; column = 0; coordinates.append((column, row))
                } else {
                    coordinates.append((column, row)); row += 1; column = 0
                }
                continue
            }
            let charWidth = max(1, CellWidth.width(of: character))
            if column > 0, column + charWidth > width { row += 1; column = 0 }
            coordinates.append((column, row))
            column += charWidth
        }
        if column >= width { row += 1; column = 0 }
        coordinates.append((column, row))
        return coordinates
    }
}
