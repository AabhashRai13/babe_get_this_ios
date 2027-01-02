import GRDB
import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisSyncPushTest`. A clear is sent even while the feature is off (IOS-5).
final class GotThisSyncPushTests: XCTestCase {
    private let day = GotThisTestTime.day
    private let now = GotThisTestTime.now
    private let point = "purchases:u1"
    private let pointIso = "2026-10-01T00:00:00Z"
    private let remote = FakeGotThisRemote()
    private let prefs = FakeGotThisPrefs()
    private let syncPoints = FakeSyncPointStore()
    private var database: AppDatabase!
    private var sync: GotThisSync!

    override func setUpWithError() throws {
        database = try AppDatabase.inMemory()
        sync = .forTests(database: database, remote: remote, prefs: prefs, syncPoints: syncPoints)
    }

    private func outboxRow(_ tickId: String) async throws -> TickOutboxRecord? {
        try await database.writer.read { db in try PurchaseDao.outbox(db, tickId: tickId) }
    }

    private func purchase(_ tickId: String) async throws -> PurchaseRecord? {
        try await database.writer.read { db in try PurchaseDao.purchase(db, tickId: tickId) }
    }

    private func outboxCount(_ accountId: String = "u1") async throws -> Int {
        try await database.writer.read { db in try PurchaseDao.countOutbox(db, accountId: accountId) }
    }

    private func bought(_ tickId: String, at boughtAt: Int64? = nil, deletedAt: Int64? = nil,
                        pendingUpload: Bool = false) -> PurchaseRecord {
        TestData.purchase("p-\(tickId)", boughtAt: boughtAt ?? now, tickId: tickId, deletedAt: deletedAt,
                          pendingUpload: pendingUpload)
    }

    private func rejectEverything() {
        remote.reply = { TickReply(accepted: [], retry: [], rejected: $0.map(\.id)) }
    }

    // MARK: - Clearing

    func testAClearGoesBeforeTheTicksAndThePersonsOwnPurchases() async throws {
        prefs.setPendingClear("u1", now - day)
        try await database.insert([TestData.outbox("t1", tickedAt: now), bought("t2", pendingUpload: true)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.calls, ["clearHistory", "recordTicks", "uploadOwnPurchases"])
    }

    func testAClearTheServerAnsweredIsNoLongerPending() async throws {
        prefs.setPendingClear("u1", now - day)
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.clearedAt, [(now - day).millisToIso()])
        XCTAssertEqual(prefs.lastAppliedReset("u1"), now - day)
        XCTAssertNil(prefs.pendingClear("u1"))
    }

    func testAFailedClearStaysPendingAndDoesNotHoldBackTheTicks() async throws {
        prefs.setPendingClear("u1", now - day)
        remote.clearReply = { _ in throw FakeRemoteFailure() }
        try await database.insert([TestData.outbox("t1", tickedAt: now)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(prefs.pendingClear("u1"), now - day)
        XCTAssertNil(prefs.lastAppliedReset("u1"))
        let waiting = try await outboxCount()
        XCTAssertEqual(waiting, 0)
    }

    func testAClearPressedDuringTheCallIsSentNext() async throws {
        prefs.setPendingClear("u1", now - day)
        remote.onClear = { [prefs, now] in prefs.setPendingClear("u1", now) }
        try await sync.push(userId: "u1")
        XCTAssertEqual(prefs.pendingClear("u1"), now)
        remote.onClear = {}
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.clearedAt, [(now - day).millisToIso(), now.millisToIso()])
        XCTAssertNil(prefs.pendingClear("u1"))
    }

    func testALaterClearFromAnotherPhoneIsAppliedHere() async throws {
        let (pressedHere, pressedThere) = (now - 3 * day, now - day)
        prefs.setPendingClear("u1", pressedHere)
        remote.clearReply = { _ in pressedThere.millisToIso() }
        try await database.insert([bought("between", at: pressedHere + day), bought("after", at: pressedThere + 1),
                                   ItemMuteRecord(accountId: "u1", itemKey: "milk", ignoredInARow: 1)])
        syncPoints.set(listId: point, iso: pointIso)

        try await sync.push(userId: "u1")

        let (purchases, mutes) = try await (database.all(PurchaseRecord.self), database.all(ItemMuteRecord.self))
        XCTAssertEqual(purchases.map(\.tickId), ["after"])
        XCTAssertEqual(mutes, [])
        XCTAssertNil(syncPoints.get(listId: point))
        XCTAssertEqual(prefs.lastAppliedReset("u1"), pressedThere)
    }

    /// The server's clock is behind this phone's, so earlier pulls kept rows out that were not cleared.
    func testAClearCutShortByTheServerMakesTheNextPullStartOver() async throws {
        prefs.setLastAppliedReset("u1", now - 2 * day)
        prefs.setPendingClear("u1", now - day)
        remote.clearReply = { [now, day] _ in (now - 2 * day).millisToIso() }
        syncPoints.set(listId: point, iso: pointIso)
        try await sync.push(userId: "u1")
        XCTAssertNil(syncPoints.get(listId: point))
        XCTAssertNil(prefs.pendingClear("u1"))
    }

    func testAClearAnsweredWithTheTimeSentKeepsThePoint() async throws {
        prefs.setLastAppliedReset("u1", now - day)
        prefs.setPendingClear("u1", now - day)
        syncPoints.set(listId: point, iso: pointIso)
        try await sync.push(userId: "u1")
        XCTAssertEqual(syncPoints.get(listId: point), pointIso)
    }

    func testCancellingDuringTheClearIsNotSwallowed() async throws {
        prefs.setPendingClear("u1", now - day)
        remote.clearReply = { _ in throw CancellationError() }
        do {
            try await sync.push(userId: "u1")
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(prefs.pendingClear("u1"), now - day)
    }

    // MARK: - Ticks

    func testALongOutboxGoesInBatches() async throws {
        try await database.insert((0..<1_200).map { TestData.outbox("t\($0)", tickedAt: now + Int64($0)) })
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.recordedBatches.map(\.count), [500, 500, 200])
        let waiting = try await outboxCount()
        XCTAssertEqual(waiting, 0)
    }

    func testAnEventCarriesTheTickAsItWasMade() async throws {
        try await database.insert([TestData.outbox("t1", tickedAt: now, undoneAt: now + 1)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.recordedBatches, [[TickEventRow(
            id: "t1", itemId: "item-t1", listId: "l1", tickedAt: now.millisToIso(), name: "Milk", categoryId: nil,
            undoneAt: (now + 1).millisToIso())]])
    }

    func testRowsTheServerWantsLaterStayUntouched() async throws {
        try await database.insert([TestData.outbox("ok", tickedAt: now), TestData.outbox("bad", tickedAt: now),
                                   TestData.outbox("later", tickedAt: now, revision: 3)])
        remote.reply = { _ in TickReply(accepted: ["ok"], retry: ["later"], rejected: ["bad"]) }
        try await sync.push(userId: "u1")
        let outbox = try await database.all(TickOutboxRecord.self)
        XCTAssertEqual(outbox.map(\.tickId), ["later"])
        XCTAssertEqual(outbox.map(\.revision), [3])
        XCTAssertEqual(remote.calls, ["recordTicks"], "not sent again within the same push")
    }

    func testRowsToRetryDoNotHideTheRowsBehindThem() async throws {
        try await database.insert((0..<500).map { TestData.outbox("a\($0)", tickedAt: now + Int64($0)) }
                                  + [TestData.outbox("z", tickedAt: now + 1_000)])
        remote.reply = { events in
            let ids = events.map(\.id)
            return TickReply(accepted: ids.filter { $0 == "z" }, retry: ids.filter { $0 != "z" }, rejected: [])
        }
        try await sync.push(userId: "u1")
        let (last, waiting) = try await (outboxRow("z"), outboxCount())
        XCTAssertNil(last)
        XCTAssertEqual(waiting, 500)
    }

    func testAnUndoMadeDuringTheCallIsSentNext() async throws {
        try await database.insert([TestData.outbox("t1", tickedAt: now), bought("t1")])
        remote.onRecordTicks = { [database, now] in
            try await database!.writer.write { db in
                var row = try XCTUnwrap(PurchaseDao.outbox(db, tickId: "t1"))
                row.undoneAt = now + 1
                row.revision += 1
                try row.update(db)
            }
        }
        try await sync.push(userId: "u1")
        remote.onRecordTicks = {}
        let kept = try await outboxRow("t1")
        XCTAssertEqual(kept?.revision, 1)
        try await sync.push(userId: "u1")
        let sent = try await outboxRow("t1")
        XCTAssertNil(sent)
        XCTAssertEqual(remote.recordedBatches.last?.first?.undoneAt, (now + 1).millisToIso())
    }

    func testAFailedCallKeepsTheRows() async throws {
        try await database.insert([TestData.outbox("t1", tickedAt: now)])
        remote.onRecordTicks = { throw FakeRemoteFailure() }
        do {
            try await sync.push(userId: "u1")
            XCTFail("expected a failure")
        } catch is FakeRemoteFailure {}
        let waiting = try await outboxCount()
        XCTAssertEqual(waiting, 1)
    }

    func testOnlyThisAccountsTicksAreSent() async throws {
        try await database.insert([TestData.outbox("mine", tickedAt: now), TestData.outbox("theirs", accountId: "u2", tickedAt: now)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.recordedBatches.flatMap { $0.map(\.id) }, ["mine"])
        let theirs = try await outboxRow("theirs")
        XCTAssertNotNil(theirs)
    }

    // MARK: - Ticks the server turns down

    func testARejectedTickGoesUpAsThePersonsOwnPurchase() async throws {
        try await database.insert([TestData.outbox("near", tickedAt: now + 10 * day), bought("near")])
        rejectEverything()
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.uploadedBatches.map { $0.map(\.tickId) }, [["near"]])
        let (waiting, kept) = try await (outboxCount(), purchase("near"))
        XCTAssertEqual(waiting, 0)
        XCTAssertEqual(kept?.pendingUpload, false)
    }

    func testATickFarInTheFutureIsDroppedWithItsPurchase() async throws {
        try await database.insert([TestData.outbox("far", tickedAt: now + 31 * day), bought("far")])
        rejectEverything()
        try await sync.push(userId: "u1")
        let (waiting, kept) = try await (outboxCount(), purchase("far"))
        XCTAssertEqual(waiting, 0)
        XCTAssertNil(kept)
        XCTAssertEqual(remote.uploadedBatches, [])
    }

    func testARejectedUndoUploadsNothing() async throws {
        try await database.insert([TestData.outbox("undone", tickedAt: now - day, undoneAt: now - day + 1),
                                   bought("undone", deletedAt: now - day + 1)])
        rejectEverything()
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.uploadedBatches, [])
    }

    func testTicksOlderThanThirtyDaysGoUpAsThePersonsOwnPurchase() async throws {
        try await database.insert([TestData.outbox("old", tickedAt: now - 30 * day - 1), bought("old"),
                                   TestData.outbox("edge", tickedAt: now - 30 * day),
                                   TestData.outbox("other", accountId: "u2", tickedAt: now - 40 * day)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.recordedBatches.flatMap { $0.map(\.id) }, ["edge"])
        XCTAssertEqual(remote.uploadedBatches.map { $0.map(\.tickId) }, [["old"]])
        let (old, other) = try await (outboxRow("old"), outboxRow("other"))
        XCTAssertNil(old)
        XCTAssertNotNil(other, "another account's rows are not this push's")
    }

    // MARK: - The person's own purchases

    func testAFailedUploadIsTriedAgain() async throws {
        try await database.insert([bought("t1", pendingUpload: true)])
        remote.onUpload = { throw FakeRemoteFailure() }
        do {
            try await sync.push(userId: "u1")
            XCTFail("expected a failure")
        } catch is FakeRemoteFailure {}
        remote.onUpload = {}
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.uploadedBatches, [[OwnPurchaseRow(
            tickId: "t1", sourceItemId: "item-p-t1", name: "Milk", categoryId: nil, boughtAt: now.millisToIso())]])
        let kept = try await purchase("t1")
        XCTAssertEqual(kept?.pendingUpload, false)
    }

    func testTicksOnAListThatNeverReachedTheServerBecomeThePersonsOwn() async throws {
        try await database.insert([
            TestData.listEntity(id: "gone").with { $0.accountId = "u1"; $0.deletedAt = 5 },
            TestData.listEntity(id: "kept").with { $0.accountId = "u1"; $0.onServer = true; $0.deletedAt = 5 },
            TestData.outbox("live", listId: "gone"), TestData.outbox("undone", listId: "gone", undoneAt: now + 1),
            TestData.outbox("sent", listId: "kept"),
            bought("live"), bought("undone", deletedAt: now + 1), bought("sent"),
        ])
        try await sync.dropNeverSentLists()
        let (purchases, outbox, lists) = try await (
            database.all(PurchaseRecord.self), database.all(TickOutboxRecord.self), database.all(ShoppingListRecord.self))
        XCTAssertEqual(purchases.filter(\.pendingUpload).map(\.tickId), ["live"])
        XCTAssertEqual(outbox.map(\.tickId), ["sent"])
        XCTAssertEqual(lists.map(\.id), ["kept"])
    }

    // MARK: - Switched off, and what is waiting

    func testAPushWhileTheFeatureIsOffSendsOnlyAPendingClear() async throws {
        prefs.killed = true
        prefs.setPendingClear("u1", now - day)
        try await database.insert([TestData.outbox("t1", tickedAt: now), bought("t2", pendingUpload: true)])
        try await sync.push(userId: "u1")
        XCTAssertEqual(remote.calls, ["clearHistory"])
        prefs.killed = false
        let waiting = try await sync.unsyncedCount(accountId: "u1")
        XCTAssertEqual(waiting, 2, "the rest is sent once it is on again")
    }

    func testEachKindOfWaitingWorkCountsAsUnsynced() async throws {
        let none = try await sync.unsyncedCount(accountId: "u1")
        try await database.insert([TestData.outbox("t1", tickedAt: now)])
        let tick = try await sync.unsyncedCount(accountId: "u1")
        try await database.insert([bought("t2", pendingUpload: true)])
        let upload = try await sync.unsyncedCount(accountId: "u1")
        prefs.setPendingClear("u1", now)
        let clear = try await sync.unsyncedCount(accountId: "u1")
        XCTAssertEqual([none, tick, upload, clear], [0, 1, 2, 3])
    }

    /// Going online could never clear a warning about work that push does not send.
    func testAPendingClearCountsAsUnsyncedEvenWhileTheFeatureIsOff() async throws {
        prefs.killed = true
        try await database.insert([TestData.outbox("t1", tickedAt: now)])
        let withoutClear = try await sync.unsyncedCount(accountId: "u1")
        prefs.setPendingClear("u1", now)
        let withClear = try await sync.unsyncedCount(accountId: "u1")
        XCTAssertEqual([withoutClear, withClear], [0, 1])
    }
}
