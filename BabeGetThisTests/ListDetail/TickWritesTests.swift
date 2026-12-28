import XCTest
@testable import BabeGetThis

@MainActor
final class TickWritesTests: XCTestCase {
    private struct WeakTicks {
        weak var ticks: TickWrites?
    }

    private var clock: ManualClock!
    private var ticks: TickWrites!
    private var madeTicks: [WeakTicks] = []
    private var writes: [(id: String, value: Bool)] = []
    private var endedMoments: [String] = []
    private var gate = false
    private var heldWrites: [CheckedContinuation<Bool, Never>] = []

    override func setUp() async throws {
        clock = ManualClock()
        ticks = makeTicks()
    }

    override func tearDown() async throws {
        gate = false
        while !heldWrites.isEmpty { release(succeeding: true) }
        await settle()
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        clock.advance(by: TickMoment.confirmationGrace)
        await settle()
        ticks = nil
    }

    func testNothingIsWrittenBeforeTheSettleDelay() async {
        ticks.tap("a", stored: false)
        await settle()
        XCTAssertTrue(ticks.shown("a", stored: false))
        XCTAssertEqual(writes.count, 0)
        clock.advance(by: .milliseconds(349))
        await settle()
        XCTAssertEqual(writes.count, 0)
        clock.advance(by: .milliseconds(1))
        await settle()
        XCTAssertEqual(writes.map(\.value), [true])
    }

    func testTwoQuickTapsWriteTrueThenFalseInOrder() async {
        ticks.tap("a", stored: false)
        ticks.tap("a", stored: false)
        XCTAssertFalse(ticks.shown("a", stored: false))
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }

    func testATapDuringAWriteIsWrittenAfterIt() async {
        gate = true
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        // The first write is in flight.
        XCTAssertEqual(writes.count, 1)
        ticks.tap("a", stored: false)
        await settle()
        XCTAssertEqual(writes.count, 1, "writes for one item never overlap")
        release(succeeding: true)
        await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
        XCTAssertFalse(ticks.shown("a", stored: false))
    }

    func testAnEarlierWriteFinishingKeepsTheNewerLook() async {
        gate = true
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        ticks.tap("a", stored: false)
        release(succeeding: true)
        await settle()
        // The first write lands in the store.
        ticks.storeChanged(["a": true])
        XCTAssertFalse(ticks.shown("a", stored: true), "the second tap's look survives")
        XCTAssertFalse(ticks.placement("a", stored: true), "and the row stays where it started")
    }

    func testAConfirmedTickEndsWhenTheStoreCatchesUp() async {
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertNotNil(ticks.moments["a"])
        ticks.storeChanged(["a": true])
        await settle()
        XCTAssertNil(ticks.moments["a"])
        XCTAssertEqual(endedMoments, ["a"])
        XCTAssertTrue(ticks.isIdle)
    }

    func testAnUnconfirmedTickEndsAfterTheGrace() async {
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        clock.advance(by: .milliseconds(499))
        await settle()
        XCTAssertNotNil(ticks.moments["a"])
        clock.advance(by: .milliseconds(1))
        await settle()
        XCTAssertNil(ticks.moments["a"])
        XCTAssertTrue(ticks.isIdle)
    }

    func testANewTapDuringTheGraceKeepsItsLook() async {
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        clock.advance(by: .milliseconds(200))
        await settle()
        // 200 ms into the first write's grace.
        ticks.tap("a", stored: false)
        // Where that grace would have run out.
        clock.advance(by: .milliseconds(300))
        await settle()
        XCTAssertNotNil(ticks.moments["a"], "an older wait must not end a newer tap's moment")
        XCTAssertEqual(writes.map(\.value), [true], "the new tap is still inside its own settle delay")
        clock.advance(by: .milliseconds(50))
        await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }

    func testATickRightAfterAConfirmedOneStillWaitsTheSettleDelay() async {
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        ticks.storeChanged(["a": true])
        await settle()
        ticks.tap("a", stored: true)
        clock.advance(by: .milliseconds(349))
        await settle()
        XCTAssertEqual(writes.count, 1)
        clock.advance(by: .milliseconds(1))
        await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }

    func testAFailedLastWriteEndsTheMomentAtOnce() async {
        gate = true
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        release(succeeding: false)
        await settle()
        XCTAssertNil(ticks.moments["a"])
        XCTAssertFalse(ticks.shown("a", stored: false))
        XCTAssertTrue(ticks.isIdle, "no clock time passed since the failure")
    }

    func testAFailedFirstWriteDoesNotStopTheSecond() async {
        gate = true
        ticks.tap("a", stored: false)
        ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        release(succeeding: false)
        await settle()
        release(succeeding: true)
        await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }

    func testItemsDoNotWaitForEachOther() async {
        gate = true
        ticks.tap("a", stored: false)
        ticks.tap("b", stored: true)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(Set(writes.map(\.id)), ["a", "b"])
    }

    func testCancellingAnItemDropsItsQueuedWrite() async {
        ticks.tap("a", stored: false)
        ticks.cancel("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(writes.count, 0)
        XCTAssertNil(ticks.moments["a"])
    }

    func testTheWriteHappensAfterItsOwnerIsGone() async {
        var owned: TickWrites? = makeTicks()
        owned?.tap("a", stored: false)
        // The screen and its view model are gone.
        owned = nil
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(writes.map(\.value), [true])
    }

    private func makeTicks() -> TickWrites {
        let made = TickWrites(
            clock: clock,
            write: { [unowned self] id, value in await record(id, value) },
            onMomentEnded: { [unowned self] id in endedMoments.append(id) }
        )
        madeTicks.append(WeakTicks(ticks: made))
        return made
    }

    private func record(_ id: String, _ value: Bool) async -> Bool {
        writes.append((id, value))
        guard gate else { return true }
        return await withCheckedContinuation { heldWrites.append($0) }
    }

    private func release(succeeding: Bool) {
        guard !heldWrites.isEmpty else { return XCTFail("no write is held") }
        heldWrites.removeFirst().resume(returning: succeeding)
    }

    /// Sleeping hops off the main actor, so yielding alone cannot tell when a worker has got as
    /// far as it can. Being blocked can be seen; the extra yields then let any wrong extra work show.
    private func settle(file: StaticString = #filePath, line: UInt = #line) async {
        let timeout = ContinuousClock.now + .seconds(10)
        var quietYields = 0
        while quietYields < 50 {
            guard ContinuousClock.now < timeout else {
                return XCTFail("the workers never settled", file: file, line: line)
            }
            await Task.yield()
            quietYields = everyWorkerIsBlocked ? quietYields + 1 : 0
        }
    }

    /// Each pending item is either asleep on the clock or held in a write.
    private var everyWorkerIsBlocked: Bool {
        let running = madeTicks.compactMap(\.ticks).filter { !$0.isIdle }
        let pendingItems = running.reduce(0) { $0 + $1.moments.count }
        return running.allSatisfy { !$0.moments.isEmpty }
            && pendingItems == clock.sleeperCount + heldWrites.count
    }
}
