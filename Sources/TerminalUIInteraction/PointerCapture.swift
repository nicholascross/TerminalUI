import TerminalUICore

/// A synchronous primary-button session. The router owns lifetime and delivery.
struct PointerCapture {
    let consumesEscape: Bool
    let tracksWheel: Bool
    let isValid: () -> Bool
    let mouse: (MouseEvent) -> InteractionOutcome
    var cancel: () -> InteractionOutcome = { .unchanged }
    var wantsTick: () -> Bool = { false }
    var tick: () -> InteractionOutcome = { .unchanged }
    var resolved: () -> InteractionOutcome = { .unchanged }
}
