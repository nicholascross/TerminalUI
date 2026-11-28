package struct LayoutResize: Equatable {
    package var id: String
    package let edge: PanelResizeEdge
    package let minimum: Int
    package let maximum: Int
    package let preferredSize: Int?

    package var stateKey: WidgetStateKey {
        WidgetStateKey(edge.vertical ? .layoutHeight : .layoutWidth, id)
    }

    package init(id: String, edge: PanelResizeEdge, minimum: Int, maximum: Int?, preferredSize: Int?) {
        self.id = id
        self.edge = edge
        self.minimum = max(0, min(4096, minimum))
        self.maximum = max(self.minimum, min(4096, maximum ?? 4096))
        self.preferredSize = preferredSize
    }
}

/// A child offers a resizable allocation and supplies the region used to manipulate it.
package struct LayoutResizeHandle {
    package let bounds: (WidgetSize) -> MouseRect?
    package let draw: ((MouseRect, Theme, TextStyle, inout Canvas) -> Void)?
    package let prefersDescendantTargets: Bool

    package init(bounds: @escaping (WidgetSize) -> MouseRect?,
                 draw: ((MouseRect, Theme, TextStyle, inout Canvas) -> Void)? = nil,
                 prefersDescendantTargets: Bool = false) {
        self.bounds = bounds
        self.draw = draw
        self.prefersDescendantTargets = prefersDescendantTargets
    }
}
