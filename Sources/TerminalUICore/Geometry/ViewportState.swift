/// Offset and limits are in the owning surface's units. Page size is the step for paging that surface.
package struct ResolvedViewport: Equatable {
    package let offset: Int
    package let limit: Int
    package let pageSize: Int

    package init(offset: Int, limit: Int, pageSize: Int) {
        self.offset = offset
        self.limit = limit
        self.pageSize = pageSize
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
