import GRDB
import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisSyncPullTest`.
final class GotThisSyncPullTests: XCTestCase {
    private let t09 = "2026-11-01T09:00:00Z"
    private let t10 = "2026-11-01T10:00:00Z"
    private let t11 = "2026-11-01T11:00:00Z"
    private let t12 = "2026-11-01T12:00:00Z"
    private let point = "purchases:u1"
    private let remote = FakeGotThisRemote()
    private let prefs = FakeGotThisPrefs()
    private let syncPoints = FakeSyncPointStore()
    private var database: AppDatabase!
    private var sync: GotThisSync!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        sync = .forTests(database: database, remote: remote, prefs: prefs, syncPoints: syncPoints)
    }

    private func row(_ tickId: String, boughtAt: String, updatedAt: String? = nil, name: String = "Whole Milk",
                     deletedAt: String? = nil) -> PurchaseRow {
        PurchaseRow(id: "p-\(tickId)", tickId: tickId, sourceItemId: "item-\(tickId)", name: name,
                    categoryId: "cat-dairy-eggs", boughtAt: boughtAt, updatedAt: updatedAt ?? boughtAt, deletedAt: deletedAt)
    }

    private func local(_ tickId: String, boughtAt: String, accountId: String? = "u1", deletedAt: Int64? = nil) throws -> PurchaseRecord {
        TestData.purchase("p-\(tickId)", accountId: accountId, boughtAt: try boughtAt.isoToMillis(), tickId: tickId, deletedAt: deletedAt)
    }

    private func seedState() async throws {
        try await database.insert([
            ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 2, mutedUntil: 5),
            ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 2, mutedUntil: 5),
            HintImpressionRecord(itemId: "i1", accountId: "u1", canonicalKey: "milk", shownAt: 1, holdout: false),
        ])
    }

    private func liveTicks() async throws -> [String] {
        try await database.writer.read { db in try PurchaseDao.live(db, accountId: "u1").map(\.tickId).sorted() }
    }

    private func lagged(_ iso: String) throws -> String {
        (try iso.isoToMillis() - GotThisRules.pullLagMillis).millisToIso()
    }

    // MARK: - Rows

    func testRowsLandWithAKeyMadeHereAndThePointTrailsTheNewest() async throws {
        remote.purchaseRows = [row("t1", boughtAt: t10), row("t2", boughtAt: t11, updatedAt: t12, name: "2 Organic Bananas")]
        try await sync.pull(userId: "u1")
        let bananas = try await database.writer.read { db in try PurchaseDao.purchase(db, tickId: "t2") }
        XCTAssertEqual(bananas, PurchaseRecord(
            id: "p-t2", tickId: "t2", accountId: "u1", sourceItemId: "item-t2", name: "2 Organic Bananas",
            itemKey: "banana", categoryId: "cat-dairy-eggs", boughtAt: try t11.isoToMillis()))
        let live = try await liveTicks()
        XCTAssertEqual(live, ["t1", "t2"])
        XCTAssertEqual(syncPoints.get(listId: point), try lagged(t12))
        XCTAssertEqual(remote.fetchedSince, [nil])
    }

    func testThePointNeverMovesBack() async throws {
        syncPoints.set(listId: point, iso: t12)
        remote.purchaseRows = [row("t1", boughtAt: t12, updatedAt: "2026-11-01T12:01:00Z")]
        try await sync.pull(userId: "u1")
        XCTAssertEqual(syncPoints.get(listId: point), t12)
    }

    func testNoRowsAndAnotherAccountsPointChangeNothing() async throws {
        syncPoints.set(listId: point, iso: t09)
        syncPoints.set(listId: "purchases:u2", iso: t12)
        try await sync.pull(userId: "u1")
        XCTAssertEqual(remote.fetchedSince, [t09])
        XCTAssertEqual(syncPoints.get(listId: point), t09)
    }

    func testAPullWhileTheFeatureIsOffFetchesNothing() async throws {
        prefs.killed = true
        try await sync.pull(userId: "u1")
        XCTAssertEqual(remote.calls, [])
    }

    func testAFailedFetchMovesNothing() async throws {
        syncPoints.set(listId: point, iso: t09)
        remote.onFetch = { throw FakeRemoteFailure() }
        do {
            try await sync.pull(userId: "u1")
            XCTFail("expected a failure")
        } catch is FakeRemoteFailure {}
        XCTAssertEqual(syncPoints.get(listId: point), t09)
    }

    func testAnUndoneRowReplacesALiveOne() async throws {
        try await database.insert([local("t1", boughtAt: t10)])
        remote.purchaseRows = [row("t1", boughtAt: t10, updatedAt: t11, deletedAt: t11)]
        try await sync.pull(userId: "u1")
        let live = try await liveTicks()
        XCTAssertEqual(live, [])
    }

    func testALiveRowDoesNotUndoAnUndoStillWaitingToBeSent() async throws {
        try await database.insert([local("t1", boughtAt: t10, deletedAt: try t11.isoToMillis()),
                                   TestData.outbox("t1", undoneAt: 5), TestData.outbox("t2")])
        remote.purchaseRows = [row("t1", boughtAt: t10, updatedAt: t12), row("t2", boughtAt: t10, updatedAt: t12)]
        try await sync.pull(userId: "u1")
        let live = try await liveTicks()
        XCTAssertEqual(live, ["t2"])
    }

    func testALongHistoryIsPulledWhole() async throws {
        remote.purchaseRows = (0..<5_000).map { row("t\($0)", boughtAt: t10) }
        try await sync.pull(userId: "u1")
        let live = try await liveTicks()
        XCTAssertEqual(live.count, 5_000)
    }

    // MARK: - Cleared history stays cleared

    func testANewerResetDeletesUpToItAndForgetsWhatWasLearned() async throws {
        try await database.insert([local("old", boughtAt: t09), local("edge", boughtAt: t10), local("late", boughtAt: t12),
                                   TestData.outbox("o1")])
        try await seedState()
        syncPoints.set(listId: point, iso: t09)
        remote.resetAt = t10
        try await sync.pull(userId: "u1")
        let (live, outbox, mutes, impressions) = try await (
            liveTicks(), database.all(TickOutboxRecord.self), database.all(ItemMuteRecord.self),
            database.all(HintImpressionRecord.self))
        XCTAssertEqual(live, ["late"])
        XCTAssertEqual(outbox.map(\.tickId), ["o1"], "other people on the list are still owed it")
        XCTAssertEqual(mutes.map(\.accountId), [""])
        XCTAssertEqual(impressions, [])
        XCTAssertEqual(prefs.lastAppliedReset("u1"), try t10.isoToMillis())
        XCTAssertEqual(remote.fetchedSince, [nil], "the pull starts over")
    }

    func testAnOlderOrEqualResetChangesNothing() async throws {
        prefs.setLastAppliedReset("u1", try t10.isoToMillis())
        try await database.insert([local("t1", boughtAt: t09), local("t2", boughtAt: t11)])
        syncPoints.set(listId: point, iso: t09)
        for reset in [t10, t09] {
            remote.resetAt = reset
            try await sync.pull(userId: "u1")
        }
        let live = try await liveTicks()
        XCTAssertEqual(live, ["t1", "t2"])
        XCTAssertEqual(remote.fetchedSince, [t09, t09])
    }

    func testAClearTheServerHasNotHeardOfKeepsOlderPurchasesOut() async throws {
        prefs.setPendingClear("u1", try t10.isoToMillis())
        remote.purchaseRows = [row("t09", boughtAt: t09), row("t11", boughtAt: t11)]
        try await sync.pull(userId: "u1")
        let live = try await liveTicks()
        XCTAssertEqual(live, ["t11"])
        XCTAssertEqual(syncPoints.get(listId: point), try lagged(t11), "discarded rows still count for the point")
    }

    func testAClearPressedWhileAPullIsInFlightWins() async throws {
        let pressed = try t11.isoToMillis()
        remote.purchaseRows = [row("t09", boughtAt: t09), row("t12", boughtAt: t12)]
        remote.onFetch = { [prefs] in prefs.setPendingClear("u1", pressed) }
        try await sync.pull(userId: "u1")
        let live = try await liveTicks()
        XCTAssertEqual(live, ["t12"])
    }

    // MARK: - Sign-in and sign-out

    func testAGuestsPurchasesBecomeTheAccountsAndAreUploaded() async throws {
        try await database.insert([local("t1", boughtAt: t10, accountId: nil),
                                   local("t2", boughtAt: t10, accountId: nil, deletedAt: 5),
                                   ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 2, mutedUntil: 5)])
        try await sync.claimGuestHistory(userId: "u1")
        let (purchases, mutes) = try await (database.all(PurchaseRecord.self), database.all(ItemMuteRecord.self))
        XCTAssertEqual(Set(purchases.map(\.id)), [GotThisIds.purchaseId(userId: "u1", tickId: "t1"),
                                                  GotThisIds.purchaseId(userId: "u1", tickId: "t2")])
        XCTAssertEqual(Set(purchases.map(\.accountId)), ["u1"])
        XCTAssertEqual(purchases.filter(\.pendingUpload).map(\.tickId), ["t1"])
        XCTAssertEqual(mutes.map(\.accountId), ["u1"])
    }

    func testEvictingAnAccountKeepsTheGuestsHistoryAndThePendingClear() async throws {
        try await database.insert([local("t1", boughtAt: t10), local("g1", boughtAt: t10, accountId: nil), TestData.outbox("o1")])
        try await seedState()
        prefs.setPendingClear("u1", 7)
        try await sync.evict()
        let (purchases, outbox, mutes) = try await (
            database.all(PurchaseRecord.self), database.all(TickOutboxRecord.self), database.all(ItemMuteRecord.self))
        XCTAssertEqual(purchases.map(\.tickId), ["g1"])
        XCTAssertEqual(outbox, [])
        XCTAssertEqual(mutes.map(\.accountId), [""])
        XCTAssertEqual(prefs.pendingClear("u1"), 7)
    }
}
