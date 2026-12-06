import Foundation
import TerminalUICore
import TerminalUIInput
import TerminalUIRendering

/// Hosts one component tree on the controlling terminal. Calls into the application occur on the main actor.
@MainActor
public final class TerminalHost {
    private struct CommandRequest {
        let id: UUID
        let command: TerminalCommand
        let completion: CheckedContinuation<Void, any Error>
        var cancelled = false
    }

    private static var sessionActive = false
    private let configuration: TerminalConfiguration
    private let engine: UIEngine
    private var needsRepaint = true
    private var needsViewRebuild = true
    private var stopped = false
    private var running = false
    private var inputSize: TerminalSize?
    private var applicationSource: RawApplicationPresentation?
    private var applicationID: ObjectIdentifier?
    private var sourceID: ObjectIdentifier?
    private weak var activeSource: (any TerminalPresentationSource)?
    private var lastNotifiedFocus: ScopedFocusTarget?
    private var sourceRevision: UInt64?
    private var updateWakeup: ApplicationUpdateWakeup?
    private var commandRequest: CommandRequest?
    public private(set) var frameWriteCount = 0

    private func presentation(_ application: any TerminalApplication) -> RawApplicationPresentation {
        let id = ObjectIdentifier(application)
        if applicationID != id {
            applicationID = id
            applicationSource = RawApplicationPresentation(application)
        }
        return applicationSource!
    }

    public init(configuration: TerminalConfiguration = .init(), theme: Theme = .init()) {
        self.configuration = configuration
        engine = UIEngine(theme: theme, textSelectionEnabled: configuration.mouseSelectionEnabled,
                          pointerMotionEnabled: configuration.mouseMotionEnabled, backdropFaintEnabled: configuration.extendedAttributes)
    }

    /// Allows interaction tests to share the engine used by programmatic focus requests.
    init(configuration: TerminalConfiguration = .init(), engine: UIEngine) {
        self.configuration = configuration
        self.engine = engine
    }

    /// Changes the active theme and schedules a redraw.
    public var theme: Theme {
        get { engine.theme }
        set { engine.theme = newValue; invalidate() }
    }

    /// Requests a redraw after application-owned state changes. Calls are coalesced.
    public func invalidate() {
        needsRepaint = true; needsViewRebuild = true
        updateWakeup?.signal()
    }

    /// The control currently receiving keyboard input.
    public var focusedID: String? {
        engine.focusedID
    }

    /// The current focus as an opaque handle, suitable for comparing scoped component targets.
    public var focusedTarget: ScopedFocusTarget? {
        engine.focusedID.map { ScopedFocusTarget(engineID: $0) }
    }

    private func publishFocus(to source: any TerminalPresentationSource) {
        guard inputSize != nil, activeSource === source, source.revision == sourceRevision else { return }
        let target = focusedTarget
        guard lastNotifiedFocus != target else { return }
        lastNotifiedFocus = target
        source.focusDidChange(target)
    }

    /// Focuses a control in the current view, keeping it visible in enclosing scroll views.
    @discardableResult
    public func focus(_ id: String, in root: Element) -> Bool {
        let result = engine.focus(id, in: root)
        if let activeSource { publishFocus(to: activeSource) }
        if result { needsRepaint = true; updateWakeup?.signal() }
        return result
    }

    /// Reveals identified content in its enclosing scroll views on the next render.
    public func keepVisible(_ id: String) {
        engine.keepVisible(id); invalidate()
    }

    /// Clears transient widget state before reusing an ID for a different semantic value.
    public func resetState(for id: String) {
        engine.resetState(for: id)
        if let activeSource { publishFocus(to: activeSource) }
        invalidate()
    }

    /// Requests an orderly shutdown. It is safe to call repeatedly.
    public func stop() {
        stopped = true
        updateWakeup?.signal()
    }

