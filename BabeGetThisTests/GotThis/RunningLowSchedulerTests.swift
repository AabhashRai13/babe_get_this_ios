import XCTest
@testable import BabeGetThis

/// Android's `RunningLowWorkerTest`, for a notification that is planned ahead (IOS-1, IOS-2).
@MainActor
final class RunningLowSchedulerTests: XCTestCase {
    private let day = GotThisTestTime.day
    /// Monday 23 November 2026, noon. The shopper buys on Saturdays.
    private let clock = GotThisTestClock(GotThisTestTime.millis(2026, 11, 23, 12))
    private let friday = GotThisTestTime.millis(2026, 11, 27, 18)
    private let prefs = FakeGotThisPrefs()
    private let gate = FakeNotificationGate()
    private let remote = FakeGotThisRemote()
    private let owner = SyncTestUserId(nil)
    private let session = SyncTestUserId(nil)
    private var database: AppDatabase!
    private var repository: GotThisRepository!
    private var switches: GotThisSwitches!
    private var scheduler: RunningLowScheduler!

    override func setUp() async throws {
        database = try AppDatabase.inMemory()
        repository = GotThisRepository(database: database, prefs: prefs, syncKicker: CountingSyncKicker(),
                                       safeCall: SafeCall(reporter: SilentAppErrorReporter()), now: clock.read)
        makeScheduler()
    }

