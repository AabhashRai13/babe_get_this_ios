import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisTrackerTest`.
@MainActor
final class HintTrackerTests: XCTestCase {
    private let day = GotThisTestTime.day
    private let clock = GotThisTestClock()
    private let analytics = RecordingAnalytics()
    private let prefs = FakeGotThisPrefs()
    private let crashes = RecordingCrashReporter()
    private let regular = "22222222-2222-2222-2222-222222222222"
    private let heldOut = "11111111-1111-1111-1111-111111111111"
    private var database: AppDatabase!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        prefs.holdoutOn = true
    }

    private var tracker: HintTracker {
        HintTracker(
            writer: database.writer, analytics: analytics, switches: GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags()),
            prefs: prefs, safeCall: SafeCall(reporter: ErrorReporter(crashReporter: crashes)), now: clock.read,
            zone: { GotThisTestTime.utc })
    }

    private func hint(_ itemId: String, key: String = "milk", daysAgo: Int = 2, source: HintSource = .regular) -> BoughtHint {
        BoughtHint(itemId: itemId, daysAgo: daysAgo, source: source, canonicalKey: key)
    }

    private func showedHint(_ itemId: String, account: String? = nil, key: String = "milk", holdout: Bool = false) async throws {
        try await database.insert([HintImpressionRecord(
            itemId: itemId, accountId: account ?? regular, canonicalKey: key, shownAt: clock.now, holdout: holdout)])
    }

    private func buy(_ account: String?, _ name: String = "milk", daysAgo: Int...) async throws {
        try await database.insert(daysAgo.map {
            TestData.purchase("\(name)-\($0)", accountId: account, itemKey: name, name: name, boughtAt: clock.now - Int64($0) * day)
        })
    }

    private func tick(_ owner: String?, key: String = "milk", recorded: Bool = true) -> TickResult {
        TickResult(listId: "list-1", ownerId: owner, itemKey: key, changed: recorded, recorded: recorded)
    }

    private func impressions() async throws -> [HintImpressionRecord] { try await database.all(HintImpressionRecord.self) }
    private func mutes() async throws -> [ItemMuteRecord] { try await database.all(ItemMuteRecord.self) }

    // MARK: - Hints shown

    func testAHintIsReportedOnceHoweverOftenTheListRedraws() async throws {
        await tracker.hintsPresent([hint("i1")], ownerId: regular)
        await tracker.hintsPresent([hint("i1"), hint("i2", key: "egg", daysAgo: 5, source: .category)], ownerId: regular)
        XCTAssertEqual(analytics.events, [.gotThisHintShown(source: .regular, daysAgo: 2, holdout: false),
                                          .gotThisHintShown(source: .category, daysAgo: 5, holdout: false)])
        let rows = try await impressions()
        XCTAssertEqual(rows.map(\.itemId), ["i1", "i2"])
    }

    func testAHintKeptFromTheHoldoutIsReportedAsSuch() async throws {
        await tracker.hintsPresent([hint("i1")], ownerId: heldOut)
        XCTAssertEqual(analytics.events, [.gotThisHintShown(source: .regular, daysAgo: 2, holdout: true)])
    }

    func testAGuestsHintsAreKeptUnderTheGuest() async throws {
        await tracker.hintsPresent([hint("i1")], ownerId: nil)
        let rows = try await impressions()
        XCTAssertEqual(rows.map(\.accountId), [""])
    }

    func testSwitchedOffNothingIsReported() async throws {
        prefs.hintsEnabled = false
        await tracker.hintsPresent([hint("i1")], ownerId: regular)
        await tracker.hintsPresent([hint("i1")], ownerId: heldOut)
        prefs.hintsEnabled = true
        prefs.killed = true
        await tracker.hintsPresent([hint("i1")], ownerId: regular)
        XCTAssertEqual(analytics.events, [])
        let rows = try await impressions()
        XCTAssertEqual(rows, [])
    }

    // MARK: - What became of them

    func testTwoHintsIgnoredInARowMuteTheItemForSixtyDays() async throws {
        for item in ["i1", "i2"] {
            try await showedHint(item)
            await tracker.itemTicked(item, nil)
        }
        XCTAssertEqual(analytics.events, [.gotThisHintOutcome(.ticked, holdout: false), .gotThisHintOutcome(.ticked, holdout: false)])
        let (left, mutes) = try await (impressions(), mutes())
        XCTAssertEqual(left, [])
        XCTAssertEqual(mutes, [ItemMuteRecord(accountId: regular, itemKey: "milk", ignoredInARow: 0, mutedUntil: clock.now + 60 * day)])
    }

    func testRemovingTheItemMeansTheHintWasUseful() async throws {
        try await database.insert([ItemMuteRecord(accountId: regular, itemKey: "milk", ignoredInARow: 1)])
        try await showedHint("i1")
        await tracker.itemDeleted("i1")
        XCTAssertEqual(analytics.events, [.gotThisHintOutcome(.removed, holdout: false)])
        let mutes = try await mutes()
        XCTAssertEqual(mutes.map(\.ignoredInARow), [0])
    }

    func testRemovingAnItemNeverIgnoredLeavesNoMuteBehind() async throws {
        try await showedHint("i1")
        await tracker.itemDeleted("i1")
        let mutes = try await mutes()
        XCTAssertEqual(mutes, [])
    }

    func testMutingAHintKeepsItAwayForSixtyDays() async throws {
        try await showedHint("i1")
        await tracker.hintMuted(hint("i1"), ownerId: regular)
        XCTAssertEqual(analytics.events, [.gotThisHintOutcome(.muted, holdout: false)])
        let mutes = try await mutes()
        XCTAssertEqual(mutes, [ItemMuteRecord(accountId: regular, itemKey: "milk", ignoredInARow: 0, mutedUntil: clock.now + 60 * day)])
    }

    /// A hint can be on screen without having been counted, such as when the flag arrived with the list open.
    func testMutingAHintThatWasNeverCountedStillKeepsItAway() async throws {
        await tracker.hintMuted(hint("i1"), ownerId: nil)
        let mutes = try await mutes()
        XCTAssertEqual(mutes, [ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 0, mutedUntil: clock.now + 60 * day)])
    }

    func testAnItemWithoutAHintReportsNothing() async throws {
        await tracker.itemTicked("i1", nil)
        await tracker.itemDeleted("i1")
        XCTAssertEqual(analytics.events, [])
        let mutes = try await mutes()
        XCTAssertEqual(mutes, [])
    }

    // MARK: - Predictions

    func testEachRepeatPurchaseGradesTheForecastBeforeIt() async throws {
        try await buy(regular, daysAgo: 31, 24, 17, 10, 0)
        try await buy(nil, "tea", daysAgo: 28, 21, 14, 7, 0)
        await tracker.itemTicked("i1", tick(regular))
        await tracker.itemTicked("i2", tick(nil, key: "tea"))
        XCTAssertEqual(analytics.events, [.gotThisPredictionScored(errorDays: 3), .gotThisPredictionScored(errorDays: 0)])
    }

    func testATickThatRecordedNothingIsNotGraded() async throws {
        try await buy(regular, daysAgo: 28, 21, 14, 7, 0)
        await tracker.itemTicked("i1", tick(regular, recorded: false))
        await tracker.itemTicked("i1", tick(regular, key: "bread"))
        XCTAssertEqual(analytics.events, [])
    }

    // MARK: - Usuals

    func testUsualsAreReportedOnceADay() async {
        await tracker.usualsPresent(count: 3, ownerId: regular)
        await tracker.usualsPresent(count: 4, ownerId: regular)
        clock.now += day
        await tracker.usualsPresent(count: 2, ownerId: heldOut)
        XCTAssertEqual(analytics.events, [.gotThisUsualsShown(count: 3, holdout: false), .gotThisUsualsShown(count: 2, holdout: true)])
    }

    func testUsualsSwitchedOffAreNotReported() async {
        prefs.runningLowEnabled = false
        await tracker.usualsPresent(count: 3, ownerId: regular)
        await tracker.usualsPresent(count: 3, ownerId: heldOut)
        XCTAssertEqual(analytics.events, [])
        XCTAssertEqual(prefs.lastUsualsShownDay, 0)
    }

    // MARK: - Failures

    /// Telemetry must never break ticking or deleting.
    func testADatabaseFailureIsReportedAndGoesNoFurther() async throws {
        try await database.writer.write { db in try db.execute(sql: "DROP TABLE hint_impressions") }
        await tracker.hintsPresent([hint("i1")], ownerId: regular)
        await tracker.itemTicked("i1", nil)
        await tracker.itemDeleted("i1")
        await tracker.hintMuted(hint("i1"), ownerId: regular)
        XCTAssertEqual(crashes.nonFatals.count, 4)
        XCTAssertEqual(analytics.events, [])
    }
}
