/// Offset and limits are in the owning surface's units. Page size is the step for paging that surface.
public struct ResolvedViewport: Equatable {
    public let offset: Int
    public let limit: Int
    public let pageSize: Int

    public init(offset: Int, limit: Int, pageSize: Int) {
        self.limit = max(0, limit)
        self.offset = min(self.limit, max(0, offset))
        self.pageSize = max(0, pageSize)
    }
}

/// Pending input and the last allocation of a scrollable surface.
package struct ViewportState: Equatable {
    package var requestedOffset: Int?
    package private(set) var resolved: ResolvedViewport?

    package init() {}

    package var offset: Int { requestedOffset ?? resolved?.offset ?? 0 }

    package mutating func accept(_ viewport: ResolvedViewport) {
        resolved = viewport
        requestedOffset = nil
    }
}