    private func makeScheduler() {
        switches = GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags())
        let (remote, owner, session) = (remote, owner, session)
        scheduler = RunningLowScheduler(
            repository: repository, prefs: prefs, switches: switches, notifications: gate, remote: { remote },
            ownerId: { owner.value }, liveSessionUserId: { session.value }, now: clock.read, zone: { GotThisTestTime.utc })
    }

    private func signIn(_ userId: String? = "u1") {
        owner.value = userId
        session.value = userId
    }

    private func buyEverySaturday(_ name: String = "Eggs", as accountId: String?) async throws {
        let saturdays = [GotThisTestTime.millis(2026, 10, 31, 12)] + [7, 14, 21].map { GotThisTestTime.millis(2026, 11, $0, 12) }
        try await database.insert(saturdays.map {
            TestData.purchase("\(name)-\($0)", accountId: accountId, itemKey: ItemKey.of(name), name: name, boughtAt: $0)
        })
    }

    // MARK: - Whose week it is

    func testAnAccountClaimsTheWeekBeforeScheduling() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        XCTAssertEqual(remote.claimedWeeks, ["2026-W48"])
        XCTAssertEqual(gate.scheduled?.firesAt, friday)
        XCTAssertEqual(gate.scheduled?.names, ["Eggs"])
        XCTAssertEqual(prefs.runningLowWeeks("u1"), [RunningLowWeek(isoWeek: "2026-W48", isOurs: true, firesAt: friday)])
    }

    func testAWeekLostToAnotherPhoneIsSkippedAndNotAskedAgain() async throws {
        signIn()
        remote.claimReply = { _ in false }
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        await scheduler.refresh(.allowed)
        XCTAssertEqual(remote.claimedWeeks, ["2026-W48"])
        XCTAssertNil(gate.scheduled)
    }

    func testReplanningAWeekAlreadyWonDoesNotClaimAgain() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        try await buyEverySaturday("Milk", as: "u1")
        await scheduler.refresh(.allowed)
        XCTAssertEqual(remote.claimedWeeks.count, 1)
        XCTAssertEqual(gate.scheduled?.names, ["Eggs", "Milk"])
    }

    func testAWeekWhoseNotificationHasFiredIsNotUsedTwice() async throws {
        signIn()
        // No usual day, so something is due every evening from the 24th on.
        try await database.insert([1, 9, 16].map {
            TestData.purchase("c\($0)", itemKey: "coffee", name: "Coffee", boughtAt: GotThisTestTime.millis(2026, 11, $0, 12))
        })
        await scheduler.refresh(.allowed)
        let first = try XCTUnwrap(gate.scheduled)
        clock.now = first.firesAt + 1
        await scheduler.refresh(.allowed)
        XCTAssertNotEqual(gate.scheduled?.isoWeek, first.isoWeek)
        XCTAssertEqual(Set(remote.claimedWeeks).count, remote.claimedWeeks.count)
    }

    /// The app can be killed while it waits for a claim, and the notification planned before then still fires.
    func testAPlannedWeekIsRememberedUntilItsNotificationIsReplaced() async throws {
        signIn()
        let thursday = GotThisTestTime.millis(2026, 11, 26, 12)
        clock.now = thursday
        try await database.insert([21, 14, 7].map {
            TestData.purchase("c\($0)", itemKey: "coffee", name: "Coffee", boughtAt: thursday - $0 * day)
        })
        await scheduler.refresh(.allowed)
        let tonight = try XCTUnwrap(gate.scheduled?.firesAt)

        try await database.insert([TestData.purchase("c0", itemKey: "coffee", name: "Coffee", boughtAt: thursday)])
        remote.claimReply = { [prefs] _ in
            XCTAssertEqual(prefs.runningLowWeeks("u1").first?.firesAt, tonight)
            return true
        }
        await scheduler.refresh(.allowed)

        XCTAssertEqual(remote.claimedWeeks, ["2026-W48", "2026-W49"])
        XCTAssertEqual(prefs.runningLowWeeks("u1"), [
            RunningLowWeek(isoWeek: "2026-W48", isOurs: true),
            RunningLowWeek(isoWeek: "2026-W49", isOurs: true, firesAt: gate.scheduled?.firesAt),
        ])
    }

    func testAClaimThatFailsSchedulesNothingAndIsTriedNextTime() async throws {
        signIn()
        remote.claimReply = { _ in throw FakeRemoteFailure() }
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
        remote.claimReply = { _ in true }
        await scheduler.refresh(.allowed)
        XCTAssertEqual(gate.scheduled?.firesAt, friday)
    }

    func testGoingToTheBackgroundNeverTouchesTheNetwork() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.onlyWeeksAlreadyWon)
        XCTAssertEqual(remote.claimedWeeks, [])
        XCTAssertNil(gate.scheduled)
        await scheduler.refresh(.allowed)
        await scheduler.refresh(.onlyWeeksAlreadyWon)
        XCTAssertEqual(remote.claimedWeeks.count, 1)
        XCTAssertEqual(gate.scheduled?.firesAt, friday)
    }

    func testAGuestClaimsOnThePhone() async throws {
        try await buyEverySaturday(as: nil)
        await scheduler.refresh(.onlyWeeksAlreadyWon)
        XCTAssertEqual(remote.claimedWeeks, [])
        XCTAssertEqual(gate.scheduled?.firesAt, friday)
    }

    func testASignedInOwnerWithoutALiveSessionStaysSilent() async throws {
        owner.value = "u1"
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        XCTAssertEqual(remote.claimedWeeks, [])
        XCTAssertNil(gate.scheduled)
    }

    // MARK: - A reason that is gone

    private func scheduleForAGuest() async throws {
        try await buyEverySaturday(as: nil)
        await scheduler.refresh(.allowed)
        XCTAssertNotNil(gate.scheduled)
    }

    func testBuyingTheLastDueItemWithdrawsTheNotification() async throws {
        try await scheduleForAGuest()
        try await database.insert([TestData.purchase("new", accountId: nil, itemKey: "egg", name: "Eggs", boughtAt: clock.now)])
        await scheduler.refresh(.onlyWeeksAlreadyWon)
        XCTAssertNil(gate.scheduled)
        XCTAssertEqual(prefs.runningLowWeeks("").map(\.firesAt), [nil], "the week can still be used")
    }

    func testClearingHistoryWithdrawsTheNotification() async throws {
        try await scheduleForAGuest()
        _ = await repository.clearPurchaseHistory(ownerId: nil)
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
    }

    func testTurningTheSwitchOffWithdrawsTheNotification() async throws {
        try await scheduleForAGuest()
        switches.runningLowEnabled = false
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
    }

    func testSigningOutWithdrawsTheNotification() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        XCTAssertNotNil(gate.scheduled)
        signIn(nil)
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
    }

    // MARK: - Already shown

    func testAnOrdinaryRefreshLeavesAShownNotificationToBeRead() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        await scheduler.refresh(.allowed)
        clock.now = friday + 1
        await scheduler.refresh(.allowed)
        await scheduler.refresh(.onlyWeeksAlreadyWon)
        XCTAssertEqual(gate.removalsOfShown, 0)
    }

    func testAChangeOfOwnerTakesAShownNotificationAway() async throws {
        signIn()
        await scheduler.refresh(.allowed)
        signIn("u2")
        await scheduler.refresh(.allowed)
        XCTAssertEqual(gate.removalsOfShown, 1)
        signIn(nil)
        await scheduler.refresh(.allowed)
        XCTAssertEqual(gate.removalsOfShown, 2)
    }

    func testAnotherAccountsNotificationCannotFireWhileAWeekIsClaimed() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        try await buyEverySaturday("Milk", as: "u2")
        await scheduler.refresh(.allowed)
        signIn("u2")
        remote.claimReply = { [gate] _ in
            gate.fire()
            return true
        }
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.shown)
        XCTAssertEqual(gate.scheduled?.names, ["Milk"])
    }

    func testANotificationThatFiresWhileAClearWaitsIsTakenAwayToo() async throws {
        try await scheduleForAGuest()
        gate.holdNextPermission()
        let earlier = Task { await scheduler.refresh(.allowed) }
        await listDetailEventually("the earlier refresh never started") { gate.isHolding }
        let clear = Task { await scheduler.historyCleared() }
        try await Task.sleep(for: .milliseconds(50))
        gate.fire()
        gate.release()
        await earlier.value
        await clear.value
        XCTAssertNil(gate.shown)
    }

    // MARK: - Nobody to tell

    func testWithoutPermissionNothingIsClaimed() async throws {
        signIn()
        try await buyEverySaturday(as: "u1")
        for permission in [NotificationPermission.notAsked, .refused] {
            gate.answer = permission
            await scheduler.refresh(.allowed)
        }
        XCTAssertEqual(remote.claimedWeeks, [])
        XCTAssertNil(gate.scheduled)
    }

    func testAHoldoutPersonGetsNothingAndClaimsNothing() async throws {
        prefs.holdoutOn = true
        prefs.guestHoldoutNumber = 0
        makeScheduler()
        try await buyEverySaturday(as: nil)
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
        XCTAssertEqual(prefs.runningLowWeeks(""), [])
        XCTAssertEqual(remote.claimedWeeks, [])
    }

    // MARK: - In the app

    /// Ticks wait on the phone until the flag is known, so its arrival has to send them.
    func testTheFeatureComingOnStartsASyncOfItsOwn() async throws {
        prefs.killed = true
        let engine = TriggerFakeEngine()
        let container = AppContainer(config: .preview, authState: AuthStateManager(tokenStore: InMemoryTokenStore()),
                                     database: database, ownership: FakeListOwnershipStore(), gotThisPrefs: prefs,
                                     featureFlags: FakeFeatureFlags(["got_this": true]), notifications: gate)
        container.start(syncEngine: engine, network: TriggerFakeNetwork(), sessionStatuses: AsyncStream { _ in })
        container.scenePhaseChanged(.active)
        await listDetailEventually("synced only for coming to the front") { engine.catchUpAccountCount == 2 }
        XCTAssertFalse(prefs.killed)
    }

    private func startApp(as userId: String? = nil, engine: TriggerFakeEngine = TriggerFakeEngine(),
                          network: TriggerFakeNetwork = TriggerFakeNetwork()) -> AppContainer {
        let container = AppContainer(config: .preview, authState: authStateFor(userId), database: database,
                                     ownership: FakeListOwnershipStore(), gotThisPrefs: prefs, notifications: gate)
        container.start(syncEngine: engine, network: network, sessionStatuses: AsyncStream { _ in })
        return container
    }

    /// The app reads the real clock.
    private nonisolated static func eggsDueNow(boughtBy accountId: String? = nil) -> [PurchaseRecord] {
        [22, 15, 8].map {
            TestData.purchase("real-\($0)", accountId: accountId, itemKey: "egg", name: "Eggs",
                              boughtAt: Date.nowMillis() - $0 * GotThisTestTime.day)
        }
    }

    func testTheAppPlansFromWhatASyncBrought() async throws {
        let (engine, network) = (TriggerFakeEngine(), TriggerFakeNetwork())
        let container = startApp(engine: engine, network: network)
        await listDetailEventually("never looked at launch") { gate.withdrawals == 1 }

        engine.onCatchUpAccount = { [database] in try await database?.insert(Self.eggsDueNow()) }
        network.becomeAvailable()

        await listDetailEventually("never planned") { gate.scheduled != nil }
        withExtendedLifetime(container) {}
    }

    func testTheAppFollowsTheSwitch() async throws {
        try await database.insert(Self.eggsDueNow())
        let container = startApp()
        await listDetailEventually("never planned") { gate.scheduled != nil }
        container.gotThis.switches.runningLowEnabled = false
        await listDetailEventually("still planned with the switch off") { gate.scheduled == nil }
        container.gotThis.switches.runningLowEnabled = true
        await listDetailEventually("never planned again") { gate.scheduled != nil }
    }

    func testClearingHistoryInTheAppLeavesNoNotificationBehind() async throws {
        try await database.insert(Self.eggsDueNow())
        let container = startApp()
        await listDetailEventually("never planned") { gate.scheduled != nil }

        _ = await container.gotThis.purchaseHistory.clearPurchaseHistory()

        XCTAssertNil(gate.scheduled)
        XCTAssertEqual(gate.removalsOfShown, 1)
    }

    func testSigningOutOfTheAppLeavesNoNotificationBehind() async throws {
        try await database.insert(Self.eggsDueNow(boughtBy: "u1"))
        let weeksAhead = Set((0...7).map { GotThisDays.isoWeek(Date.nowMillis() + $0 * day, in: .current) })
        prefs.setRunningLowWeeks("u1", weeksAhead.sorted().map { RunningLowWeek(isoWeek: $0, isOurs: true) })
        let container = startApp(as: "u1")
        await listDetailEventually("never planned") { gate.scheduled != nil }

        container.authState.logout()

        await listDetailEventually("still planned after signing out") { gate.scheduled == nil }
        XCTAssertEqual(gate.removalsOfShown, 1)
    }
}
