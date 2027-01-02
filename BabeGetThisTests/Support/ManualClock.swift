import Foundation

/// A clock whose time moves only when a test says so.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        fileprivate var elapsed: Duration = .zero

        func advanced(by duration: Duration) -> Instant { Instant(elapsed: elapsed + duration) }
        func duration(to other: Instant) -> Duration { other.elapsed - elapsed }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.elapsed < rhs.elapsed }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var currentInstant = Instant()
    private var sleepers: [UUID: Sleeper] = [:]

    var now: Instant { lock.withLock { currentInstant } }
    var minimumResolution: Duration { .zero }
    var sleeperCount: Int { lock.withLock { sleepers.count } }

    func advance(by duration: Duration) {
        let woken = lock.withLock {
            currentInstant = currentInstant.advanced(by: duration)
            return removeDueSleepers()
        }
        woken.forEach { $0.continuation.resume() }
    }

    func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                suspend(Sleeper(deadline: deadline, continuation: continuation), as: id)
            }
        } onCancel: {
            let cancelled = lock.withLock { sleepers.removeValue(forKey: id) }
            cancelled?.continuation.resume(throwing: CancellationError())
        }
    }

    private func suspend(_ sleeper: Sleeper, as id: UUID) {
        let immediateResult: Result<Void, any Error>? = lock.withLock {
            // Checked under the lock: a cancellation before this point found no sleeper to wake.
            if Task.isCancelled { return .failure(CancellationError()) }
            if sleeper.deadline <= currentInstant { return .success(()) }
            sleepers[id] = sleeper
            return nil
        }
        if let immediateResult { sleeper.continuation.resume(with: immediateResult) }
    }

    /// Call with the lock held.
    private func removeDueSleepers() -> [Sleeper] {
        let due = sleepers.filter { $0.value.deadline <= currentInstant }
        due.keys.forEach { sleepers[$0] = nil }
        return due.values.sorted { $0.deadline < $1.deadline }
    }
}
