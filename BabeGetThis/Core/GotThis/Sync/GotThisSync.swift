import GRDB

/// The sync half of the purchase history. `SyncEngine` calls it while holding its gate, so nothing
/// here runs twice at once.
struct GotThisSync: Sendable {
    private let writer: any DatabaseWriter
    private let remote: any GotThisRemote
    private let prefs: any GotThisPrefs
    private let syncPoints: any SyncPointStore
    private let backfill: GotThisBackfill
    private let now: @Sendable () -> Int64

    init(database: AppDatabase, remote: any GotThisRemote, prefs: any GotThisPrefs, syncPoints: any SyncPointStore,
         backfill: GotThisBackfill, now: @escaping @Sendable () -> Int64) {
        writer = database.writer
        self.remote = remote
        self.prefs = prefs
        self.syncPoints = syncPoints
        self.backfill = backfill
        self.now = now
    }

    /// One per account, so a pull never starts from another account's point.
    private func point(_ userId: String) -> String { "purchases:\(userId)" }

    // MARK: - Push

    /// Drops the lists deleted before the server ever saw them. Nobody else was on them, so their
    /// ticks become the person's own purchases, in the same transaction.
    func dropNeverSentLists() async throws {
        try await writer.write { db in
            let listIds = try ShoppingListDao.neverSentDeletedListIds(db)
            try keepAsOwnPurchases(db, PurchaseDao.outbox(db, listIds: listIds))
            try PurchaseDao.deleteOutbox(db, listIds: listIds)
            try ShoppingListDao.deleteNeverSentDeletedLists(db)
        }
    }

    /// Switched off, ticks wait on the phone until it is on again. A clear does not wait: deleting
    /// one's history must always work.
    func push(userId: String) async throws {
        try await pushPendingClear(userId)
        if prefs.killed { return }
        try await sendExpiredTicksAsOwnPurchases(userId)
        try await pushOutbox(userId)
        try await pushOwnPurchases(userId)
    }

    /// What `push` would send. Work it holds back does not count: going online could never clear a
    /// sign-out warning about it.
    func unsyncedCount(accountId: String) async throws -> Int {
        let clears = prefs.pendingClear(accountId) == nil ? 0 : 1
        if prefs.killed { return clears }
        return try await writer.read { db in
            try clears + PurchaseDao.countOutbox(db, accountId: accountId)
                + PurchaseDao.countPendingUploads(db, accountId: accountId)
        }
    }

    /// A failure leaves the clear pending and lets the ticks behind it go.
    private func pushPendingClear(_ userId: String) async throws {
        guard let pressedAt = prefs.pendingClear(userId) else { return }
        let resetAt: Int64
        do {
            resetAt = try await remote.clearHistory(clearedAt: pressedAt.millisToIso()).isoToMillis()
        } catch let error as CancellationError {
            throw error
        } catch {
            return
        }
        try await applyReset(userId, resetAt)
        // This phone's clock is ahead of the server's. Pulls until now kept out rows from between the
        // two times while moving the point past them, so those must be fetched again.
        if resetAt < pressedAt { syncPoints.remove(listId: point(userId)) }
        // Pressed again during the call: that one still has to be sent.
        if prefs.pendingClear(userId) == pressedAt { prefs.setPendingClear(userId, nil) }
    }

    /// The server turns down ticks this old. The phone still shows them, so they go up as the
    /// person's own purchases.
    private func sendExpiredTicksAsOwnPurchases(_ userId: String) async throws {
        let oldestAccepted = now() - GotThisRules.acceptedTickAgeMillis
        try await writer.write { db in
            try keepAsOwnPurchases(db, PurchaseDao.outbox(db, accountId: userId, tickedBefore: oldestAccepted))
            try PurchaseDao.deleteOutbox(db, accountId: userId, tickedBefore: oldestAccepted)
        }
    }

    /// Reads on from the last row sent: rows to retry stay in the table, and starting over would send
    /// them for ever.
    private func pushOutbox(_ userId: String) async throws {
        var last: TickOutboxRecord?
        while true {
            let batch = try await writer.read { [last] db in
                try PurchaseDao.outboxBatch(db, accountId: userId, after: last, limit: GotThisRules.pushBatchSize)
            }
            if batch.isEmpty { return }
            last = batch.last
            let reply = try await remote.recordTicks(batch.map(TickEventRow.init))
            try await settle(batch, reply)
        }
    }

    private func settle(_ batch: [TickOutboxRecord], _ reply: TickReply) async throws {
        let rejected = Set(reply.rejected)
        let answered = rejected.union(reply.accepted)
        try await writer.write { db in
            for row in batch where answered.contains(row.tickId) {
                let isAsSent = try PurchaseDao.deleteOutbox(db, tickId: row.tickId, ifRevision: row.revision)
                // Undone during the call: the undo goes with the next push.
                guard isAsSent else { continue }
                if rejected.contains(row.tickId) { try settleRejected(db, row) }
            }
        }
    }

    /// A tick from far in the future was made with a wrong clock, so nobody knows when it was bought.
    private func settleRejected(_ db: Database, _ row: TickOutboxRecord) throws {
        if row.tickedAt > now() + GotThisRules.acceptedTickAgeMillis {
            try PurchaseDao.delete(db, tickId: row.tickId)
        } else {
            try keepAsOwnPurchases(db, [row])
        }
    }

