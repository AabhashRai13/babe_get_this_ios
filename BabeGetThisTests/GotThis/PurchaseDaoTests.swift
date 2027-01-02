import GRDB
import XCTest
@testable import BabeGetThis

/// Port of Android `PurchaseDaoTest`, minus the follow-ups (IOS-7).
final class PurchaseDaoTests: XCTestCase {
    private var queue: DatabaseQueue!

    override func setUpWithError() throws {
        queue = try DatabaseQueue()
        _ = try AppDatabase(queue)
    }

    private func insert(_ records: any PersistableRecord...) throws {
        try queue.write { db in for record in records { try record.insert(db) } }
    }

    private func allPurchaseIds() throws -> [String] {
        try queue.read { db in try PurchaseRecord.fetchAll(db).map(\.id).sorted() }
    }

    // MARK: - Purchases

    func testLiveReadsSkipTombstonesAndOtherOwners() throws {
        try insert(TestData.purchase("a"), TestData.purchase("b", itemKey: "eggs"),
                   TestData.purchase("c", deletedAt: 5), TestData.purchase("g", accountId: nil))
        try queue.read { db in
            XCTAssertEqual(try PurchaseDao.live(db, accountId: "u1").map(\.id).sorted(), ["a", "b"])
            XCTAssertEqual(try PurchaseDao.live(db, accountId: nil).map(\.id), ["g"])
        }
    }

    func testATickIsFoundTombstonedAndDeletedByItsId() throws {
        try insert(TestData.purchase("a", tickId: "t1"), TestData.purchase("b", tickId: "t2"))
        try queue.write { db in
            try PurchaseDao.tombstone(db, tickId: "t1", now: 77)
            XCTAssertEqual(try PurchaseDao.purchase(db, tickId: "t1")?.deletedAt, 77)
            try PurchaseDao.delete(db, tickId: "t1")
            XCTAssertNil(try PurchaseDao.purchase(db, tickId: "t1"))
            XCTAssertNotNil(try PurchaseDao.purchase(db, tickId: "t2"))
        }
    }

    func testDeleteUpToKeepsLaterRowsAndOtherAccounts() throws {
        try insert(TestData.purchase("old", boughtAt: 100), TestData.purchase("edge", boughtAt: 200),
                   TestData.purchase("new", boughtAt: 300), TestData.purchase("other", accountId: "u2", boughtAt: 100),
                   TestData.purchase("guest", accountId: nil, boughtAt: 100))
        try queue.write { db in try PurchaseDao.delete(db, accountId: "u1", boughtUpTo: 200) }
        XCTAssertEqual(try allPurchaseIds(), ["guest", "new", "other"])
        try queue.write { db in try PurchaseDao.delete(db, accountId: nil, boughtUpTo: 200) }
        XCTAssertEqual(try allPurchaseIds(), ["new", "other"])
    }

    func testPendingUploadsAreListedCountedAndMarked() throws {
        try insert(TestData.purchase("a", boughtAt: 1, pendingUpload: true),
                   TestData.purchase("b", boughtAt: 2, pendingUpload: true),
                   TestData.purchase("c"),
                   TestData.purchase("d", accountId: "u2", pendingUpload: true),
                   TestData.purchase("undone", boughtAt: 3, deletedAt: 5, pendingUpload: true))
        try queue.write { db in
            XCTAssertEqual(try PurchaseDao.countPendingUploads(db, accountId: "u1"), 2)
            XCTAssertEqual(try PurchaseDao.pendingUploads(db, accountId: "u1", limit: 1).map(\.id), ["a"])
            try PurchaseDao.markUploaded(db, ids: ["a"])
            XCTAssertEqual(try PurchaseDao.pendingUploads(db, accountId: "u1", limit: 10).map(\.id), ["b"])
            try PurchaseDao.markPendingUpload(db, tickIds: ["t-c"])
            XCTAssertEqual(try PurchaseDao.countPendingUploads(db, accountId: "u1"), 2)
        }
    }

