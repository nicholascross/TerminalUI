import TerminalUICore
import TerminalUILayoutEngine

/// Routing describes its effect without reaching into renderer state.
package enum InteractionOutcome {
    case unchanged
    case repaint(RepaintTarget)
    case rebuild(UIAction?)
    case textSelection(copy: String?)
    case invalidateLayout(LayoutNode, onCommit: (@MainActor () -> Void)?)

    package var event: UIEventResult {
        switch self {
        case .unchanged, .repaint, .textSelection, .invalidateLayout: .repaint
        case let .rebuild(action): .rebuild(action: action)
        }
    }
}
