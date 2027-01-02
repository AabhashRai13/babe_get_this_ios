import GRDB
import XCTest
@testable import BabeGetThis

extension TestData {
    static func purchase(
        _ id: String, accountId: String? = "u1", itemKey: String = "milk", name: String = "Milk",
        categoryId: String? = nil, boughtAt: Int64 = 1_000, tickId: String? = nil,
        deletedAt: Int64? = nil, pendingUpload: Bool = false
    ) -> PurchaseRecord {
        PurchaseRecord(
            id: id, tickId: tickId ?? "t-\(id)", accountId: accountId, sourceItemId: "item-\(id)", name: name,
            itemKey: itemKey, categoryId: categoryId, boughtAt: boughtAt, deletedAt: deletedAt,
            pendingUpload: pendingUpload)
    }

    static func outbox(
        _ tickId: String, accountId: String = "u1", listId: String = "l1", tickedAt: Int64 = 1_000,
        undoneAt: Int64? = nil, revision: Int = 0
    ) -> TickOutboxRecord {
        TickOutboxRecord(
            tickId: tickId, accountId: accountId, itemId: "item-\(tickId)", listId: listId, tickedAt: tickedAt,
            name: "Milk", categoryId: nil, undoneAt: undoneAt, revision: revision)
    }
}

extension AppDatabase {
    func insert(_ records: [any PersistableRecord & Sendable]) async throws {
        try await writer.write { db in
            for record in records { try record.insert(db) }
        }
    }

    func all<Record: FetchableRecord & TableRecord & Sendable>(_ type: Record.Type) async throws -> [Record] {
        try await writer.read { db in try Record.fetchAll(db) }
    }
}

extension XCTestCase {
    /// Real prefs in a suite of their own, gone after the test.
    func makeGotThisPrefs() -> UserDefaultsGotThisPrefs {
        let suite = "got-this-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return UserDefaultsGotThisPrefs(defaults: UserDefaults(suiteName: suite)!)
    }
}

/// A clock the test moves by hand.
final class GotThisTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var millis: Int64

    init(_ millis: Int64 = GotThisTestTime.now) { self.millis = millis }

    var now: Int64 {
        get { lock.withLock { millis } }
        set { lock.withLock { millis = newValue } }
    }

    var read: @Sendable () -> Int64 { { self.now } }
}
