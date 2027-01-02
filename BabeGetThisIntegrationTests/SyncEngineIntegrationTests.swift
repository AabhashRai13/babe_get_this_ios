import Supabase
import XCTest
@testable import BabeGetThis

/// The whole SyncEngine against the real server: two phones, each with its own database and account.
final class SyncEngineIntegrationTests: LocalSupabaseTestCase {
    private struct Phone {
        let database: AppDatabase
        let engine: SyncEngine
        let share: ShareRepository
    }

    private func makePhone(for user: TestUser) throws -> Phone {
        let database = try AppDatabase.inMemory()
        let safeCall = SafeCall(reporter: SilentAppErrorReporter())
        let suite = "sync-it-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let syncPoints = PrefsSyncPointStore(defaults: defaults)
        let prefs = UserDefaultsGotThisPrefs(defaults: defaults)
        let now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
        let gotThis = GotThisSync(
            database: database, remote: user.gotThisRemote, prefs: prefs, syncPoints: syncPoints,
            backfill: GotThisBackfill(database: database, prefs: prefs, now: now), now: now)
        let engine = SyncEngine(
            listDao: database.lists, itemDao: database.items, remote: user.remote,
            syncPoints: syncPoints, ownership: PrefsListOwnershipStore(defaults: defaults), gotThis: gotThis,
            currentUserId: { user.id }, safeCall: safeCall)
        let share = ShareRepository(lists: database.lists, remote: user.remote, syncEngine: engine,
                                    currentUserId: { user.id }, safeCall: safeCall)
        return Phone(database: database, engine: engine, share: share)
    }

    private func millis(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }

    private func newList(ownedBy user: TestUser, at now: Int64) -> ShoppingListRecord {
        ShoppingListRecord(id: UUID().uuidString.lowercased(), name: "Groceries", createdAt: now, updatedAt: now,
                           isLocked: false, shareCode: nil, deletedAt: nil, pendingSync: true,
                           accountId: user.id, onServer: false)
    }

    private func newItem(in list: ShoppingListRecord, at now: Int64) -> ShoppingItemRecord {
        ShoppingItemRecord(id: UUID().uuidString.lowercased(), listId: list.id, name: "Milk", quantity: "1",
                           isPickedUp: false, categoryId: nil, shop: nil, note: nil, createdAt: now,
                           updatedAt: now, deletedAt: nil, pendingSync: true)
    }

    // The first phone's clock is an hour ahead: its rows must not hide what the partner does next.
    func testAPartnersChangesArriveEvenWhenThisPhonesClockRunsAhead() async throws {
        let owner = try await makeUser("owner")
        let partner = try await makeUser("partner")
        let ownersPhone = try makePhone(for: owner), partnersPhone = try makePhone(for: partner)
        let anHourAhead = millis(Date().addingTimeInterval(3600))
        let list = newList(ownedBy: owner, at: anHourAhead)
        let milk = newItem(in: list, at: anHourAhead)
        try await ownersPhone.database.lists.insertListWithItems(list, items: [milk])
        let code = try await ownersPhone.share.share(listId: list.id).get()

        _ = try await partnersPhone.share.join(code: code).get()
        let partnersCopy = try await partnersPhone.database.items.itemRaw(id: milk.id)
        var renamed = try XCTUnwrap(partnersCopy)
        renamed.name = "Oat milk"
        renamed.updatedAt = millis(Date())
        renamed.pendingSync = true
        try await partnersPhone.database.items.updateItem(renamed)
        try await partnersPhone.database.lists.softDeleteList(id: list.id, now: millis(Date()))
        try await partnersPhone.engine.push().get()
        try await ownersPhone.engine.catchUp(listId: list.id).get()

        let item = try await ownersPhone.database.items.itemRaw(id: milk.id)
        let ownersList = try await ownersPhone.database.lists.listRaw(id: list.id)
        XCTAssertEqual(item?.name, "Oat milk")
        XCTAssertNotNil(ownersList?.deletedAt, "the open list screen closes on this")
    }

    func testAnExpiredTokenWithAFailedRefreshFailsTheCatchUp() async throws {
        let owner = try await makeUser("owner")
        let phone = try makePhone(for: owner)
        try await expireSession(of: owner)

        let result = try await phone.engine.catchUpAccount()

        guard case .failure = result else { return XCTFail("an unanswerable catch-up must not look like an empty account") }
    }

    func testDeletingTheAccountWithAnExpiredTokenAndAFailedRefreshFails() async throws {
        let owner = try await makeUser("owner")
        try await expireSession(of: owner)

        do {
            try await owner.auth.deleteUser()
            XCTFail("nothing was deleted, so it must not succeed")
        } catch {}

        let stillThere = SupabaseAuthRemote(client: LocalSupabase.makeClient(endpoint))
        _ = try await stillThere.signIn(email: owner.email, password: owner.password)
        try await stillThere.deleteUser()
    }

    /// Stores the session again as expired, with a refresh token the server does not know.
    private func expireSession(of user: TestUser) async throws {
        var session = try await user.client.auth.session
        session.expiresAt = Date().addingTimeInterval(-60).timeIntervalSince1970
        session.refreshToken = "not-a-refresh-token"
        try user.storage.replaceSession(with: session)
    }
}
