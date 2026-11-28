import TerminalUICore
import TerminalUILayoutEngine

/// A synchronous pointer session. The router owns lifetime and event delivery while
/// the initiating operation owns interpretation, live validation and rollback.
struct PointerCapture {
    let consumesEscape: Bool
    let tracksWheel: Bool
    let isValid: (InputGeometry) -> Bool
    let mouse: (MouseEvent, InputGeometry) -> InteractionOutcome
    var retainedPath: Set<ObjectIdentifier>?
    var cancel: () -> InteractionOutcome = { .unchanged }
    var wantsTick: (InputGeometry) -> Bool = { _ in false }
    var tick: (InputGeometry) -> InteractionOutcome = { _ in .unchanged }
    var resolved: (InputGeometry) -> InteractionOutcome = { _ in .unchanged }
}
