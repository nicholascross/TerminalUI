import TerminalUICore

/// Effects from a completed input callback. Damage operates on the scene that issued it.
package enum InteractionOutcome {
    case unchanged
    case repaint(WidgetStateKey)
    case rebuild(UIAction?)
    case focusChanged
    case shortcut(UIAction)
    case textSelection(copy: String?)
    case resize(apply: () -> Bool, notify: (@MainActor () -> Void)? = nil)
    case invalidateLayout(WidgetStateKey, result: UIEventResult = .repaint)
    case pointer(PointerDamage, needsLayout: Bool = false, result: UIEventResult = .repaint)

    package var event: UIEventResult {
        switch self {
        case .unchanged, .repaint, .focusChanged, .textSelection, .resize: .repaint
        case let .invalidateLayout(_, result), let .pointer(_, _, result): result
        case let .rebuild(action): .rebuild(action: action)
        case let .shortcut(action): .rebuild(action: action)
        }
    }
}
