import XCTest
@testable import BabeGetThis

/// The observing and clearing cases of Android's `GotThisRepositoryTest`.
final class GotThisRepositoryTests: XCTestCase {
    private let now = GotThisTestTime.now
    private let prefs = FakeGotThisPrefs()
    private let kicker = CountingSyncKicker()
    private var database: AppDatabase!
    private var repository: GotThisRepository!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        repository = GotThisRepository(
            database: database, prefs: prefs, syncKicker: kicker,
            safeCall: SafeCall(reporter: SilentAppErrorReporter()), now: { GotThisTestTime.now })
    }

    private func seedLists() async throws {
        try await database.insert([
            TestData.listEntity(id: "list-1").with { $0.accountId = "u1" },
            TestData.listEntity(id: "list-2").with { $0.accountId = "u1" },
            TestData.itemEntity(id: "i1", listId: "list-1", name: "Milk"),
            TestData.itemEntity(id: "ticked", listId: "list-1", name: "Tea", isPickedUp: true),
            TestData.itemEntity(id: "i2", listId: "list-2", name: "Eggs"),
        ])
    }

    func testASnapshotHoldsWhatOneListsHintsAndSuggestionsNeed() async throws {
        try await seedLists()
        try await database.insert([
            TestData.purchase("p1"), TestData.purchase("undone", deletedAt: 5),
            TestData.purchase("guest", accountId: nil), ItemMuteRecord(accountId: "u1", itemKey: "egg", ignoredInARow: 0, mutedUntil: now + 1),
            ItemMuteRecord(accountId: "u1", itemKey: "tea", ignoredInARow: 0, mutedUntil: now),
        ])
        var snapshots = repository.snapshots(forList: "list-1").makeAsyncIterator()
        let snapshot = try await XCTUnwrapAsync(await snapshots.next())
        XCTAssertEqual(snapshot.ownerId, "u1")
        XCTAssertEqual(snapshot.unticked, [ListedItem(id: "i1", name: "Milk")])
        XCTAssertEqual(snapshot.untickedNamesOnAllLists.sorted(), ["Eggs", "Milk"])
        XCTAssertEqual(snapshot.purchases, [HistoryPurchase(name: "Milk", itemKey: "milk", categoryId: nil, boughtAt: 1_000)])
        XCTAssertEqual(snapshot.mutedKeys(at: now), ["egg"], "an expired mute no longer counts")
    }

    func testAPurchaseOrAMuteBringsANewSnapshot() async throws {
        try await seedLists()
        var snapshots = repository.snapshots(forList: "list-1").makeAsyncIterator()
        _ = try await snapshots.next()
        try await database.insert([TestData.purchase("p1")])
        let bought = try await snapshots.next()
        XCTAssertEqual(bought?.purchases.count, 1)
        try await database.insert([ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 0, mutedUntil: now + 1)])
        let muted = try await snapshots.next()
        XCTAssertEqual(muted?.mutes.count, 1)
    }

    func testAChangeThatMattersToNeitherBringsNone() async throws {
        try await seedLists()
        var snapshots = repository.snapshots(forList: "list-1").makeAsyncIterator()
        _ = try await snapshots.next()
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE shopping_items SET note = 'the blue one' WHERE id = 'i1'")
        }
        try await database.insert([TestData.purchase("p1")])
        let next = try await snapshots.next()
        XCTAssertEqual(next?.purchases.count, 1, "the note alone brought no snapshot")
    }

    func testAListThatIsGoneHasNoHistoryEvenWhenAGuestHas() async throws {
        try await database.insert([TestData.purchase("g", accountId: nil)])
        var snapshots = repository.snapshots(forList: "none").makeAsyncIterator()
        let snapshot = try await snapshots.next()
        XCTAssertEqual(snapshot, HistorySnapshot())
    }

    func testSigningInMovesTheListToTheAccountsHistory() async throws {
        try await database.insert([TestData.listEntity(id: "list-1"), TestData.purchase("g", accountId: nil)])
        var snapshots = repository.snapshots(forList: "list-1").makeAsyncIterator()
        let guest = try await snapshots.next()
        XCTAssertEqual(guest?.purchases.count, 1)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE shopping_lists SET accountId = 'u1'")
        }
        let account = try await snapshots.next()
        XCTAssertEqual(account?.ownerId, "u1")
        XCTAssertEqual(account?.purchases, [])
    }

    // MARK: - Clearing

    func testClearingAnAccountQueuesTheClearAndKeepsUnsentTicks() async throws {
        try await database.insert([TestData.purchase("p1"), TestData.purchase("g", accountId: nil), TestData.outbox("t"),
                                   ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 1)])
        let result = await repository.clearPurchaseHistory(ownerId: "u1")
        if case .failure(let error) = result { XCTFail("\(error)") }
        let (purchases, outbox, mutes) = try await (
            database.all(PurchaseRecord.self), database.all(TickOutboxRecord.self), database.all(ItemMuteRecord.self))
        XCTAssertEqual(purchases.map(\.id), ["g"])
        XCTAssertEqual(outbox.map(\.tickId), ["t"], "the others on the list are still owed it")
        XCTAssertEqual(mutes, [])
        XCTAssertEqual(prefs.pendingClear("u1"), now)
        XCTAssertEqual(kicker.kicks, 1)
    }

    func testClearingAGuestSendsNothing() async throws {
        try await database.insert([TestData.purchase("p1"), TestData.purchase("g", accountId: nil),
                                   ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 1)])
        _ = await repository.clearPurchaseHistory(ownerId: nil)
        let (purchases, mutes) = try await (database.all(PurchaseRecord.self), database.all(ItemMuteRecord.self))
        XCTAssertEqual(purchases.map(\.id), ["p1"])
        XCTAssertEqual(mutes, [])
        XCTAssertEqual(kicker.kicks, 0)
    }
}

private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }
