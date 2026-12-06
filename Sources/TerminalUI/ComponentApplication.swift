import Foundation
import TerminalUIComponentRuntime
import TerminalUICore
import TerminalUIRuntime

/// An optional presentation source and terminal-independent component harness.
@MainActor
package final class ComponentApplication: FramePreparingPresentation {
    package typealias Scheduler = ComponentRuntime.Scheduler
    private let runtime: ComponentRuntime
    private let rawApplication: (any TerminalApplication)?
    private let fallback: (UIAction) -> Void
    private let diagnostic: @MainActor (String) -> Void
    private var services = PresentationServices()

    isolated deinit { runtime.unmount() }

    package var hasPendingUpdates: Bool {
        runtime.hasPendingUpdates
    }

    package var hasPendingFrame: Bool { runtime.hasPendingFrame }

    package func prepareFrame() { runtime.prepareFrame() }

    package var revision: UInt64 {
        runtime.revision
    }

    package var metrics: ComponentMetrics {
        runtime.metrics
    }

    package init(
        root: some TerminalView,
        onAction: @escaping (UIAction) -> Void = { _ in },
        schedule: @escaping Scheduler = ComponentApplication.scheduleUpdate,
        diagnostic: @escaping @MainActor (String) -> Void = ComponentApplication.reportDiagnostic,
    ) {
        rawApplication = nil
        fallback = onAction
        self.diagnostic = diagnostic
        runtime = ComponentRuntime(makeRoot: { rootElement(lowerView(root)) }, schedule: schedule, diagnostic: diagnostic)
        runtime.connect(application: self, requestUpdate: services.requestUpdate)
    }

    /// Rebuilds the raw view for explicit invalidation or an unclaimed action.
    package init(
        rawApplication: any TerminalApplication,
        schedule: @escaping Scheduler = ComponentApplication.scheduleUpdate,
        diagnostic: @escaping @MainActor (String) -> Void = ComponentApplication.reportDiagnostic,
    ) {
        self.rawApplication = rawApplication
        fallback = { _ in }
        self.diagnostic = diagnostic
        runtime = ComponentRuntime(makeRoot: { rawApplication.view() }, schedule: schedule, diagnostic: diagnostic)
        runtime.connect(application: self, requestUpdate: services.requestUpdate)
    }

    package func connect(_ services: PresentationServices) {
        self.services = services
        runtime.connect(application: self, requestUpdate: services.requestUpdate)
    }

    @discardableResult
    package func resolve(invalidateRoot: Bool = false) -> Element {
        runtime.resolve(invalidateRoot: invalidateRoot)
    }

    package func focusDidChange(_ target: ScopedFocusTarget?) {
        runtime.focusDidChange(target)
        rawApplication?.focusDidChange(target?.engineID)
    }

    package var terminalSize: TerminalSize { runtime.terminalSize }
    package var focusedShortcutHints: String { runtime.focusedShortcutHints }

    package var theme: Theme {
        get { services.theme() }
        set {
            if let phase = UIEvaluationPhase.current {
                diagnostic("Theme mutation during \(phase) is not allowed")
                return
            }
            services.setTheme(newValue)
            // Keep the view rebuild pending if a preview runs inside a transaction.
            invalidate()
        }
    }

    package func sizeDidChange(_ size: TerminalSize) {
        runtime.sizeDidChange(size)
    }

    package func handle(_ action: UIAction) {
        // The host sends the initial size before the first frame. Mount resize handlers first.
        if case .resized(let size) = action {
            sizeDidChange(size)
            _ = resolve()
        }
        if runtime.handle(action) { return }
        let original = runtime.unscoped(action)
        if let rawApplication { rawApplication.handle(original) } else { fallback(original) }
        invalidate()
    }

    package func invalidate() {
        runtime.invalidate()
    }

    /// Writes take effect immediately; resolution/output waits until the outermost scope exits.
    @discardableResult
    package func transaction<Result>(_ work: () throws -> Result) rethrows -> Result {
        try runtime.transaction(work)
    }

    /// `path` lists view IDs and ForEach item IDs from the root.
    package func focusTarget(path: [AnyHashable] = [], id: String) -> ScopedFocusTarget? {
        _ = resolve()
        return runtime.focusTarget(path: path, id: id)
    }

    package func focusTarget(value: ViewID, in scope: ViewScope?) -> ScopedFocusTarget? {
        _ = resolve()
        return runtime.focusTarget(value: value, in: scope)
    }

    package func focusedValue(of type: ObjectIdentifier, in scope: ViewScope?) -> AnyHashable? {
        runtime.focusedValue(of: type, in: scope)
    }

    @discardableResult
    package func focus(_ target: ScopedFocusTarget) -> Bool {
        services.focus(target.engineID, resolve())
    }

    package func keepVisible(_ target: ScopedFocusTarget) {
        services.reveal(target.engineID)
    }

    package func scope(id: AnyHashable, in parent: ViewScope?) -> ViewScope? {
        _ = resolve()
        return runtime.scope(id: id, in: parent)
    }

    package func focusTarget(path: [AnyHashable], id: String, in scope: ViewScope?) -> ScopedFocusTarget? {
        _ = resolve()
        return runtime.focusTarget(path: path, id: id, in: scope)
    }

    package func reveal(id: AnyHashable, in scope: ViewScope?) -> Bool {
        _ = resolve()
        guard let address = runtime.revealTarget(id: id, in: scope) else { return false }
        services.reveal(address)
        return true
    }

    package var context: TerminalApplicationContext { TerminalApplicationContext(services: self) }

    package func stop() { services.stop() }

    package func runInTerminal(_ executable: String, arguments: [String]) async throws {
        guard let run = services.runInTerminal else { throw TerminalCommandError.sessionNotRunning }
        try await run(executable, arguments)
    }

    /// Ends the generation explicitly, useful when a harness/root is being reused.
    package func unmount() {
        runtime.unmount()
    }

    package static func scheduleUpdate(_ flush: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            await Task.yield()
            flush()
        }
    }

    package static func reportDiagnostic(_ message: String) {
        #if DEBUG
            FileHandle.standardError.write(Data("TerminalUI: \(message)\n".utf8))
        #endif
    }
}

extension ComponentApplication: ApplicationServices {}
