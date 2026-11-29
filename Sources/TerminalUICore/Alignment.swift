/// Placement along a text line or a stack's cross axis.
public enum Alignment: Hashable, Sendable {
    case leading, center, trailing

    public static func offset(_ alignment: Self?, in space: Int) -> Int {
        switch alignment {
        case .center: max(0, space) / 2
        case .trailing: max(0, space)
        default: 0
        }
    }
}
