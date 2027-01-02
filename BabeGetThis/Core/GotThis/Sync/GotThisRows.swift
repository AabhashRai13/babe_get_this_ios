import Foundation

// Wire shapes of Got This (supabase/migrations/006_got_this.sql). Times are ISO strings.

/// A tick, or its undo, for `record_ticks`. The server rejects an event with any key missing, so
/// nils are encoded as null.
struct TickEventRow: Encodable, Equatable, Sendable {
    let id: String
    let itemId: String
    let listId: String
    let tickedAt: String
    let name: String
    let categoryId: String?
    let undoneAt: String?

    private enum CodingKeys: String, CodingKey {
        case id, name
        case itemId = "item_id"
        case listId = "list_id"
        case tickedAt = "ticked_at"
        case categoryId = "category_id"
        case undoneAt = "undone_at"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(itemId, forKey: .itemId)
        try container.encode(listId, forKey: .listId)
        try container.encode(tickedAt, forKey: .tickedAt)
        try container.encode(name, forKey: .name)
        try container.encode(categoryId, forKey: .categoryId)
        try container.encode(undoneAt, forKey: .undoneAt)
    }
}

/// The server's verdict on each event: stored, send it again later, or never.
struct TickReply: Decodable, Equatable, Sendable {
    let accepted: [String]
    let retry: [String]
    let rejected: [String]
}

/// A purchase only its owner is credited with, for `upload_own_purchases`.
struct OwnPurchaseRow: Encodable, Equatable, Sendable {
    let tickId: String
    let sourceItemId: String
    let name: String
    let categoryId: String?
    let boughtAt: String

    private enum CodingKeys: String, CodingKey {
        case name
        case tickId = "tick_id"
        case sourceItemId = "source_item_id"
        case categoryId = "category_id"
        case boughtAt = "bought_at"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tickId, forKey: .tickId)
        try container.encode(sourceItemId, forKey: .sourceItemId)
        try container.encode(name, forKey: .name)
        try container.encode(categoryId, forKey: .categoryId)
        try container.encode(boughtAt, forKey: .boughtAt)
    }
}

/// A row of the `purchases` table. Row security returns only the signed-in person's.
struct PurchaseRow: Decodable, Equatable, Sendable {
    let id: String
    let tickId: String
    let sourceItemId: String
    let name: String
    let categoryId: String?
    let boughtAt: String
    let updatedAt: String
    let deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case tickId = "tick_id"
        case sourceItemId = "source_item_id"
        case categoryId = "category_id"
        case boughtAt = "bought_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}