    /// Gives the controlling terminal to a foreground command until it exits, then redraws this host.
    /// The executable is resolved on PATH and arguments are passed verbatim. Only one command can run at a time.
    public func runInTerminal(_ executable: String, arguments: [String] = []) async throws {
        guard running, !stopped else { throw TerminalCommandError.sessionNotRunning }
        guard commandRequest == nil else { throw TerminalCommandError.commandInProgress }
        try Task.checkCancellation()
        let command = try TerminalCommand(executable: executable, arguments: arguments)
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                commandRequest = CommandRequest(id: id, command: command, completion: continuation)
                updateWakeup?.signal()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard self?.commandRequest?.id == id else { return }
                self?.commandRequest?.cancelled = true
            }
        }
    }

    private func completeCommand(_ result: Result<Void, any Error>) {
        let request = commandRequest
        commandRequest = nil
        request?.completion.resume(with: result)
    }

    /// Runs only between I/O operations so the editor is the only terminal reader or writer.
    private func handOffTerminal(_ request: CommandRequest, session: TerminalSession) async throws {
        do {
            try session.suspend()
            engine.cancelPointerPress()
            let result: Result<Void, any Error>
            do {
                try await request.command.run {
                    self.commandRequest?.cancelled == true || self.stopped || Task.isCancelled || session.terminationRequested
                }
                result = .success(())
            } catch {
                result = .failure(error)
            }
            if !stopped, !Task.isCancelled, !session.terminationRequested { try session.resume() }
            completeCommand(result)
        } catch {
            completeCommand(.failure(error))
            throw error
        }
    }

    /// Connects presentation services without acquiring a TTY or evaluating the root.
    public func connect(_ source: any TerminalPresentationSource) {
        if sourceID != ObjectIdentifier(source) {
            if sourceID != nil { engine.resetFocus() }
            sourceID = ObjectIdentifier(source)
            sourceRevision = nil
            lastNotifiedFocus = nil
            needsViewRebuild = true
        }
        activeSource = source
        var services = PresentationServices(requestUpdate: { [weak self] in
            self?.needsRepaint = true
            self?.updateWakeup?.signal()
        }, focus: { [weak self, weak source] id, root in
            guard let self, let source, self.activeSource === source else { return false }
            self.installPresentation(root, source: source)
            let focused = self.engine.focusInInstalledTree(id)
            self.publishFocus(to: source)
            if focused { self.needsRepaint = true; self.updateWakeup?.signal() }
            return focused
        }, reveal: { [weak self] id in
            self?.engine.keepVisible(id)
            self?.needsRepaint = true
            self?.updateWakeup?.signal()
        }, stop: { [weak self] in
            self?.stop()
        })
        services.theme = { [weak self] in self?.theme ?? .terminalNative }
        services.setTheme = { [weak self] in self?.theme = $0 }
        services.runInTerminal = { [weak self] executable, arguments in
            guard let self else { throw TerminalCommandError.sessionNotRunning }
            try await self.runInTerminal(executable, arguments: arguments)
        }
        source.connect(services)
    }

    package func setPreviewSize(width: Int, height: Int) {
        inputSize = TerminalSize(columns: width, rows: height)
    }

    /// Resolves a frame using the host's focus and theme without acquiring a TTY.
    public func preview(_ source: any TerminalPresentationSource, width: Int = 80, height: Int = 24) -> [String] {
        setPreviewSize(width: width, height: height)
        engine.configureImageSampling(enabled: false, cellAspect: nil)
        resolvePresentation(source, preparingFrame: width > 0 && height > 0)
        let frame = engine.repaintGrid(width: width, height: height)
        publishFocus(to: source)
        return frame.lines
    }

    private func resolvePresentation(_ source: any TerminalPresentationSource, preparingFrame: Bool = false) {
        connect(source)
        if let inputSize { source.sizeDidChange(inputSize) }
        if preparingFrame { (source as? any FramePreparingPresentation)?.prepareFrame() }
        func resolve() {
            let invalidateRoot = needsViewRebuild
            needsViewRebuild = false
            let root = source.resolve(invalidateRoot: invalidateRoot)
            installPresentation(root, source: source)
            publishFocus(to: source)
        }
        resolve()
        // Focus observers can write component state or ask the host to rebuild raw declarations.
        while needsViewRebuild || source.hasPendingUpdates {
            let previousRevision = source.revision
            resolve()
            // A transaction can deliberately defer resolution until its outermost scope exits.
            if source.revision == previousRevision { return }
        }
    }

    private func installPresentation(_ root: Element, source: any TerminalPresentationSource) {
        let size = inputSize.map { WidgetSize(width: $0.columns, height: $0.rows) }
        if sourceRevision != source.revision {
            sourceRevision = source.revision
            engine.updateTree(root, size: size)
        }
        if let size { engine.prepareNavigation(size: size) }
    }

    /// Shared by the terminal loop and terminal-independent interaction tests.
    func renderIfNeeded(_ application: any TerminalApplication, size: TerminalSize) -> CellGrid? {
        renderIfNeeded(presentation(application), size: size)
    }

    func renderIfNeeded(_ source: any TerminalPresentationSource, size: TerminalSize) -> CellGrid? {
        if inputSize != size { needsRepaint = true }
        inputSize = size
        let hasPendingFrame = (source as? any FramePreparingPresentation)?.hasPendingFrame == true
        guard needsRepaint || source.hasPendingUpdates || hasPendingFrame, size.columns > 0, size.rows > 0 else { return nil }
        resolvePresentation(source, preparingFrame: true)
        needsRepaint = false
        let frame = engine.repaintGrid(width: size.columns, height: size.rows)
        publishFocus(to: source)
        return frame
    }

    func handleInput(_ event: KeyEvent, application: any TerminalApplication) {
        handleInput(event, source: presentation(application))
    }

    package func handleInput(_ event: KeyEvent, source: any TerminalPresentationSource) {
        resolvePresentation(source)
        let result = engine.handleEventInInstalledTree(event)
        publishFocus(to: source)
        needsRepaint = true
        if case let .rebuild(action) = result {
            if let action { deliver(action, to: source) } else { invalidate() }
        }
    }

    func handleInput(_ event: TerminalEvent, application: any TerminalApplication) {
        handleInput(event, source: presentation(application))
    }

    package func handleInput(
        _ event: TerminalEvent, source: any TerminalPresentationSource, copySelection: (String) -> Void = { _ in },
    ) {
        switch event {
        case let .key(key): handleInput(key, source: source)
        case let .mouse(mouse):
            guard configuration.mouseEnabled, let size = inputSize, size.columns > 0, size.rows > 0 else { return }
            resolvePresentation(source)
            // Route each report against the effects of earlier events in the batch while output remains pending.
            engine.prepareMouseInput(width: size.columns, height: size.rows)
            let result = engine.handleMouseEvent(mouse, copySelection: copySelection) { callback in
                callback()
                invalidate()
            }
            publishFocus(to: source)
            needsRepaint = true
            if case let .rebuild(action) = result {
                if let action { deliver(action, to: source) } else { invalidate() }
            }
        }
    }

    func deliver(_ action: UIAction, to application: any TerminalApplication) {
        deliver(action, to: presentation(application))
    }

    func deliver(_ action: UIAction, to source: any TerminalPresentationSource) {
        if case let .resized(size) = action { inputSize = size }
        source.handle(action)
        needsRepaint = true
    }

    @discardableResult
    public func focus(_ target: ScopedFocusTarget, in source: any TerminalPresentationSource) -> Bool {
        resolvePresentation(source)
        let result = engine.focusInInstalledTree(target.engineID)
        publishFocus(to: source)
        if result { needsRepaint = true; updateWakeup?.signal() }
        return result
    }

    public func run(_ application: any TerminalApplication) async throws {
        try await run(presentation(application))
    }

    /// Acquires the controlling TTY and runs until stopped, cancelled, disconnected, or signalled.
    /// The host temporarily installs process-wide signal handlers and restores them when it exits.
    public func run(_ source: any TerminalPresentationSource) async throws {
        guard !running, !Self.sessionActive else { throw TerminalError.sessionAlreadyActive }
        guard ProcessInfo.processInfo.environment["TERM"] != "dumb" else { throw TerminalError.unsupportedTerminal }
        running = true
        Self.sessionActive = true
        stopped = false
        invalidate()
        defer {
            running = false
            Self.sessionActive = false
            completeCommand(.failure(CancellationError()))
        }
        let session = try TerminalSession(configuration: configuration)
        defer { session.restore() }
        let wakeup = try ApplicationUpdateWakeup()
        updateWakeup = wakeup
        defer { updateWakeup = nil; wakeup.finish() }
        var decoder = InputDecoder(pasteLimit: configuration.pasteLimit)
        let capability = configuration.colorCapability ?? .detect()
        let encoder = FrameEncoder(capability: capability,
                                   extendedAttributes: configuration.extendedAttributes)
        var output = TerminalFrameWriter(encoder: encoder) { bytes in
            try await Task.detached { try session.writeAll(bytes) }.value
        }
        var queriedGraphics = false
        defer {
            let cleanup = output.imageCleanupBytes
            if !cleanup.isEmpty { try? session.writeAll(cleanup) }
        }
        func readSize() throws -> TerminalSize {
            let dimensions = try session.dimensions()
            if engine.configureImageSampling(enabled: capability != .none, cellAspect: dimensions.cellAspect) {
                needsRepaint = true
            }
            return dimensions.size
        }
        var size = try readSize()
        connect(source)
        deliver(.resized(size), to: source)
        let clock = ContinuousClock()
        var escapeDeadline = EscapeDeadline(clock: clock, milliseconds: configuration.escapeTimeoutMilliseconds)
        let pointerTickInterval = Duration.milliseconds(60)
        var nextPointerTick: ContinuousClock.Instant?

        while !stopped, !Task.isCancelled, !session.terminationRequested {
            if let request = commandRequest {
                if request.cancelled {
                    completeCommand(.failure(CancellationError()))
                    continue
                }
                try await output.removeImages()
                try await handOffTerminal(request, session: session)
                if stopped || Task.isCancelled || session.terminationRequested { break }
                output.invalidate()
                decoder = InputDecoder(pasteLimit: configuration.pasteLimit)
                escapeDeadline = EscapeDeadline(clock: clock, milliseconds: configuration.escapeTimeoutMilliseconds)
                nextPointerTick = nil
                let resumedSize = try readSize()
                if resumedSize != size {
                    size = resumedSize
                    deliver(.resized(size), to: source)
                }
                needsRepaint = true
            }
            if let grid = renderIfNeeded(source, size: size) {
                if !queriedGraphics, !grid.imagePlacements.isEmpty {
                    queriedGraphics = true
                    try await Task.detached { try session.writeAll(Array(KittyGraphics.query.utf8)) }.value
                }
                try await output.writeFrame(grid)
                frameWriteCount += 1
            }
            if commandRequest != nil { continue }
            let timeout = escapeDeadline.pollTimeout
            // Await the reader even on cancellation before restoring/closing any descriptors.
            let input = try await withTaskCancellationHandler {
                try await Task.detached { try session.readInput(timeout: timeout, updateDescriptor: wakeup.descriptor) }.value
            } onCancel: { wakeup.signal() }
            wakeup.drain()
            if input.terminate || input.endOfFile { break }
            if commandRequest != nil { continue }
            let newSize = try readSize()
            if newSize != size {
                size = newSize
                deliver(.resized(size), to: source)
            }
            // Escape and incomplete escape sequences are resolved on an idle deadline.
            if !input.bytes.isEmpty {
                escapeDeadline.receivedInput()
                let events = decoder.feedEvents(input.bytes)
                if queriedGraphics {
                    for reply in decoder.kittyGraphicsReplies {
                        if output.acceptGraphicsReply(imageID: reply.imageID, success: reply.success) {
                            needsRepaint = true
                        }
                    }
                }
                var copies: [String] = []
                for event in events {
                    handleInput(event, source: source) { copies.append($0) }
                }
                for _ in 0 ..< decoder.completedTruncatedPastes {
                    deliver(.pasteTruncated, to: source)
                }
                for copy in copies {
                    try await Task.detached { try session.copySelection(copy) }.value
                }
            } else if escapeDeadline.consumeIfExpired() {
                for event in decoder.flushEscape() {
                    handleInput(event, source: source)
                }
            }
            if engine.wantsPointerTick {
                let now = clock.now
                if let next = nextPointerTick {
                    if now >= next {
                        if let result = engine.tickPointer() {
                            needsRepaint = true
                            if case let .rebuild(action) = result {
                                if let action { deliver(action, to: source) } else { invalidate() }
                            }
                        }
                        nextPointerTick = now.advanced(by: pointerTickInterval)
                    }
                } else {
                    nextPointerTick = now.advanced(by: pointerTickInterval)
                }
            } else {
                nextPointerTick = nil
            }
        }
    }
}
