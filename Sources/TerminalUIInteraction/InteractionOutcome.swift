import TerminalUICore
import TerminalUILayoutEngine

/// Routing describes its effect without reaching into renderer state.
package enum InteractionOutcome {
    case unchanged
    case repaint(RepaintTarget)
    case rebuild(UIAction?)
    case textSelection(copy: String?)
    case invalidateLayout(RepaintTarget, onCommit: (@MainActor () -> Void)?, result: UIEventResult = .repaint)

    package var event: UIEventResult {
        switch self {
        case .unchanged, .repaint, .textSelection: .repaint
        case let .invalidateLayout(_, _, result): result
        case let .rebuild(action): .rebuild(action: action)
        }
    }
}
