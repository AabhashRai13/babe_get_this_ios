import GRDB
import XCTest
@testable import BabeGetThis

/// Updating an app that already has lists on the phone.
final class GotThisMigrationTests: XCTestCase {
    private func databaseFromBeforeGotThis() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v1")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO shopping_lists (id, name, createdAt, updatedAt) VALUES ('l1', 'Groceries', 1, 2)")
            try db.execute(sql: """
                INSERT INTO shopping_items (id, listId, name, quantity, isPickedUp, createdAt, updatedAt)
                VALUES ('i1', 'l1', 'Milk', '1', 1, 1, 2)
                """)
        }
        return queue
    }

    func testTheUpdateKeepsListsAndItems() async throws {
        let database = try AppDatabase(databaseFromBeforeGotThis())
        let list = try await database.lists.list(id: "l1")
        let items = try await database.items.itemsByListId("l1")
        XCTAssertEqual(list?.name, "Groceries")
        XCTAssertEqual(items.map(\.name), ["Milk"])
    }

    func testAnItemTickedBeforeTheUpdateHasNoTickTime() async throws {
        let database = try AppDatabase(databaseFromBeforeGotThis())
        let item = try await database.items.itemRaw(id: "i1")
        XCTAssertEqual(item?.isPickedUp, true)
        XCTAssertNotNil(item)
        XCTAssertNil(item?.pickedUpAt)
    }

    func testHistoryOutlivesItsItem() async throws {
        let database = try AppDatabase(databaseFromBeforeGotThis())
        var purchase = TestData.purchase("p1")
        purchase.sourceItemId = "i1"
        try await database.insert([purchase])
        try await database.lists.deleteList(id: "l1")
        let purchases = try await database.all(PurchaseRecord.self)
        XCTAssertEqual(purchases.map(\.id), ["p1"])
    }
}
