/// A panel border that can be dragged along its parent stack’s axis.
public enum PanelResizeEdge: Equatable, Sendable {
    case leading, trailing, top, bottom

    package var vertical: Bool {
        self == .top || self == .bottom
    }

    package var isEnd: Bool {
        self == .trailing || self == .bottom
    }
}
