import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisBackfillTest`.
final class GotThisBackfillTests: XCTestCase {
    private let prefs = FakeGotThisPrefs()
    private let now = GotThisTestTime.now
    private var database: AppDatabase!
    private var backfill: GotThisBackfill!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        backfill = GotThisBackfill(database: database, prefs: prefs, now: { GotThisTestTime.now })
    }

    private func ticked(_ id: String, listId: String, pickedUpAt: Int64? = nil) -> ShoppingItemRecord {
        TestData.itemEntity(id: id, listId: listId, isPickedUp: true, categoryId: "cat-dairy-eggs", updatedAt: 5_000)
            .with { $0.pickedUpAt = pickedUpAt }
    }

    func testItemsAGuestTickedBeforeTheUpdateBecomePurchases() async throws {
        try await database.insert([
            TestData.listEntity(id: "g"), ticked("i1", listId: "g"), ticked("timed", listId: "g", pickedUpAt: 9),
            ticked("gone", listId: "g").with { $0.deletedAt = 7 }, TestData.itemEntity(id: "unticked", listId: "g"),
        ])
        try await backfill.runOnce()
        let (purchases, items) = try await (database.all(PurchaseRecord.self), database.all(ShoppingItemRecord.self))
        let tickId = GotThisIds.tickId(itemId: "i1", tickedAt: 5_000)
        XCTAssertEqual(purchases, [PurchaseRecord(
            id: GotThisIds.guestPurchaseId(tickId: tickId), tickId: tickId, accountId: nil, sourceItemId: "i1",
            name: "Milk", itemKey: "milk", categoryId: "cat-dairy-eggs", boughtAt: 5_000)])
        let times = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.pickedUpAt) })
        XCTAssertEqual(times, ["i1": 5_000, "timed": 9, "gone": nil, "unticked": nil])
        XCTAssertEqual(items.first { $0.id == "i1" }?.updatedAt, 5_000, "not an edit")
        XCTAssertTrue(prefs.backfillDone)
    }

    /// The server turns those into purchases itself.
    func testAccountListsAndDeletedListsAreLeftAlone() async throws {
        try await database.insert([
            TestData.listEntity(id: "a").with { $0.accountId = "u1" }, TestData.listEntity(id: "d").with { $0.deletedAt = 3 },
            ticked("ia", listId: "a"), ticked("id", listId: "d"),
        ])
        try await backfill.runOnce()
        let purchases = try await database.all(PurchaseRecord.self)
        XCTAssertEqual(purchases, [])
    }

    func testItRunsOnlyOnce() async throws {
        try await database.insert([TestData.listEntity(id: "g"), ticked("i1", listId: "g")])
        try await backfill.runOnce()
        try await database.insert([ticked("i2", listId: "g")])
        try await backfill.runOnce()
        let purchases = try await database.all(PurchaseRecord.self)
        XCTAssertEqual(purchases.map(\.sourceItemId), ["i1"])
    }

    func testNewMatchingRulesRebuildTheKeysAndForgetWhatWasLearned() async throws {
        prefs.keyVersion = ItemKey.version - 1
        try await database.insert([
            TestData.purchase("p1", accountId: nil, itemKey: "stale", name: "2 Organic Bananas"),
            TestData.purchase("p2", itemKey: "stale", name: "Milk"),
            ItemMuteRecord(accountId: "u1", itemKey: "stale", ignoredInARow: 2, mutedUntil: 5),
            HintImpressionRecord(itemId: "i1", accountId: "u1", canonicalKey: "stale", shownAt: now, holdout: false),
        ])
        try await backfill.runOnce()
        let (purchases, mutes, impressions) = try await (
            database.all(PurchaseRecord.self), database.all(ItemMuteRecord.self), database.all(HintImpressionRecord.self))
        XCTAssertEqual(purchases.map(\.itemKey).sorted(), ["banana", "milk"])
        XCTAssertEqual(mutes, [])
        XCTAssertEqual(impressions, [])
        XCTAssertEqual(prefs.keyVersion, ItemKey.version)
    }

    func testOnlyOldImpressionsAreForgottenOnAnOrdinaryLaunch() async throws {
        let day = GotThisTestTime.day
        try await database.insert([
            ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 2, mutedUntil: 5),
            HintImpressionRecord(itemId: "old", accountId: "", canonicalKey: "milk", shownAt: now - 31 * day, holdout: false),
            HintImpressionRecord(itemId: "new", accountId: "", canonicalKey: "milk", shownAt: now - 29 * day, holdout: false),
        ])
        try await backfill.runOnce()
        let (mutes, impressions) = try await (database.all(ItemMuteRecord.self), database.all(HintImpressionRecord.self))
        XCTAssertEqual(mutes.count, 1)
        XCTAssertEqual(impressions.map(\.itemId), ["new"])
    }
}
