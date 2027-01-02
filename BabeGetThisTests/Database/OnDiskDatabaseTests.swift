import XCTest
@testable import BabeGetThis

/// The other tests use an in-memory database; the app ships with this one.
final class OnDiskDatabaseTests: XCTestCase {
    private let fileName = "test-\(UUID().uuidString).sqlite"

    override func tearDown() async throws {
        let folder = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(fileName + suffix))
        }
    }

    func testListsAndItemsAreStillThereWhenTheAppOpensItAgain() async throws {
        let firstLaunch = try AppDatabase.onDisk(fileName: fileName)
        try await firstLaunch.lists.insertListWithItems(
            TestData.listEntity(id: "l1"), items: [TestData.itemEntity(id: "i1", listId: "l1")])

        let nextLaunch = try AppDatabase.onDisk(fileName: fileName)

        let list = try await nextLaunch.lists.list(id: "l1")
        let items = try await nextLaunch.items.itemsByListId("l1")
        let categories = try await nextLaunch.categories.allCategories()
        XCTAssertNotNil(list)
        XCTAssertEqual(items.map(\.id), ["i1"])
        XCTAssertEqual(categories.count, Set(categories.map(\.id)).count, "the defaults are seeded once")
    }

    func testDeletingAListTakesItsItemsAlong() async throws {
        let database = try AppDatabase.onDisk(fileName: fileName)
        try await database.lists.insertListWithItems(
            TestData.listEntity(id: "l1"), items: [TestData.itemEntity(id: "i1", listId: "l1")])

        try await database.lists.deleteList(id: "l1")

        let item = try await database.items.itemRaw(id: "i1")
        XCTAssertNil(item)
    }
}
