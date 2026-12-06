import TerminalUI

/// Shared presentation state and commands. The screen stores this value in one mounted @State slot.
public struct LayoutViewModel: Equatable, Sendable {
    public var status = "Ready"
    public var commandsOpen = false

    public init() {}

    public mutating func submit(_ command: String) {
        status = "Submitted \(command.count) characters"
    }

    public mutating func openCommands() {
        commandsOpen = true
    }

    public mutating func dismissCommands() {
        commandsOpen = false
    }

    public mutating func didFocus(_ pane: Pane) {
        status = "Focus: \(pane.title)"
    }

    public var topics: [ListRow] {
        [ListRow(id: "layout", title: "Negotiated layout"),
         ListRow(id: "components", title: "Stateful components"),
         ListRow(id: "composer", title: "Growing composer"),
         ListRow(id: "activity", title: "Activity indicator")]
    }
}
