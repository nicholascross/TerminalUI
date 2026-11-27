/// A choice in a segmented picker. IDs must be unique within the picker.
public struct Tab: Equatable, Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}
