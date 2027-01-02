import GRDB

/// Something one person bought: a tick that was not undone. Deleting the item or its list leaves it.
struct PurchaseRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "purchases"

    var id: String
    var tickId: String
    /// Nil for a guest's purchase.
    var accountId: String?
    var sourceItemId: String
    /// The name and category at the moment of the tick.
    var name: String
    var itemKey: String
    var categoryId: String?
    var boughtAt: Int64
    /// Set when the tick was undone.
    var deletedAt: Int64? = nil
    /// To be sent as the person's own: a guest's purchase after signing in, or a tick on a list that never
    /// reached the server.
    var pendingUpload: Bool = false
}

/// A tick, or its undo, that the server has not accepted yet.
struct TickOutboxRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "tick_outbox"

    var tickId: String
    var accountId: String
    var itemId: String
    var listId: String
    var tickedAt: Int64
    var name: String
    var categoryId: String?
    var undoneAt: Int64? = nil
    /// Raised by every change, so a push can tell whether the row it sent is still the row stored.
    var revision: Int = 0
}

/// How often hints for an item were ignored, and until when they stay away. Never leaves the phone.
struct ItemMuteRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "item_mutes"

    /// `GotThisIds.guestStateId` for a guest.
    var accountId: String
    var itemKey: String
    var ignoredInARow: Int
    var mutedUntil: Int64? = nil

    mutating func hintIgnored(at now: Int64) {
        ignoredInARow += 1
        if ignoredInARow >= GotThisRules.muteAfterIgnored { keepAway(from: now) }
    }

    mutating func hintHeeded() {
        ignoredInARow = 0
    }

    mutating func keepAway(from now: Int64) {
        ignoredInARow = 0
        mutedUntil = now + Int64(GotThisRules.muteDays) * GotThisDays.dayMillis
    }
}

/// An item that is showing a hint, until the person does something with it. Never leaves the phone.
struct HintImpressionRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "hint_impressions"

    var itemId: String
    /// `GotThisIds.guestStateId` for a guest.
    var accountId: String
    var canonicalKey: String
    var shownAt: Int64
    var holdout: Bool
}

extension HistoryPurchase {
    init(_ purchase: PurchaseRecord) {
        self.init(name: purchase.name, itemKey: purchase.itemKey, categoryId: purchase.categoryId,
                  boughtAt: purchase.boughtAt)
    }
}
