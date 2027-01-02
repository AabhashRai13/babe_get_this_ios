import XCTest
@testable import BabeGetThis

/// Waits until every tick worker has got as far as it can.
///
/// Sleeping hops off the main actor, so yielding alone cannot tell when that is. Being blocked
/// can be seen; the extra yields then let any wrong extra work show.
@MainActor
func settleTicks(
    _ liveTicks: () -> [TickWrites],
    on clock: ManualClock,
    heldWrites: () -> Int,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    let timeout = ContinuousClock.now + .seconds(10)
    var quietYields = 0
    while quietYields < 50 {
        guard ContinuousClock.now < timeout else {
            return XCTFail("the workers never settled", file: file, line: line)
        }
        await Task.yield()
        let isBlocked = everyWorkerIsBlocked(in: liveTicks(), blockedCount: clock.sleeperCount + heldWrites())
        quietYields = isBlocked ? quietYields + 1 : 0
    }
}

/// Each pending item is either asleep on the clock or held in a write.
@MainActor
private func everyWorkerIsBlocked(in ticks: [TickWrites], blockedCount: Int) -> Bool {
    let running = ticks.filter { !$0.isIdle }
    let pendingItems = running.reduce(0) { $0 + $1.moments.count }
    return running.allSatisfy { !$0.moments.isEmpty } && pendingItems == blockedCount
}

extension ListDetailViewModel {
    /// Ticks the item and lets its write, and the wait for the store after it, run to the end.
    func tickAndFinish(_ id: String, on clock: ManualClock,
                       file: StaticString = #filePath, line: UInt = #line) async {
        tick(id)
        for wait in [TickMoment.settleDelay, TickMoment.confirmationGrace] {
            clock.advance(by: wait)
            await settleTicks({ [ticks] }, on: clock, heldWrites: { 0 }, file: file, line: line)
        }
    }
}
