import GRDB

/// Queries on the purchase history and the tick outbox. All of them run inside the caller's
/// transaction. `accountId` nil is the guest, which SQLite's `IS` matches as it does a value.
enum PurchaseDao {
    // MARK: - Purchases

    static func live(_ db: Database, accountId: String?) throws -> [PurchaseRecord] {
        try PurchaseRecord.fetchAll(
            db, sql: "SELECT * FROM purchases WHERE accountId IS ? AND deletedAt IS NULL", arguments: [accountId])
    }

    static func purchase(_ db: Database, tickId: String) throws -> PurchaseRecord? {
        try PurchaseRecord.fetchOne(db, sql: "SELECT * FROM purchases WHERE tickId = ?", arguments: [tickId])
    }

    static func tombstone(_ db: Database, tickId: String, now: Int64) throws {
        try db.execute(sql: "UPDATE purchases SET deletedAt = ? WHERE tickId = ?", arguments: [now, tickId])
    }

    static func delete(_ db: Database, tickId: String) throws {
        try db.execute(sql: "DELETE FROM purchases WHERE tickId = ?", arguments: [tickId])
    }

    static func delete(_ db: Database, accountId: String?, boughtUpTo limit: Int64) throws {
        try db.execute(
            sql: "DELETE FROM purchases WHERE accountId IS ? AND boughtAt <= ?", arguments: [accountId, limit])
    }

    static func deleteGuestPurchases(_ db: Database) throws {
        try db.execute(sql: "DELETE FROM purchases WHERE accountId IS NULL")
    }

    static func guestPurchases(_ db: Database) throws -> [PurchaseRecord] {
        try PurchaseRecord.fetchAll(db, sql: "SELECT * FROM purchases WHERE accountId IS NULL")
    }

    // MARK: - Uploads of the person's own purchases

    private static let waitingToUpload = "accountId = ? AND pendingUpload = 1 AND deletedAt IS NULL"

    static func pendingUploads(_ db: Database, accountId: String, limit: Int) throws -> [PurchaseRecord] {
        try PurchaseRecord.fetchAll(
            db, sql: "SELECT * FROM purchases WHERE \(waitingToUpload) ORDER BY boughtAt, id LIMIT ?",
            arguments: [accountId, limit])
    }

    static func countPendingUploads(_ db: Database, accountId: String) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM purchases WHERE \(waitingToUpload)", arguments: [accountId]) ?? 0
    }

    static func markUploaded(_ db: Database, ids: [String]) throws {
        try execute(db, "UPDATE purchases SET pendingUpload = 0 WHERE id IN", ids)
    }

    static func markPendingUpload(_ db: Database, tickIds: [String]) throws {
        try execute(db, "UPDATE purchases SET pendingUpload = 1 WHERE tickId IN", tickIds)
    }

    // MARK: - Outbox

    static func outbox(_ db: Database, tickId: String) throws -> TickOutboxRecord? {
        try TickOutboxRecord.fetchOne(db, key: tickId)
    }

    /// The next rows to send after `last`, in the order they were ticked.
    static func outboxBatch(_ db: Database, accountId: String, after last: TickOutboxRecord?,
                            limit: Int) throws -> [TickOutboxRecord] {
        try TickOutboxRecord.fetchAll(db, sql: """
            SELECT * FROM tick_outbox
            WHERE accountId = ? AND (tickedAt, tickId) > (?, ?)
            ORDER BY tickedAt, tickId LIMIT ?
            """, arguments: [accountId, last?.tickedAt ?? .min, last?.tickId ?? "", limit])
    }

    static func countOutbox(_ db: Database, accountId: String) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tick_outbox WHERE accountId = ?", arguments: [accountId]) ?? 0
    }

    /// False when the row changed since it was read: what was sent is not what is stored.
    static func deleteOutbox(_ db: Database, tickId: String, ifRevision revision: Int) throws -> Bool {
        try db.execute(sql: "DELETE FROM tick_outbox WHERE tickId = ? AND revision = ?", arguments: [tickId, revision])
        return db.changesCount > 0
    }

    static func outbox(_ db: Database, listIds: [String]) throws -> [TickOutboxRecord] {
        try inChunks(listIds) { marks, arguments in
            try TickOutboxRecord.fetchAll(
                db, sql: "SELECT * FROM tick_outbox WHERE listId IN (\(marks))", arguments: arguments)
        }
    }

    static func deleteOutbox(_ db: Database, listIds: [String]) throws {
        try execute(db, "DELETE FROM tick_outbox WHERE listId IN", listIds)
    }

    static func outbox(_ db: Database, accountId: String, tickedBefore limit: Int64) throws -> [TickOutboxRecord] {
        try TickOutboxRecord.fetchAll(
            db, sql: "SELECT * FROM tick_outbox WHERE accountId = ? AND tickedAt < ?", arguments: [accountId, limit])
    }

    static func deleteOutbox(_ db: Database, accountId: String, tickedBefore limit: Int64) throws {
        try db.execute(
            sql: "DELETE FROM tick_outbox WHERE accountId = ? AND tickedAt < ?", arguments: [accountId, limit])
    }

    /// Which of these ticks were undone here without the server knowing yet.
    static func undoneOutboxTickIds(_ db: Database, among tickIds: [String]) throws -> Set<String> {
        Set(try inChunks(tickIds) { marks, arguments in
            try String.fetchAll(
                db, sql: "SELECT tickId FROM tick_outbox WHERE undoneAt IS NOT NULL AND tickId IN (\(marks))",
                arguments: arguments)
        })
    }

    // MARK: - Whole accounts

    /// Everyone but `userId` with anything on the phone.
    static func otherAccountIds(_ db: Database, than userId: String) throws -> [String] {
        try String.fetchAll(db, sql: """
            SELECT accountId FROM purchases WHERE accountId != :userId
            UNION SELECT accountId FROM tick_outbox WHERE accountId != :userId
            UNION SELECT accountId FROM item_mutes WHERE accountId NOT IN (:userId, :guest)
            UNION SELECT accountId FROM hint_impressions WHERE accountId NOT IN (:userId, :guest)
            """, arguments: ["userId": userId, "guest": GotThisIds.guestStateId])
    }

    /// The history and outbox of every account but `userId`; all accounts when nil. The guest's stay.
    static func deleteAccounts(_ db: Database, except userId: String?) throws {
        try db.execute(
            sql: "DELETE FROM purchases WHERE accountId IS NOT NULL AND accountId IS NOT ?", arguments: [userId])
        try db.execute(sql: "DELETE FROM tick_outbox WHERE accountId IS NOT ?", arguments: [userId])
    }

    // MARK: - Long id lists

    private static func execute(_ db: Database, _ sqlUpToIn: String, _ ids: [String]) throws {
        _ = try inChunks(ids) { marks, arguments in
            try db.execute(sql: "\(sqlUpToIn) (\(marks))", arguments: arguments)
            return [Void]()
        }
    }

    private static func inChunks<Row>(
        _ ids: [String], _ query: (_ marks: String, _ arguments: StatementArguments) throws -> [Row]
    ) rethrows -> [Row] {
        try stride(from: 0, to: ids.count, by: GotThisRules.sqlInChunk).flatMap { start in
            let chunk = ids[start..<min(start + GotThisRules.sqlInChunk, ids.count)]
            return try query(databaseQuestionMarks(count: chunk.count), StatementArguments(chunk))
        }
    }
}
