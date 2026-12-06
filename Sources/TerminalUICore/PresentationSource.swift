/// The lower-level, action-driven application contract remains available without components.
@MainActor
public protocol TerminalApplication: AnyObject {
    func view() -> Element
    func handle(_ action: UIAction)
    /// Receives the focused control ID, or nil when focus leaves all controls.
    /// Call the host's invalidate() if the view depends on this value.
    func focusDidChange(_ id: String?)
}

extension TerminalApplication {
    public func focusDidChange(_: String?) {}
}

/// Services supplied by a terminal host, or a terminal-independent harness.
@MainActor
public struct PresentationServices {
    public var requestUpdate: () -> Void
    public var focus: (String, Element) -> Bool
    public var reveal: (String) -> Void
    public var stop: () -> Void
    package var theme: () -> Theme = { .terminalNative }
    package var setTheme: (Theme) -> Void = { _ in }
    package var runInTerminal: ((String, [String]) async throws -> Void)?

    public init(
        requestUpdate: @escaping () -> Void = {},
        focus: @escaping (String, Element) -> Bool = { _, _ in false },
        reveal: @escaping (String) -> Void = { _ in },
        stop: @escaping () -> Void = {},
    ) {
        self.requestUpdate = requestUpdate
        self.focus = focus
        self.reveal = reveal
        self.stop = stop
    }
}

/// Supplies fully resolved elements. A host never evaluates component bodies itself.
@MainActor
public protocol TerminalPresentationSource: AnyObject {
    var hasPendingUpdates: Bool { get }
    var revision: UInt64 { get }
    func connect(_ services: PresentationServices)
    func resolve(invalidateRoot: Bool) -> Element
    func handle(_ action: UIAction)
    /// Called after host focus changes, outside component evaluation.
    /// Mark the presentation pending if its declarations depend on the change.
    func focusDidChange(_ target: ScopedFocusTarget?)
    /// Supplies host or preview dimensions before resolving the next frame.
    func sizeDidChange(_ size: TerminalSize)
}

extension TerminalPresentationSource {
    public func focusDidChange(_: ScopedFocusTarget?) {}
    public func sizeDidChange(_: TerminalSize) {}
}

@MainActor
package protocol FramePreparingPresentation: TerminalPresentationSource {
    var hasPendingFrame: Bool { get }
    func prepareFrame()
}

/// An explicit, generation-scoped control address obtained from a mounted component root.
public struct ScopedFocusTarget: Hashable, Sendable {
    package let engineID: String
    package init(engineID: String) {
        self.engineID = engineID
    }
}

/// A mounted lookup scope. Removed scopes never reconnect to a replacement generation.
public struct ViewScope: Hashable, Sendable {
    package let identity: String
    package init(identity: String) { self.identity = identity }
}
