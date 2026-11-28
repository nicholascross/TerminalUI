/// Placement along a text line or a stack's cross axis.
public enum Alignment: Sendable {
    case leading, center, trailing

    package static func offset(_ alignment: Self?, in space: Int) -> Int {
        switch alignment {
        case .center: max(0, space) / 2
        case .trailing: max(0, space)
        default: 0
        }
    }
}