    // MARK: - Outbox

    func testAnOutboxBatchStartsAfterTheGivenRow() throws {
        try insert(TestData.outbox("b", tickedAt: 1), TestData.outbox("a", tickedAt: 2), TestData.outbox("c", tickedAt: 2),
                   TestData.outbox("d", tickedAt: 3), TestData.outbox("other", accountId: "u2"))
        try queue.read { db in
            let first = try PurchaseDao.outboxBatch(db, accountId: "u1", after: nil, limit: 2)
            XCTAssertEqual(first.map(\.tickId), ["b", "a"])
            XCTAssertEqual(try PurchaseDao.outboxBatch(db, accountId: "u1", after: first.last, limit: 9).map(\.tickId), ["c", "d"])
            XCTAssertEqual(try PurchaseDao.countOutbox(db, accountId: "u1"), 4)
        }
    }

    func testAnOutboxRowChangedSinceItWasReadStays() throws {
        try insert(TestData.outbox("t1", revision: 3))
        try queue.write { db in
            XCTAssertFalse(try PurchaseDao.deleteOutbox(db, tickId: "t1", ifRevision: 2))
            XCTAssertNotNil(try PurchaseDao.outbox(db, tickId: "t1"))
            XCTAssertTrue(try PurchaseDao.deleteOutbox(db, tickId: "t1", ifRevision: 3))
            XCTAssertNil(try PurchaseDao.outbox(db, tickId: "t1"))
        }
    }

    func testOutboxRowsAreFoundAndDeletedByList() throws {
        try insert(TestData.outbox("t1", listId: "l1"), TestData.outbox("t2", listId: "l2"))
        try queue.write { db in
            XCTAssertEqual(try PurchaseDao.outbox(db, listIds: ["l1"]).map(\.tickId), ["t1"])
            try PurchaseDao.deleteOutbox(db, listIds: ["l1"])
            XCTAssertEqual(try TickOutboxRecord.fetchAll(db).map(\.tickId), ["t2"])
        }
    }

    func testMoreIdsThanOneStatementTakesAreAllFound() throws {
        let ids = (0..<2_000).map { "t\($0)" }
        try queue.write { db in
            for id in ids { try TestData.outbox(id, undoneAt: 5).insert(db) }
            XCTAssertEqual(try PurchaseDao.undoneOutboxTickIds(db, among: ids).count, 2_000)
        }
    }

    // MARK: - What the phone learned

    func testMutesArePerAccountAndReplaced() throws {
        try queue.write { db in
            try ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 1).upsert(db)
            try ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 2, mutedUntil: 99).upsert(db)
            try ItemMuteRecord(accountId: "u2", itemKey: "milk", ignoredInARow: 1).upsert(db)
            XCTAssertEqual(try GotThisStateDao.mutes(db, accountId: "u1"),
                           [ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 2, mutedUntil: 99)])
        }
    }

    func testAnImpressionIsInsertedOnce() throws {
        let row = HintImpressionRecord(itemId: "i1", accountId: "u1", canonicalKey: "milk", shownAt: 10, holdout: false)
        try queue.write { db in
            XCTAssertTrue(try GotThisStateDao.insertIfAbsent(db, row))
            var later = row
            later.shownAt = 20
            XCTAssertFalse(try GotThisStateDao.insertIfAbsent(db, later))
            XCTAssertEqual(try HintImpressionRecord.fetchOne(db, key: "i1")?.shownAt, 10)
        }
    }

    func testOldImpressionsArePruned() throws {
        try insert(HintImpressionRecord(itemId: "old", accountId: "u1", canonicalKey: "milk", shownAt: 10, holdout: false),
                   HintImpressionRecord(itemId: "new", accountId: "u1", canonicalKey: "milk", shownAt: 100, holdout: false))
        try queue.write { db in
            try GotThisStateDao.pruneImpressions(db, olderThan: 50)
            XCTAssertEqual(try HintImpressionRecord.fetchAll(db).map(\.itemId), ["new"])
        }
    }

    func testTheGuestsStateMovesIntoTheAccount() throws {
        try insert(ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 1),
                   ItemMuteRecord(accountId: "", itemKey: "eggs", ignoredInARow: 1),
                   ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 2),
                   HintImpressionRecord(itemId: "i1", accountId: "", canonicalKey: "milk", shownAt: 10, holdout: false))
        try queue.write { db in
            try GotThisStateDao.moveGuestState(db, to: "u1")
            XCTAssertEqual(try GotThisStateDao.mutes(db, accountId: ""), [])
            let mutes = try GotThisStateDao.mutes(db, accountId: "u1")
            XCTAssertEqual(mutes.first { $0.itemKey == "milk" }?.ignoredInARow, 2, "the account's own row wins")
            XCTAssertEqual(mutes.count, 2)
            XCTAssertEqual(try HintImpressionRecord.fetchOne(db, key: "i1")?.accountId, "u1")
        }
    }

    func testClearStateEmptiesOneAccountOnly() throws {
        try insert(ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 1),
                   ItemMuteRecord(accountId: "u2", itemKey: "milk", ignoredInARow: 1),
                   HintImpressionRecord(itemId: "i1", accountId: "u1", canonicalKey: "milk", shownAt: 10, holdout: false))
        try queue.write { db in
            try GotThisStateDao.clear(db, accountId: "u1")
            XCTAssertEqual(try ItemMuteRecord.fetchAll(db).map(\.accountId), ["u2"])
            XCTAssertEqual(try HintImpressionRecord.fetchCount(db), 0)
        }
    }

    // MARK: - Items

    func testAnUntickKeepsTheTickTime() throws {
        try insert(TestData.listEntity(id: "l1"), TestData.itemEntity(id: "i1", listId: "l1"))
        try queue.write { db in
            try ShoppingItemDao.setPickedUp(db, itemId: "i1", isPickedUp: true, pickedUpAt: 500, updatedAt: 600, pendingSync: true)
            try ShoppingItemDao.setPickedUp(db, itemId: "i1", isPickedUp: false, pickedUpAt: 500, updatedAt: 700, pendingSync: true)
            let item = try XCTUnwrap(ShoppingItemRecord.fetchOne(db, key: "i1"))
            XCTAssertFalse(item.isPickedUp)
            XCTAssertEqual(item.pickedUpAt, 500)
            XCTAssertEqual(item.updatedAt, 700)
        }
    }

    func testUncheckedNamesSkipsTickedDeletedAndOtherOwnersItems() throws {
        try insert(TestData.listEntity(id: "guest"),
                   TestData.listEntity(id: "mine").with { $0.accountId = "u1" },
                   TestData.listEntity(id: "theirs").with { $0.accountId = "u2" },
                   TestData.listEntity(id: "gone").with { $0.accountId = "u1"; $0.deletedAt = 5 },
                   TestData.itemEntity(id: "a", listId: "mine", name: "Milk"),
                   TestData.itemEntity(id: "b", listId: "mine", name: "Eggs", isPickedUp: true),
                   TestData.itemEntity(id: "c", listId: "mine", name: "Bread").with { $0.deletedAt = 5 },
                   TestData.itemEntity(id: "d", listId: "theirs", name: "Tea"),
                   TestData.itemEntity(id: "e", listId: "gone", name: "Rice"),
                   TestData.itemEntity(id: "f", listId: "guest", name: "Jam"))
        try queue.read { db in
            XCTAssertEqual(try ShoppingItemDao.untickedNames(db, accountId: "u1"), ["Milk"])
            XCTAssertEqual(try ShoppingItemDao.untickedNames(db, accountId: nil), ["Jam"])
        }
    }
}
