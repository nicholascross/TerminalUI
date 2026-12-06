@MainActor
final class UpdateDriver {
    private let schedule: ComponentRuntime.Scheduler
    var wake: () -> Void = {}
    var dirty: Set<String> = []
    var pendingFrames: [String: FrameSchedule] = [:]
    var mounts: [String: MountedComponent] = [:]
    var evaluating: MountedComponent?
    weak var applicationServices: (any ApplicationServices)?
    private var pending = false
    private(set) var transactionDepth = 0
    var metrics = ComponentMetrics()
    let diagnostic: @MainActor (String) -> Void
    private var deferredRequest = false
    private var ticket: UInt64 = 0

    init(schedule: @escaping ComponentRuntime.Scheduler, diagnostic: @escaping @MainActor (String) -> Void) {
        self.schedule = schedule
        self.diagnostic = diagnostic
    }

    func changed(_ subscribers: Set<String>) {
        metrics.stateWrites += 1
        dirty.formUnion(subscribers)
        guard !subscribers.isEmpty else { return }
        requestFlush()
    }

    func requestFlush() {
        if transactionDepth > 0 {
            deferredRequest = true
            return
        }
        guard !pending else { return }
        pending = true
        ticket &+= 1
        let current = ticket
        metrics.scheduledFlushes += 1
        schedule { [weak self] in
            guard let self, pending, ticket == current else { return }
            wake()
        }
    }

    func consume() {
        pending = false
        ticket &+= 1
    }

    func transaction<Result>(_ work: () throws -> Result) rethrows -> Result {
        transactionDepth += 1
        defer {
            transactionDepth -= 1
            if transactionDepth == 0, deferredRequest || !dirty.isEmpty {
                deferredRequest = false
                requestFlush()
            }
        }
        return try work()
    }
}

/// Counts distinct kinds of component work; terminal painting/output are measured separately.
public struct ComponentMetrics: Equatable, Sendable {
    public internal(set) var mounts = 0
    public internal(set) var unmounts = 0
    public internal(set) var stateWrites = 0
    public internal(set) var scheduledFlushes = 0
    public internal(set) var bodyEvaluations = 0
    public internal(set) var componentReconciliations = 0
    public init() {}
}
