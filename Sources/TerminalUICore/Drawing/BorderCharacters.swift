/// Single-cell glyphs shared by panels, dialogs, tables, dividers and scrollbars.
public struct BorderCharacters: Sendable {
    package let topLeft: String
    package let topRight: String
    package let bottomLeft: String
    package let bottomRight: String
    package let horizontal: String
    package let vertical: String
    package let leftJoin: String
    package let rightJoin: String
    package let topJoin: String
    package let bottomJoin: String
    package let cross: String
    package let scrollbarThumb: String

    public static let square = Self(topLeft: "┌", topRight: "┐", bottomLeft: "└", bottomRight: "┘",
                                    horizontal: "─", vertical: "│", leftJoin: "├", rightJoin: "┤",
                                    topJoin: "┬", bottomJoin: "┴", cross: "┼", scrollbarThumb: "█")
    public static let rounded = Self(topLeft: "╭", topRight: "╮", bottomLeft: "╰", bottomRight: "╯",
                                     horizontal: "─", vertical: "│", leftJoin: "├", rightJoin: "┤",
                                     topJoin: "┬", bottomJoin: "┴", cross: "┼", scrollbarThumb: "█")
    public static let ascii = Self(topLeft: "+", topRight: "+", bottomLeft: "+", bottomRight: "+",
                                   horizontal: "-", vertical: "|", leftJoin: "+", rightJoin: "+",
                                   topJoin: "+", bottomJoin: "+", cross: "+", scrollbarThumb: "#")
}