    /// For ticks the server will not take as ticks: what was not undone goes up as the person's own purchases.
    private func keepAsOwnPurchases(_ db: Database, _ ticks: [TickOutboxRecord]) throws {
        let liveTicks = ticks.filter { $0.undoneAt == nil }
        try PurchaseDao.markPendingUpload(db, tickIds: liveTicks.map(\.tickId))
    }

    private func pushOwnPurchases(_ userId: String) async throws {
        while true {
            let batch = try await writer.read { db in
                try PurchaseDao.pendingUploads(db, accountId: userId, limit: GotThisRules.pushBatchSize)
            }
            if batch.isEmpty { return }
            try await remote.uploadOwnPurchases(batch.map(OwnPurchaseRow.init))
            try await writer.write { db in try PurchaseDao.markUploaded(db, ids: batch.map(\.id)) }
        }
    }

    // MARK: - Pull

    /// Nothing the person cleared comes back, even when the server has not heard of the clear yet.
    func pull(userId: String) async throws {
        if prefs.killed { return }
        if let resetAt = try await remote.fetchResetAt() { try await applyReset(userId, resetAt.isoToMillis()) }

        let rows = try await remote.fetchPurchases(since: syncPoints.get(listId: point(userId)))
        guard let newest = try rows.map({ try $0.updatedAt.isoToMillis() }).max() else { return }
        let purchases = try rows.map { try PurchaseRecord($0, accountId: userId) }
        try await writer.write { [prefs] db in
            // Read here, so a Clear pressed during the fetch wins.
            let watermark = prefs.watermark(userId) ?? .min
            let undoneHere = try PurchaseDao.undoneOutboxTickIds(db, among: purchases.map(\.tickId))
            for purchase in purchases where purchase.boughtAt > watermark {
                if purchase.deletedAt == nil && undoneHere.contains(purchase.tickId) { continue }
                try purchase.upsert(db)
            }
        }
        try movePoint(userId, to: newest - GotThisRules.pullLagMillis)
    }

    private func movePoint(_ userId: String, to next: Int64) throws {
        let current = try syncPoints.get(listId: point(userId))?.isoToMillis() ?? .min
        if next > current { syncPoints.set(listId: point(userId), iso: next.millisToIso()) }
    }

    private func applyReset(_ userId: String, _ resetAt: Int64) async throws {
        if let applied = prefs.lastAppliedReset(userId), resetAt <= applied { return }
        try await writer.write { db in
            try PurchaseDao.delete(db, accountId: userId, boughtUpTo: resetAt)
            try GotThisStateDao.clear(db, accountId: userId)
        }
        // Before the reset is stored: a crash in between does this again, instead of leaving a point
        // that skips rows.
        syncPoints.remove(listId: point(userId))
        prefs.setLastAppliedReset(userId, resetAt)
    }

    // MARK: - Sign-in and sign-out

    /// Before the lists change hands. An item that arrives ticked without a time makes the server
    /// record a tick of its own, next to the purchase this phone uploads.
    func prepareClaim() async throws {
        try await backfill.backfillGuestTicks()
    }

    /// The guest's history becomes the account's. What another account left behind when its session
    /// was lost goes.
    func claimGuestHistory(userId: String) async throws {
        let others = try await writer.write { [prefs] db in
            let others = try PurchaseDao.otherAccountIds(db, than: userId)
            try PurchaseDao.deleteAccounts(db, except: userId)
            try GotThisStateDao.clearAccounts(db, except: userId)

            let watermark = prefs.watermark(userId) ?? .min
            let guests = try PurchaseDao.guestPurchases(db).filter { $0.boughtAt > watermark }
            try PurchaseDao.deleteGuestPurchases(db)
            for purchase in guests { try purchase.claimed(by: userId).upsert(db) }
            try GotThisStateDao.moveGuestState(db, to: userId)
            return others
        }
        for other in others { syncPoints.remove(listId: point(other)) }
    }

    /// A pending clear stays in the prefs, to be sent when the account is next here.
    func evict() async throws {
        try await writer.write { db in
            try PurchaseDao.deleteAccounts(db, except: nil)
            try GotThisStateDao.clearAccounts(db, except: nil)
        }
    }
}

private extension TickEventRow {
    init(_ row: TickOutboxRecord) {
        self.init(id: row.tickId, itemId: row.itemId, listId: row.listId, tickedAt: row.tickedAt.millisToIso(),
                  name: row.name, categoryId: row.categoryId, undoneAt: row.undoneAt?.millisToIso())
    }
}

private extension OwnPurchaseRow {
    init(_ purchase: PurchaseRecord) {
        self.init(tickId: purchase.tickId, sourceItemId: purchase.sourceItemId, name: purchase.name,
                  categoryId: purchase.categoryId, boughtAt: purchase.boughtAt.millisToIso())
    }
}

private extension PurchaseRecord {
    init(_ row: PurchaseRow, accountId: String) throws {
        self.init(id: row.id, tickId: row.tickId, accountId: accountId, sourceItemId: row.sourceItemId, name: row.name,
                  itemKey: ItemKey.of(row.name), categoryId: row.categoryId, boughtAt: try row.boughtAt.isoToMillis(),
                  deletedAt: try row.deletedAt?.isoToMillis())
    }

    func claimed(by userId: String) -> PurchaseRecord {
        var claimed = self
        claimed.id = GotThisIds.purchaseId(userId: userId, tickId: tickId)
        claimed.accountId = userId
        claimed.pendingUpload = deletedAt == nil
        return claimed
    }
}
