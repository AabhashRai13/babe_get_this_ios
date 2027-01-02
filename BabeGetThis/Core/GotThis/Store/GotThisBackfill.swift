import GRDB

/// Start-up housekeeping of the purchase history. Account lists are backfilled by the server and
/// arrive with the next pull.
struct GotThisBackfill: Sendable {
    private let writer: any DatabaseWriter
    private let prefs: any GotThisPrefs
    private let now: @Sendable () -> Int64

    init(database: AppDatabase, prefs: any GotThisPrefs, now: @escaping @Sendable () -> Int64) {
        writer = database.writer
        self.prefs = prefs
        self.now = now
    }

    func runOnce() async throws {
        try await backfillGuestTicks()
        if prefs.keyVersion != ItemKey.version { try await rebuildKeys() }
        let oldestKept = now() - GotThisRules.impressionLifetimeMillis
        try await writer.write { db in try GotThisStateDao.pruneImpressions(db, olderThan: oldestKept) }
    }

    /// Items a guest ticked before tick times existed: their last change is the best time there is.
    func backfillGuestTicks() async throws {
        if prefs.backfillDone { return }
        try await writer.write { db in
            for item in try ShoppingItemDao.guestItemsTickedWithoutTime(db) {
                try ShoppingItemDao.setTickTime(db, itemId: item.id, item.updatedAt)
                try PurchaseRecord(guestTickOf: item, tickedAt: item.updatedAt).upsert(db)
            }
        }
        prefs.backfillDone = true
    }

    /// The matching rules changed. What was learned under the old keys means nothing under the new.
    private func rebuildKeys() async throws {
        try await writer.write { db in
            for var purchase in try PurchaseRecord.fetchAll(db) {
                purchase.itemKey = ItemKey.of(purchase.name)
                try purchase.update(db)
            }
            try GotThisStateDao.clearEverything(db)
        }
        prefs.keyVersion = ItemKey.version
    }
}

private extension PurchaseRecord {
    init(guestTickOf item: ShoppingItemRecord, tickedAt: Int64) {
        let tickId = GotThisIds.tickId(itemId: item.id, tickedAt: tickedAt)
        let name = GotThisRules.storedName(item.name)
        self.init(id: GotThisIds.guestPurchaseId(tickId: tickId), tickId: tickId, accountId: nil, sourceItemId: item.id,
                  name: name, itemKey: ItemKey.of(name), categoryId: item.categoryId, boughtAt: tickedAt)
    }
}
