import GRDB

/// Queries on what this phone learned from hints: mutes and impressions. All of them run inside
/// the caller's transaction. The guest's `accountId` is `GotThisIds.guestStateId`.
enum GotThisStateDao {
    private static let tables = [ItemMuteRecord.databaseTableName, HintImpressionRecord.databaseTableName]

    static func mutes(_ db: Database, accountId: String) throws -> [ItemMuteRecord] {
        try ItemMuteRecord.fetchAll(db, sql: "SELECT * FROM item_mutes WHERE accountId = ?", arguments: [accountId])
    }

    /// Whether the item had no impression yet.
    static func insertIfAbsent(_ db: Database, _ impression: HintImpressionRecord) throws -> Bool {
        if try HintImpressionRecord.exists(db, key: impression.itemId) { return false }
        try impression.insert(db)
        return true
    }

    static func pruneImpressions(_ db: Database, olderThan limit: Int64) throws {
        try db.execute(sql: "DELETE FROM hint_impressions WHERE shownAt < ?", arguments: [limit])
    }

    static func clear(_ db: Database, accountId: String) throws {
        for table in tables { try db.execute(sql: "DELETE FROM \(table) WHERE accountId = ?", arguments: [accountId]) }
    }

    static func clearEverything(_ db: Database) throws {
        for table in tables { try db.execute(sql: "DELETE FROM \(table)") }
    }

    /// Every account's but `userId`'s; all accounts' when nil. The guest's stays.
    static func clearAccounts(_ db: Database, except userId: String?) throws {
        for table in tables {
            try db.execute(sql: "DELETE FROM \(table) WHERE accountId != ? AND accountId IS NOT ?",
                           arguments: [GotThisIds.guestStateId, userId])
        }
    }

    /// Where the account already has a row for the same item, its own stays.
    static func moveGuestState(_ db: Database, to userId: String) throws {
        for table in tables {
            try db.execute(sql: "UPDATE OR IGNORE \(table) SET accountId = ? WHERE accountId = ?",
                           arguments: [userId, GotThisIds.guestStateId])
        }
        try clear(db, accountId: GotThisIds.guestStateId)
    }
}
