public enum KeyEvent: Equatable, Sendable {
    case tab, backTab, enter, shiftEnter, escape, up, down, left, right, backspace, controlC, controlD, controlP
    case delete, home, end, pageUp, pageDown, shiftLeft, shiftRight, shiftUp, shiftDown
    case character(Character), paste(String)
    /// Modified printable ASCII keys. Control-C/D/P retain their dedicated cases.
    case altCharacter(Character), controlCharacter(Character)
}

extension KeyEvent {
    /// The modified keys accepted by both shortcut declarations and routing.
    package var globalShortcut: KeyEvent? {
        switch self {
        case .controlC, .controlD, .controlP: return self
        case .altCharacter(let character), .controlCharacter(let character):
            guard let ascii = character.asciiValue, (32...126).contains(ascii) else { return nil }
            if case .controlCharacter = self {
                switch character {
                case "c": return .controlC
                case "d": return .controlD
                case "p": return .controlP
                default: break
                }
            }
            return self
        default: return nil
        }
    }

    package func validatedGlobalShortcut() -> KeyEvent {
        guard let key = globalShortcut else {
            preconditionFailure(
                "Unsupported global keyboard shortcut: \(self). Use .altCharacter or .controlCharacter with printable ASCII (space through ~), or .controlC, .controlD, .controlP."
            )
        }
        return key
    }
}

extension KeyEvent {
    /// Resolves movement within a nonempty, ordered range of items.
    public func navigationIndex(from index: Int, count: Int, pageSize: Int, horizontal: Bool = false) -> Int? {
        guard count > 0 else { return nil }
        let last = count - 1
        let index = min(last, max(0, index))
        let page = max(0, pageSize)
        return switch self {
        case .up where !horizontal, .left where horizontal: max(0, index - 1)
        case .down where !horizontal, .right where horizontal: min(last, index + 1)
        case .pageUp: index - min(index, page)
        case .pageDown: index + min(last - index, page)
        case .home: 0
        case .end: last
        default: nil
        }
    }
}
