import TerminalUICore

/// The child allocation as it was published, including its translation into terminal cells.
package struct PublishedChildGeometry {
    package let placement: ContentPlacement
    package let origin: MouseRect
    package let live: [LayoutNode]
}

/// The published placement and hit regions of an element, in terminal cells.
package struct MouseGeometry {
    package let bounds: MouseRect
    package let clip: MouseRect
    package let enabled: Bool
    package internal(set) var surface: SurfaceInputGeometry?
    package internal(set) var resize: StackResizeGeometry?

    init(bounds: MouseRect, clip: MouseRect, enabled: Bool) {
        self.bounds = bounds
        self.clip = clip
        self.enabled = enabled
    }
}

package struct StackResizeGeometry {
    package let allocation: StackResizeAllocation
    package let handles: [PlacedResizeHandle]

    init(allocation: StackResizeAllocation, handles: [PlacedResizeHandle]) {
        self.allocation = allocation
        self.handles = handles
    }
}

package struct PlacedResizeHandle {
    package let index: Int
    package let target: LayoutNode
    package let bounds: MouseRect

    package init(index: Int, target: LayoutNode, bounds: MouseRect) {
        self.index = index
        self.target = target
        self.bounds = bounds
    }
}
