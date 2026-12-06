/// One mounted frame schedule. The timer is disarmed while its request is pending.
@MainActor
final class FrameSchedule {
    private let identity: String
    private weak var driver: UpdateDriver?
    private let origin = ContinuousClock.now
    private let sample: @MainActor (Duration) -> Duration
    private var task: Task<Void, Never>?

    init(identity: String, driver: UpdateDriver, interval: Duration, sample: @escaping @MainActor (Duration) -> Duration) {
        self.identity = identity
        self.driver = driver
        self.sample = sample
        arm(from: origin, after: interval)
    }

    private func arm(from reference: ContinuousClock.Instant, after delay: Duration) {
        task = Task { [weak self] in
            let clock = ContinuousClock()
            var now = clock.now
            var remaining = delay - reference.duration(to: now)
            while remaining > .zero {
                // The underlying clock API cannot represent arbitrarily distant sleep deadlines.
                do { try await clock.sleep(until: now + min(remaining, .seconds(86400))) } catch { return }
                now = clock.now
                remaining = delay - reference.duration(to: now)
            }
            guard !Task.isCancelled, let self, let driver else { return }
            task = nil
            let shouldWake = driver.pendingFrames.isEmpty
            driver.pendingFrames[identity] = self
            if shouldWake { driver.wake() }
        }
    }

    func prepare(at now: ContinuousClock.Instant) {
        let untilNext = sample(origin.duration(to: now))
        arm(from: now, after: untilNext)
    }

    func cancel() {
        task?.cancel()
        task = nil
        driver?.pendingFrames.removeValue(forKey: identity)
    }
}
