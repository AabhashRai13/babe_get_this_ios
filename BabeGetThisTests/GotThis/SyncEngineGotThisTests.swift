import XCTest
@testable import BabeGetThis

/// Where the purchase history joins the list sync: the Got This cases of Android's `SyncEngineTest`,
/// `SyncEngineClaimTest` and `SyncEngineAccountCatchUpTest`.
final class SyncEngineGotThisTests: XCTestCase {
    private let t10 = "2026-08-01T10:00:00Z"
    private let t11 = "2026-08-01T11:00:00Z"
    private let t12 = "2026-08-01T12:00:00Z"
    private let now = GotThisTestTime.now
    private let remote = FakeSharedListRemote()
    private let history = FakeGotThisRemote()
    private let prefs = FakeGotThisPrefs()
    private let syncPoints = FakeSyncPointStore()
    private var db: AppDatabase!
    private var engine: SyncEngine!

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
        engine = .forTests(
            database: db, remote: remote, syncPoints: syncPoints, ownership: FakeListOwnershipStore(),
            currentUserId: { "user-1" }, gotThisRemote: history, prefs: prefs)
    }

    private func seedList(_ id: String = "list-1", accountId: String? = "user-1", onServer: Bool = true,
                          deletedAt: Int64? = nil) async throws {
        try await db.lists.saveList(TestData.listEntity(id: id).with {
            $0.accountId = accountId
            $0.onServer = onServer
            $0.pendingSync = !onServer && accountId != nil
            $0.deletedAt = deletedAt
        })
    }

    private func tickMilk() async throws {
        try await db.insert([TestData.itemEntity(id: "item-1", listId: "list-1")])
        _ = try await TickStore(writer: db.writer, now: { GotThisTestTime.now }).tick(itemId: "item-1")
    }

    private func purchases() async throws -> [PurchaseRecord] { try await db.all(PurchaseRecord.self) }

    private func serverPurchase(_ tickId: String, _ iso: String) -> PurchaseRow {
        PurchaseRow(id: "p-\(tickId)", tickId: tickId, sourceItemId: "i", name: "Milk", categoryId: nil,
                    boughtAt: iso, updatedAt: iso, deletedAt: nil)
    }

    private func assertSuccess<T>(_ result: Result<T, AppError>, line: UInt = #line) {
        if case .failure(let error) = result { XCTFail("expected success, got \(error)", line: line) }
    }

    // MARK: - Push

    /// The server only accepts a tick of an item it has.
    func testATickIsPushedAfterItsItem() async throws {
        try await seedList()
        try await tickMilk()
        let itemsSentFirst = SyncTestFlag()
        history.onRecordTicks = { [remote] in itemsSentFirst.value = !remote.upsertedItems.isEmpty }

        assertSuccess(try await engine.push())

        XCTAssertTrue(itemsSentFirst.value)
        XCTAssertEqual(remote.upsertedItems.map(\.pickedUpAt), [now.millisToIso()])
        XCTAssertEqual(history.recordedBatches.map(\.count), [1])
    }

    func testAnUnsentTickAloneCountsAsUnsynced() async throws {
        try await seedList()
        try await tickMilk()
        history.reply = { TickReply(accepted: [], retry: $0.map(\.id), rejected: []) }
        assertSuccess(try await engine.push())
        let unsynced = try await engine.hasUnsyncedChanges(accountId: "user-1")
        XCTAssertTrue(unsynced)
    }

    func testAListMadeTickedAndDeletedOfflineStillCountsForThePerson() async throws {
        try await seedList(onServer: false)
        try await tickMilk()
        try await db.lists.softDeleteList(id: "list-1", now: 9)
        assertSuccess(try await engine.push())
        XCTAssertEqual(history.calls, ["uploadOwnPurchases"])
        XCTAssertEqual(history.uploadedBatches.map(\.count), [1])
        XCTAssertEqual(remote.insertedLists, [])
    }

    func testAHistoryFailureStillSyncsTheLists() async throws {
        try await seedList()
        try await tickMilk()
        history.onRecordTicks = { throw FakeRemoteFailure() }
        history.onFetch = { throw FakeRemoteFailure() }
        assertSuccess(try await engine.push())
        assertSuccess(try await engine.catchUpAccount())
        XCTAssertEqual(remote.upsertedItems.count, 1)
        let unsynced = try await engine.hasUnsyncedChanges(accountId: "user-1")
        XCTAssertTrue(unsynced, "the tick stays queued")
    }

    // MARK: - Catch-up

    func testPurchasesAreFetchedOnceTheListsHaveLanded() async throws {
        history.purchaseRows = [serverPurchase("t1", t11)]
        remote.listRows = [ListRow(id: "joined", name: "Joined", updatedAt: t10)]
        remote.failItemFetchFor = "joined"
        if case .success = try await engine.catchUpAccount() { XCTFail("expected the pull to fail") }
        XCTAssertEqual(history.calls, [])

        remote.failItemFetchFor = nil
        assertSuccess(try await engine.catchUpAccount())
        let found = try await purchases()
        XCTAssertEqual(found.map(\.tickId), ["t1"])
    }

    func testAFailedClearThenACatchUpBringsNothingBack() async throws {
        prefs.setPendingClear("user-1", try t12.isoToMillis())
        history.clearReply = { _ in throw FakeRemoteFailure() }
        history.purchaseRows = [serverPurchase("t10", t10), serverPurchase("t11", t11)]
        assertSuccess(try await engine.push())
        assertSuccess(try await engine.catchUpAccount())
        let found = try await purchases()
        XCTAssertEqual(found, [])
    }

    // MARK: - Sign-in

    func testAGuestsHistoryMovesIntoTheAccountWithTheLists() async throws {
        try await seedList("guest", accountId: nil, onServer: false)
        try await db.insert([TestData.purchase("g1", accountId: nil)])
        assertSuccess(try await engine.claimDeviceLists(userId: "user-1"))
        let found = try await purchases()
        XCTAssertEqual(found.map(\.accountId), ["user-1"])
        XCTAssertEqual(found.map(\.pendingUpload), [true])
    }

    /// Otherwise the server would record a second tick for an item that arrives ticked without a time.
    func testItemsTickedBeforeTheUpdateGetTheirTimeBeforeTheyAreClaimed() async throws {
        try await seedList("guest", accountId: nil, onServer: false)
        try await db.insert([TestData.itemEntity(id: "ticked", listId: "guest", isPickedUp: true, updatedAt: 5_000)])
        assertSuccess(try await engine.claimDeviceLists(userId: "user-1"))
        assertSuccess(try await engine.push())
        XCTAssertEqual(remote.upsertedItems.map(\.pickedUpAt), [Int64(5_000).millisToIso()])
        let found = try await purchases()
        XCTAssertEqual(found.map(\.accountId), ["user-1"])
    }

    func testAnotherAccountsHistoryIsRemovedOnSignIn() async throws {
        try await db.insert([TestData.purchase("theirs", accountId: "user-2"), TestData.outbox("o", accountId: "user-2"),
                             ItemMuteRecord(accountId: "user-2", itemKey: "milk", ignoredInARow: 2)])
        syncPoints.set(listId: "purchases:user-2", iso: t10)
        assertSuccess(try await engine.claimDeviceLists(userId: "user-1"))
        let (found, outbox, mutes) = try await (purchases(), db.all(TickOutboxRecord.self), db.all(ItemMuteRecord.self))
        XCTAssertEqual(found, [])
        XCTAssertEqual(outbox, [])
        XCTAssertEqual(mutes, [])
        XCTAssertNil(syncPoints.get(listId: "purchases:user-2"), "their next sign-in pulls it all again")
    }

    func testAGuestPurchaseFromBeforeTheAccountsClearIsDropped() async throws {
        prefs.setLastAppliedReset("user-1", 100)
        try await db.insert([TestData.purchase("old", accountId: nil, boughtAt: 100),
                             TestData.purchase("new", accountId: nil, boughtAt: 101)])
        assertSuccess(try await engine.claimDeviceLists(userId: "user-1"))
        let found = try await purchases()
        XCTAssertEqual(found.map(\.tickId), ["t-new"])
    }

    // MARK: - Sign-out

    func testSigningOutTakesTheHistoryOffThePhoneFirst() async throws {
        try await seedList()
        try await db.insert([TestData.purchase("p1", accountId: "user-1"), TestData.purchase("g1", accountId: nil)])
        let goneAtSignOut = SyncTestFlag()
        assertSuccess(try await engine.evictAccountLists { [db] in
            goneAtSignOut.value = try await db!.all(PurchaseRecord.self).map(\.id) == ["g1"]
        })
        XCTAssertTrue(goneAtSignOut.value)
    }
}

/// A flag set from inside a sendable hook.
final class SyncTestFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
