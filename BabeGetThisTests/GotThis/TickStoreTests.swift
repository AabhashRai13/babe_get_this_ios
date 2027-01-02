import GRDB
import XCTest
@testable import BabeGetThis

/// Port of Android `TickStoreTest`.
final class TickStoreTests: XCTestCase {
    private let hour = GotThisTestTime.hour
    private let clock = GotThisTestClock()
    private var database: AppDatabase!
    private var store: TickStore!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        store = TickStore(writer: database.writer, now: clock.read)
    }

    private func seed(accountId: String? = "u1", name: String = "Milk", isPickedUp: Bool = false,
                      pickedUpAt: Int64? = nil) async throws {
        try await database.insert([
            TestData.listEntity(id: "list-1").with { $0.accountId = accountId },
            TestData.itemEntity(id: "i1", listId: "list-1", name: name, isPickedUp: isPickedUp,
                                categoryId: "cat-dairy-eggs", updatedAt: 2).with { $0.pickedUpAt = pickedUpAt },
        ])
    }

    private func item() async throws -> ShoppingItemRecord {
        let item = try await database.items.itemRaw(id: "i1")
        return try XCTUnwrap(item)
    }

    private func purchases() async throws -> [PurchaseRecord] { try await database.all(PurchaseRecord.self) }
    private func outbox() async throws -> [TickOutboxRecord] { try await database.all(TickOutboxRecord.self) }

    private func rename(to name: String) async throws {
        var item = try await item()
        item.name = name
        item.categoryId = "cat-snacks"
        try await database.items.updateItem(item)
    }

    // MARK: - Ticking

    func testATickOnAnAccountListWritesTheItemAPurchaseAndAnOutboxRow() async throws {
        try await seed()
        let tickedAt = clock.now
        let tickId = GotThisIds.tickId(itemId: "i1", tickedAt: tickedAt)

        let result = try await store.tick(itemId: "i1")

        XCTAssertEqual(result, TickResult(listId: "list-1", ownerId: "u1", itemKey: "milk", changed: true, recorded: true))
        let item = try await item()
        XCTAssertTrue(item.isPickedUp)
        XCTAssertEqual(item.pickedUpAt, tickedAt)
        XCTAssertEqual(item.updatedAt, tickedAt)
        XCTAssertTrue(item.pendingSync)
        let purchases = try await purchases()
        XCTAssertEqual(purchases, [PurchaseRecord(
            id: GotThisIds.purchaseId(userId: "u1", tickId: tickId), tickId: tickId, accountId: "u1", sourceItemId: "i1",
            name: "Milk", itemKey: "milk", categoryId: "cat-dairy-eggs", boughtAt: tickedAt)])
        let outbox = try await outbox()
        XCTAssertEqual(outbox, [TickOutboxRecord(
            tickId: tickId, accountId: "u1", itemId: "i1", listId: "list-1", tickedAt: tickedAt, name: "Milk",
            categoryId: "cat-dairy-eggs")])
    }

    func testATickOnAGuestListStaysOnThePhone() async throws {
        try await seed(accountId: nil)
        let result = try await store.tick(itemId: "i1")
        XCTAssertEqual(result?.synced, false)
        let item = try await item()
        XCTAssertFalse(item.pendingSync)
        let purchases = try await purchases()
        let tickId = GotThisIds.tickId(itemId: "i1", tickedAt: clock.now)
        XCTAssertEqual(purchases.map(\.id), [GotThisIds.guestPurchaseId(tickId: tickId)])
        XCTAssertNil(purchases.first?.accountId)
        let outbox = try await outbox()
        XCTAssertEqual(outbox, [])
    }

    func testASecondTickWritesNothing() async throws {
        try await seed()
        let tickedAt = clock.now
        _ = try await store.tick(itemId: "i1")
        clock.now += hour
        let result = try await store.tick(itemId: "i1")
        XCTAssertEqual(result, TickResult(listId: "list-1", ownerId: "u1", itemKey: "milk", changed: false, recorded: false))
        let (item, purchases, outbox) = try await (item(), purchases(), outbox())
        XCTAssertEqual(item.pickedUpAt, tickedAt)
        XCTAssertEqual(purchases.count, 1)
        XCTAssertEqual(outbox.map(\.revision), [0])
    }

    func testAnUnknownItemReturnsNilAndWritesNothing() async throws {
        let ticked = try await store.tick(itemId: "ghost")
        let unticked = try await store.untick(itemId: "ghost")
        XCTAssertNil(ticked)
        XCTAssertNil(unticked)
        let purchases = try await purchases()
        XCTAssertEqual(purchases, [])
    }

    func testAFailureHalfWayLeavesTheItemUnticked() async throws {
        try await seed()
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER full_disk BEFORE INSERT ON tick_outbox BEGIN SELECT RAISE(ABORT, 'disk full'); END
                """)
        }
        do {
            _ = try await store.tick(itemId: "i1")
            XCTFail("expected the tick to fail")
        } catch is DatabaseError {}
        let (item, purchases) = try await (item(), purchases())
        XCTAssertFalse(item.isPickedUp)
        XCTAssertNil(item.pickedUpAt)
        XCTAssertEqual(purchases, [])
    }

    // MARK: - Unticking

    func testAnUntickWithinTwoHoursUndoesThePurchase() async throws {
        try await seed()
        let tickedAt = clock.now
        _ = try await store.tick(itemId: "i1")
        clock.now += hour
        let result = try await store.untick(itemId: "i1")
        XCTAssertEqual(result, TickResult(listId: "list-1", ownerId: "u1", itemKey: "milk", changed: true, recorded: false))
        let (item, purchases, outbox) = try await (item(), purchases(), outbox())
        XCTAssertFalse(item.isPickedUp)
        XCTAssertEqual(item.pickedUpAt, tickedAt, "the tick time is never cleared")
        XCTAssertEqual(purchases.map(\.deletedAt), [clock.now])
        XCTAssertEqual(outbox.map(\.undoneAt), [clock.now])
        XCTAssertEqual(outbox.map(\.revision), [1])
    }

    func testATickUndoneAtOnceLeavesNoLivePurchase() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        _ = try await store.untick(itemId: "i1")
        let live = try await database.writer.read { db in try PurchaseDao.live(db, accountId: "u1") }
        XCTAssertEqual(live, [])
        let outbox = try await outbox()
        XCTAssertEqual(outbox.map(\.undoneAt), [clock.now])
    }

    func testUndoingATickAlreadySentQueuesItAgainAsItWasTicked() async throws {
        try await seed()
        let tickedAt = clock.now
        _ = try await store.tick(itemId: "i1")
        try await database.writer.write { db in _ = try TickOutboxRecord.deleteAll(db) }
        try await rename(to: "Oat milk")
        clock.now += hour
        _ = try await store.untick(itemId: "i1")
        let outbox = try await outbox()
        XCTAssertEqual(outbox, [TickOutboxRecord(
            tickId: GotThisIds.tickId(itemId: "i1", tickedAt: tickedAt), accountId: "u1", itemId: "i1", listId: "list-1",
            tickedAt: tickedAt, name: "Milk", categoryId: "cat-dairy-eggs", undoneAt: clock.now)])
    }

    func testUndoingAPartnersTickUsesTheItemAsItIsNow() async throws {
        let tickedAt = clock.now - hour
        try await seed(isPickedUp: true, pickedUpAt: tickedAt)
        _ = try await store.untick(itemId: "i1")
        let (outbox, purchases) = try await (outbox(), purchases())
        XCTAssertEqual(outbox.map(\.name), ["Milk"])
        XCTAssertEqual(outbox.map(\.tickedAt), [tickedAt])
        XCTAssertEqual(outbox.map(\.undoneAt), [clock.now])
        XCTAssertEqual(purchases, [])
    }

    func testAGuestsUndoDeletesThePurchase() async throws {
        try await seed(accountId: nil)
        _ = try await store.tick(itemId: "i1")
        clock.now += hour
        _ = try await store.untick(itemId: "i1")
        let (purchases, outbox) = try await (purchases(), outbox())
        XCTAssertEqual(purchases, [])
        XCTAssertEqual(outbox, [])
    }

    func testAnUntickAfterTwoHoursKeepsThePurchase() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        clock.now += 2 * hour
        _ = try await store.untick(itemId: "i1")
        let (item, purchases, outbox) = try await (item(), purchases(), outbox())
        XCTAssertFalse(item.isPickedUp)
        XCTAssertEqual(purchases.map(\.deletedAt), [nil])
        XCTAssertEqual(outbox.map(\.undoneAt), [nil])
    }

    func testATickTimeInTheFutureIsNotUndone() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        clock.now -= hour
        _ = try await store.untick(itemId: "i1")
        let purchases = try await purchases()
        XCTAssertEqual(purchases.map(\.deletedAt), [nil])
    }

    func testUntickingAnItemTickedBeforeTheUpdateKeepsItsHistory() async throws {
        try await seed(isPickedUp: true)
        _ = try await store.untick(itemId: "i1")
        let (item, outbox) = try await (item(), outbox())
        XCTAssertFalse(item.isPickedUp)
        XCTAssertNil(item.pickedUpAt)
        XCTAssertEqual(outbox, [])
    }

    func testASecondUntickWritesNothing() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        clock.now += hour
        let undoneAt = clock.now
        _ = try await store.untick(itemId: "i1")
        clock.now += hour / 2
        let result = try await store.untick(itemId: "i1")
        XCTAssertEqual(result?.changed, false)
        let (item, purchases, outbox) = try await (item(), purchases(), outbox())
        XCTAssertEqual(item.updatedAt, undoneAt)
        XCTAssertEqual(purchases.map(\.deletedAt), [undoneAt])
        XCTAssertEqual(outbox.map(\.revision), [1])
    }

    // MARK: - Over time

    func testALateUntickAndASecondTickAreTwoPurchases() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        clock.now += 3 * hour
        _ = try await store.untick(itemId: "i1")
        clock.now += hour
        _ = try await store.tick(itemId: "i1")
        let (purchases, outbox, item) = try await (purchases(), outbox(), item())
        XCTAssertEqual(purchases.filter { $0.deletedAt == nil }.count, 2)
        XCTAssertEqual(outbox.count, 2)
        XCTAssertEqual(item.pickedUpAt, clock.now)
    }

    func testRenamingAfterTheTickKeepsTheNameItWasBoughtUnder() async throws {
        try await seed()
        _ = try await store.tick(itemId: "i1")
        try await rename(to: "Oat milk")
        clock.now += hour
        _ = try await store.untick(itemId: "i1")
        let (purchases, outbox) = try await (purchases(), outbox())
        XCTAssertEqual(purchases.map(\.name), ["Milk"])
        XCTAssertEqual(outbox.map(\.name), ["Milk"])
    }

    func testLongNamesAreCutToWhatTheServerTakes() async throws {
        try await seed(name: String(repeating: "👨‍👩‍👧", count: 600))
        _ = try await store.tick(itemId: "i1")
        let (purchases, outbox) = try await (purchases(), outbox())
        XCTAssertEqual(purchases.map(\.name.unicodeScalars.count), [500])
        XCTAssertEqual(outbox.map(\.name.unicodeScalars.count), [500])
    }
}
