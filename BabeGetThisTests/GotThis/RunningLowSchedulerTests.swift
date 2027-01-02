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
        try await database.insert([31 - 31, 7, 14, 21].map { dayOfMonth in
            let boughtAt = dayOfMonth == 0 ? GotThisTestTime.millis(2026, 10, 31, 12) : GotThisTestTime.millis(2026, 11, dayOfMonth, 12)
            return TestData.purchase("\(name)-\(dayOfMonth)", accountId: accountId, itemKey: ItemKey.of(name), name: name, boughtAt: boughtAt)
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
        switches = GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags())
        try await setUpScheduler()
        try await buyEverySaturday(as: nil)
        await scheduler.refresh(.allowed)
        XCTAssertNil(gate.scheduled)
        XCTAssertEqual(prefs.runningLowWeeks(""), [])
    }

    private func setUpScheduler() async throws {
        let (owner, session) = (owner, session)
        scheduler = RunningLowScheduler(
            repository: repository, prefs: prefs, switches: switches, notifications: gate, remote: { nil },
            ownerId: { owner.value }, liveSessionUserId: { session.value }, now: clock.read, zone: { GotThisTestTime.utc })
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
        await listDetailEventually("never synced") { engine.catchUpAccountCount == 1 }
        XCTAssertFalse(prefs.killed)
    }

    func testTheAppPlansAfterASyncAndWithdrawsWhenTheSwitchGoesOffOrHistoryIsCleared() async throws {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        func seed() async throws {
            try await database.insert([22, 15, 8].map {
                TestData.purchase("real-\($0)", accountId: nil, itemKey: "egg", name: "Eggs", boughtAt: now - Int64($0) * day)
            })
        }
        try await seed()
        let container = AppContainer(config: .preview, authState: AuthStateManager(tokenStore: InMemoryTokenStore()),
                                     database: database, ownership: FakeListOwnershipStore(), gotThisPrefs: prefs,
                                     notifications: gate)
        container.start(syncEngine: TriggerFakeEngine(), network: TriggerFakeNetwork(), sessionStatuses: AsyncStream { _ in })
        container.scenePhaseChanged(.active)
        await listDetailEventually("never planned") { gate.scheduled != nil }

        container.gotThisSwitches.runningLowEnabled = false
        await listDetailEventually("still planned with the switch off") { gate.scheduled == nil }
        container.gotThisSwitches.runningLowEnabled = true
        await listDetailEventually("never planned again") { gate.scheduled != nil }

        _ = await container.purchaseHistory.clearPurchaseHistory()
        await listDetailEventually("still planned after a clear") { gate.scheduled == nil }
    }
}

final class FakeNotificationGate: NotificationGate, @unchecked Sendable {
    private let lock = NSLock()
    private var _answer = NotificationPermission.allowed
    private var _scheduled: RunningLowPlan?
    private var _requests = 0
    private var _grants = true

    var answer: NotificationPermission {
        get { lock.withLock { _answer } }
        set { lock.withLock { _answer = newValue } }
    }
    /// What the person says when asked.
    var grants: Bool {
        get { lock.withLock { _grants } }
        set { lock.withLock { _grants = newValue } }
    }
    var scheduled: RunningLowPlan? { lock.withLock { _scheduled } }
    var requests: Int { lock.withLock { _requests } }

    func permission() async -> NotificationPermission { answer }

    func requestPermission() async -> Bool {
        lock.withLock {
            _requests += 1
            _answer = _grants ? .allowed : .refused
            return _grants
        }
    }

    func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async throws { lock.withLock { _scheduled = plan } }
    func cancelScheduled() async { lock.withLock { _scheduled = nil } }
}
