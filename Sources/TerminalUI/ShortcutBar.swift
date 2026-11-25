import TerminalUICore

/// Shows hints for the focused control in a single row.
@TerminalComponent
public struct ShortcutBar: TerminalView {
    @ApplicationContext private var application
    private let fallback: String

    /// Displays `fallback` when the focused control has no hints.
    public init(fallback: String = "") {
        self.fallback = fallback
    }

    public var body: some TerminalView {
        let hints = application.focusedShortcutHints
        return StatusBar(hints.isEmpty ? fallback : hints)
    }
}

extension TerminalView {
    /// Binds a key and displays its hint while this control has focus.
    /// The hint describes the action, such as "open in editor". The bar adds the key name.
    /// Global shortcuts take precedence. The first matching focused binding wins.
    public func focusedShortcut(
        _ key: KeyEvent, _ hint: String, enabled: Bool = true, perform action: @escaping @MainActor () -> Void
    ) -> ModifiedView<Self> {
        let key = key.globalShortcut ?? key
        guard let label = key.focusedShortcutLabel else {
            preconditionFailure("focusedShortcut reserves Tab, Shift-Tab, Escape and paste for the terminal UI")
        }
        return ModifiedView(content: self, deferToBody: true) { element in
            guard let id = element.controlID else { preconditionFailure("focusedShortcut requires a focusable control") }
            guard enabled else { return element }
            let actionID = "@key:\(element.keyActions.count):\(id)"
            var value = element.onKey(key, activate: actionID, hint: "\(label) \(hint)")
            value.behaviors.append(ElementBehavior(.activate, id: actionID) { _ in action() })
            return value
        }
    }

    /// Describes existing controls, such as "↑/↓ scroll".
    public func shortcutHints(_ text: String) -> ModifiedView<Self> {
        ModifiedView(content: self, deferToBody: true) { element in
            precondition(element.controlID != nil, "shortcutHints requires a focusable control")
            var value = element
            value.shortcutHints = text
            return value
        }
    }
}

private extension KeyEvent {
    var focusedShortcutLabel: String? {
        switch self {
        case .tab, .backTab, .escape, .paste: nil
        case .enter: "Enter"
        case .shiftEnter: "Shift+Enter"
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        case .shiftUp: "Shift+↑"
        case .shiftDown: "Shift+↓"
        case .shiftLeft: "Shift+←"
        case .shiftRight: "Shift+→"
        case .backspace: "Backspace"
        case .delete: "Delete"
        case .home: "Home"
        case .end: "End"
        case .pageUp: "PgUp"
        case .pageDown: "PgDn"
        case .controlC: "Ctrl+C"
        case .controlD: "Ctrl+D"
        case .controlP: "Ctrl+P"
        case .character(let key): key == " " ? "Space" : String(key)
        case .altCharacter(let key): key == " " ? "Alt+Space" : "Alt+\(key)"
        case .controlCharacter(let key): key == " " ? "Ctrl+Space" : "Ctrl+\(key)"
        }
    }
}
