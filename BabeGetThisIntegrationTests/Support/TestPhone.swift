import Foundation
import XCTest
@testable import BabeGetThis

/// One phone: its own database, prefs and sync engine, signed in as one user. Two of them are two people,
/// or one person's two phones.
struct TestPhone {
    let user: TestUser
    let database: AppDatabase
    let prefs: any GotThisPrefs
    let engine: SyncEngine
    let share: ShareRepository
    let items: ShoppingItemRepository
    let history: GotThisRepository

    func sync() async throws {
        try await engine.push().get()
        try await engine.catchUpAccount().get()
    }

    /// A new list on this phone and on the server.
    func makeList(_ name: String) async throws -> String {
        let id = UUID().uuidString.lowercased()
        let now = Self.now()
        try await database.lists.insertList(ShoppingListRecord(
            id: id, name: name, createdAt: now, updatedAt: now, pendingSync: true, accountId: user.id))
        try await sync()
        return id
    }

    func add(_ name: String, to listId: String) async throws -> String {
        try await items.addItem(listId: listId, name: name, quantity: "1").get()
    }

    func tick(_ itemId: String) async throws {
        _ = try await items.togglePickedUp(itemId: itemId, isPickedUp: true).get()
    }

    func untick(_ itemId: String) async throws {
        _ = try await items.togglePickedUp(itemId: itemId, isPickedUp: false).get()
    }

    /// What the list's screen would say under each item, by the item's name.
    func hints(on listId: String) async throws -> [String: Int] {
        var snapshots = history.snapshots(forList: listId).makeAsyncIterator()
        let current = try await snapshots.next()
        let snapshot = try XCTUnwrap(current)
        let hints = PurchaseHistory(snapshot.purchases).hints(
            for: snapshot.unticked.map { ($0.id, $0.name) }, mutedKeys: [], now: Self.now(), in: .current)
        return Dictionary(uniqueKeysWithValues: snapshot.unticked.compactMap { item in
            hints[item.id].map { (item.name, $0.daysAgo) }
        })
    }

    func boughtNames() async throws -> [String] {
        try await history.snapshot(ownerId: user.id).purchases.map(\.name).sorted()
    }

    static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }
}

extension LocalSupabaseTestCase {
    func makePhone(for user: TestUser) throws -> TestPhone {
        let database = try AppDatabase.inMemory()
        let safeCall = SafeCall(reporter: SilentAppErrorReporter())
        let suite = "sync-it-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let syncPoints = PrefsSyncPointStore(defaults: defaults)
        let prefs = UserDefaultsGotThisPrefs(defaults: try XCTUnwrap(UserDefaults(suiteName: suite + "-got-this")))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite + "-got-this") }
        prefs.killed = false
        let gotThis = GotThisSync(
            database: database, remote: user.gotThisRemote, prefs: prefs, syncPoints: syncPoints,
            backfill: GotThisBackfill(database: database, prefs: prefs, now: TestPhone.now), now: TestPhone.now)
        let engine = SyncEngine(
            listDao: database.lists, itemDao: database.items, remote: user.remote,
            syncPoints: syncPoints, ownership: PrefsListOwnershipStore(defaults: defaults), gotThis: gotThis,
            currentUserId: { user.id }, safeCall: safeCall)
        let share = ShareRepository(lists: database.lists, remote: user.remote, syncEngine: engine,
                                    currentUserId: { user.id }, safeCall: safeCall)
        let items = ShoppingItemRepository(
            itemDao: database.items, categoryDao: database.categories, listDao: database.lists,
            syncKicker: NoOpSyncKicker(), safeCall: safeCall)
        let history = GotThisRepository(database: database, prefs: prefs, syncKicker: NoOpSyncKicker(),
                                        safeCall: safeCall, now: TestPhone.now)
        return TestPhone(user: user, database: database, prefs: prefs, engine: engine, share: share, items: items,
                         history: history)
    }
}
