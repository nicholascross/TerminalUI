/// Single-cell glyphs shared by panels, dialogs, tables, dividers and scrollbars.
public struct BorderCharacters: Sendable {
    public let topLeft: String
    public let topRight: String
    public let bottomLeft: String
    public let bottomRight: String
    public let horizontal: String
    public let vertical: String
    public let leftJoin: String
    public let rightJoin: String
    public let topJoin: String
    public let bottomJoin: String
    public let cross: String
    public let scrollbarThumb: String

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
