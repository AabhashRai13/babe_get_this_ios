import GRDB

/// What a tick or untick did.
struct TickResult: Equatable, Sendable {
    let listId: String
    /// The list's account; nil on a guest list.
    let ownerId: String?
    let itemKey: String
    /// False when the item already was as asked: a second tap before the screen caught up.
    let changed: Bool
    /// Whether a purchase was written.
    let recorded: Bool

    var synced: Bool { ownerId != nil }
}

/// Ticks and unticks an item. The item, its purchase and its outbox row change together or not at all.
struct TickStore: Sendable {
    private let writer: any DatabaseWriter
    private let now: @Sendable () -> Int64

    init(writer: any DatabaseWriter, now: @escaping @Sendable () -> Int64) {
        self.writer = writer
        self.now = now
    }

    /// Nil when the item is gone.
    func tick(itemId: String) async throws -> TickResult? {
        let now = now()
        return try await writer.write { db in
            guard let item = try TickedItem(db, itemId: itemId) else { return nil }
            if item.record.isPickedUp { return item.result(changed: false, recorded: false) }
            try item.setPickedUp(db, true, pickedUpAt: now, now: now)
            try item.purchase(tickedAt: now).upsert(db)
            try item.outboxRow(tickedAt: now)?.upsert(db)
            return item.result(changed: true, recorded: true)
        }
    }

    /// Nil when the item is gone. Takes the purchase back only within the undo window; after that
    /// the person is reusing the list, not correcting a mistake.
    func untick(itemId: String) async throws -> TickResult? {
        let now = now()
        return try await writer.write { db in
            guard let item = try TickedItem(db, itemId: itemId) else { return nil }
            if !item.record.isPickedUp { return item.result(changed: false, recorded: false) }
            try item.setPickedUp(db, false, pickedUpAt: item.record.pickedUpAt, now: now)
            if let tickedAt = item.record.pickedUpAt, (0..<GotThisRules.undoWindowMillis).contains(now - tickedAt) {
                try item.undoTick(db, tickedAt: tickedAt, now: now)
            }
            return item.result(changed: true, recorded: false)
        }
    }
}

/// An item with the account that owns its list.
private struct TickedItem {
    let record: ShoppingItemRecord
    let ownerId: String?
    let name: String

    init?(_ db: Database, itemId: String) throws {
        guard let record = try ShoppingItemRecord.fetchOne(db, key: itemId) else { return nil }
        self.record = record
        ownerId = try ShoppingListRecord.fetchOne(db, key: record.listId)?.accountId
        name = GotThisRules.storedName(record.name)
    }

    func result(changed: Bool, recorded: Bool) -> TickResult {
        TickResult(listId: record.listId, ownerId: ownerId, itemKey: ItemKey.of(name), changed: changed, recorded: recorded)
    }

    func setPickedUp(_ db: Database, _ isPickedUp: Bool, pickedUpAt: Int64?, now: Int64) throws {
        try ShoppingItemDao.setPickedUp(
            db, itemId: record.id, isPickedUp: isPickedUp, pickedUpAt: pickedUpAt, updatedAt: now,
            pendingSync: ownerId != nil)
    }

    private func tickId(_ tickedAt: Int64) -> String {
        GotThisIds.tickId(itemId: record.id, tickedAt: tickedAt)
    }

    func purchase(tickedAt: Int64) -> PurchaseRecord {
        let tickId = tickId(tickedAt)
        let id = ownerId.map { GotThisIds.purchaseId(userId: $0, tickId: tickId) } ?? GotThisIds.guestPurchaseId(tickId: tickId)
        return PurchaseRecord(
            id: id, tickId: tickId, accountId: ownerId, sourceItemId: record.id, name: name, itemKey: ItemKey.of(name),
            categoryId: record.categoryId, boughtAt: tickedAt)
    }

    /// Nil on a guest list: its ticks stay on the phone.
    func outboxRow(tickedAt: Int64) -> TickOutboxRecord? {
        ownerId.map {
            TickOutboxRecord(
                tickId: tickId(tickedAt), accountId: $0, itemId: record.id, listId: record.listId, tickedAt: tickedAt,
                name: name, categoryId: record.categoryId)
        }
    }

    func undoTick(_ db: Database, tickedAt: Int64, now: Int64) throws {
        let tickId = tickId(tickedAt)
        guard var undo = try queuedForChange(db, tickId) ?? outboxRowAsTicked(db, tickedAt: tickedAt) else {
            return try PurchaseDao.delete(db, tickId: tickId)
        }
        undo.undoneAt = now
        try undo.upsert(db)
        try PurchaseDao.tombstone(db, tickId: tickId, now: now)
    }

    private func queuedForChange(_ db: Database, _ tickId: String) throws -> TickOutboxRecord? {
        var queued = try PurchaseDao.outbox(db, tickId: tickId)
        queued?.revision += 1
        return queued
    }

    /// The row of a tick that was already sent. The purchase still has the name it was ticked under.
    private func outboxRowAsTicked(_ db: Database, tickedAt: Int64) throws -> TickOutboxRecord? {
        guard var row = outboxRow(tickedAt: tickedAt) else { return nil }
        if let purchase = try PurchaseDao.purchase(db, tickId: row.tickId) {
            row.name = purchase.name
            row.categoryId = purchase.categoryId
        }
        return row
    }
}
