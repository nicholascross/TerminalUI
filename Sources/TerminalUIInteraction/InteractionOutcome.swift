import TerminalUICore
import TerminalUILayoutEngine

package struct ResizeCommit {
    package let key: WidgetStateKey
    package let size: Int
    package let notify: (@MainActor () -> Void)?
}

/// Routing describes its effect without reaching into renderer state.
package enum InteractionOutcome {
    case unchanged
    case repaint(RepaintTarget)
    case rebuild(UIAction?)
    case textSelection(copy: String?)
    case resize(LayoutNode, StackResizeAllocation?, commit: ResizeCommit? = nil)
    case invalidateLayout(RepaintTarget, result: UIEventResult = .repaint)

    package var event: UIEventResult {
        switch self {
        case .unchanged, .repaint, .textSelection, .resize: .repaint
        case let .invalidateLayout(_, result): result
        case let .rebuild(action): .rebuild(action: action)
        }
    }
}
