/// Cell bounds in either canvas or terminal coordinates.
public struct MouseRect: Equatable, Sendable {
    public let column: Int
    public let row: Int
    public let width: Int
    public let height: Int

    public init(column: Int, row: Int, width: Int, height: Int) {
        self.column = column
        self.row = row
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public func contains(_ event: MouseEvent) -> Bool {
        guard event.column >= column, event.row >= row else { return false }
        // The unsigned distance also covers points more than Int.max cells away.
        return UInt(bitPattern: event.column &- column) < UInt(bitPattern: width)
            && UInt(bitPattern: event.row &- row) < UInt(bitPattern: height)
    }

    public var size: WidgetSize { WidgetSize(width: width, height: height) }

    package func translated(column: Int, row: Int) -> Self {
        Self(column: self.column + column, row: self.row + row, width: width, height: height)
    }

    package func inset(by insets: Insets) -> Self {
        let left = min(width, insets.leading), top = min(height, insets.top)
        let right = min(width - left, insets.trailing), bottom = min(height - top, insets.bottom)
        return Self(column: column + left, row: row + top, width: width - left - right, height: height - top - bottom)
    }

    package func intersecting(_ other: Self) -> Self {
        let left = max(column, other.column), top = max(row, other.row)
        let right = min(Self.end(column, width), Self.end(other.column, other.width))
        let bottom = min(Self.end(row, height), Self.end(other.row, other.height))
        return Self(column: left, row: top, width: right > left ? right - left : 0,
                    height: bottom > top ? bottom - top : 0)
    }

    private static func end(_ origin: Int, _ size: Int) -> Int {
        let result = origin.addingReportingOverflow(size)
        return result.overflow ? Int.max : result.partialValue
    }
}
