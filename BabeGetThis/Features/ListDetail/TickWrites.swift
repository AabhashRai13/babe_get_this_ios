import Foundation
import Observation

/// Owns every pending tick of one list and writes them, one item at a time, in tap order.
@MainActor
@Observable
final class TickWrites {
    /// Returns false when the write failed.
    typealias Write = @MainActor (_ itemId: String, _ isPickedUp: Bool) async -> Bool

    private(set) var moments: [String: TickMoment] = [:]
    private var workers: [String: Worker] = [:]
    @ObservationIgnored private var latestStored: [String: Bool] = [:]

    private let clock: any Clock<Duration>
    private let write: Write
    private let onMomentEnded: @MainActor (_ itemId: String) -> Void

    init(
        clock: any Clock<Duration> = ContinuousClock(),
        write: @escaping Write,
        onMomentEnded: @escaping @MainActor (_ itemId: String) -> Void = { _ in }
    ) {
        self.clock = clock
        self.write = write
        self.onMomentEnded = onMomentEnded
    }

    /// Nothing queued, writing or waiting.
    var isIdle: Bool { workers.isEmpty }

    func shown(_ itemId: String, stored: Bool) -> Bool {
        moments[itemId]?.shown ?? stored
    }

    /// Where the row belongs: its origin while a moment exists, so it does not move mid-tick.
    func placement(_ itemId: String, stored: Bool) -> Bool {
        moments[itemId]?.origin ?? stored
    }

    func tap(_ itemId: String, stored: Bool) {
        let shown = flipMoment(of: itemId, stored: stored)
        guard let worker = workers[itemId] else {
            workers[itemId] = Worker(queue: [settlingWrite(of: shown)])
            startWorker(for: itemId)
            return
        }
        if worker.hasNothingToWrite {
            workers[itemId]?.queue.append(settlingWrite(of: shown))
            worker.wait?.cancel()
        } else {
            workers[itemId]?.queue.append(QueuedWrite(value: shown, settling: nil))
        }
    }

    /// Takes every item's stored value, after each emission of the store.
    func storeChanged(_ stored: [String: Bool]) {
        latestStored = stored
        for itemId in moments.keys where isConfirmed(itemId) && workers[itemId]?.hasNothingToWrite == true {
            endMoment(of: itemId)
            workers[itemId]?.wait?.cancel()
        }
    }

    /// The item is being deleted: forgets its tick and every write not yet started.
    func cancel(_ itemId: String) {
        moments[itemId] = nil
        workers[itemId]?.queue.removeAll()
        workers[itemId]?.wait?.cancel()
    }

    // MARK: - Moments

    private func flipMoment(of itemId: String, stored: Bool) -> Bool {
        var moment = moments[itemId]
        moment?.tapAgain()
        let flipped = moment ?? TickMoment(stored: stored)
        moments[itemId] = flipped
        return flipped.shown
    }

    private func isConfirmed(_ itemId: String) -> Bool {
        guard let moment = moments[itemId], let stored = latestStored[itemId] else { return false }
        return moment.isConfirmed(byStored: stored)
    }

    private func endMoment(of itemId: String) {
        guard moments.removeValue(forKey: itemId) != nil else { return }
        onMomentEnded(itemId)
    }

    // MARK: - Workers

    private struct QueuedWrite {
        let value: Bool
        let settling: Deadline?
    }

    private struct Worker {
        var queue: [QueuedWrite]
        var isWriting = false
        /// How long the last write's value may wait for the store; nil when that write failed.
        var grace: Deadline?
        var wait: Task<Void, Never>?

        var hasNothingToWrite: Bool { queue.isEmpty && !isWriting }
    }

    private enum Step {
        case wait(until: Deadline)
        case write(Bool)
    }

    /// The deadline counts from the tap, not from when the worker gets to run.
    private func settlingWrite(of value: Bool) -> QueuedWrite {
        QueuedWrite(value: value, settling: clock.deadline(after: TickMoment.settleDelay))
    }

    private func startWorker(for itemId: String) {
        // Strong on purpose: a pending tick is still saved after the screen that owned it is gone.
        Task { await self.work(on: itemId) }
    }

    private func work(on itemId: String) async {
        while let step = nextStep(for: itemId) {
            switch step {
            case .wait(let deadline): await wait(until: deadline, for: itemId)
            case .write(let value): await writeNext(value, for: itemId)
            }
        }
        workers[itemId] = nil
        endMoment(of: itemId)
    }

    /// Decided afresh after every suspension, because a tap, a cancel or the store may have
    /// changed what the worker was waiting for.
    private func nextStep(for itemId: String) -> Step? {
        guard let worker = workers[itemId] else { return nil }
        if let next = worker.queue.first {
            if let settling = next.settling, !settling.hasPassed() { return .wait(until: settling) }
            return .write(next.value)
        }
        if let grace = worker.grace, !grace.hasPassed(), moments[itemId] != nil, !isConfirmed(itemId) {
            return .wait(until: grace)
        }
        return nil
    }

    private func wait(until deadline: Deadline, for itemId: String) async {
        let wait = Task { await deadline.wait() }
        workers[itemId]?.wait = wait
        await wait.value
        workers[itemId]?.wait = nil
    }

    private func writeNext(_ value: Bool, for itemId: String) async {
        workers[itemId]?.queue.removeFirst()
        workers[itemId]?.isWriting = true
        let succeeded = await write(itemId, value)
        workers[itemId]?.isWriting = false
        workers[itemId]?.grace = succeeded ? clock.deadline(after: TickMoment.confirmationGrace) : nil
    }
}

/// A point in time on a clock whose concrete type is not known.
private struct Deadline {
    let hasPassed: @Sendable () -> Bool
    /// Returns at the deadline, or earlier when the waiting task is cancelled.
    let wait: @Sendable () async -> Void
}

private extension Clock<Duration> {
    func deadline(after delay: Duration) -> Deadline {
        let instant = now.advanced(by: delay)
        return Deadline(
            hasPassed: { now >= instant },
            wait: { try? await sleep(until: instant, tolerance: nil) }
        )
    }
}
