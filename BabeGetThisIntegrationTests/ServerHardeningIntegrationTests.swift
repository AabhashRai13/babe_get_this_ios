import Supabase
import XCTest
@testable import BabeGetThis

/// Migrations 007 to 009, through the app's own remotes.
final class ServerHardeningIntegrationTests: LocalSupabaseTestCase {
    /// What an app sends after a failed token refresh: a call signed with the public key only.
    private func publicKeyClient() -> SupabaseClient { LocalSupabase.makeClient(endpoint) }

    // MARK: - 007

    func testDeletingAnAccountWithThePublicKeyIsRefused() async throws {
        await assertPostgrestError("42501", "delete_user without a user") {
            try await self.publicKeyClient().rpc("delete_user").execute()
        }
    }

    func testDeletingTheAccountTwiceIsHarmless() async throws {
        let user = try await makeUser()

        try await user.auth.deleteUser()
        try await user.auth.deleteUser()
    }

    // MARK: - 008

    func testAnAccountRunsOutOfWrongShareCodesAndOthersDoNot() async throws {
        let owner = try await makeUser("owner")
        let guesser = try await makeUser("guesser")
        let partner = try await makeUser("partner")
        let list = try await create(newList("Shared", by: owner, shareCode: newShareCode()), by: owner)
        let code = try XCTUnwrap(list.shareCode)

        for _ in 0..<10 {
            let joined = try await guesser.remote.joinListByCode("ZZZZ00")
            XCTAssertNil(joined)
        }

        for attempt in ["ZZZZ00", code] {
            do {
                _ = try await guesser.remote.joinListByCode(attempt)
                XCTFail("\(attempt) should be refused, right or wrong")
            } catch {
                XCTAssertTrue(error is TooManyJoinAttempts, "\(error)")
            }
        }
        let joined = try await partner.remote.joinListByCode(code)
        XCTAssertEqual(joined, list.id)
    }

    func testGuessesSentTogetherAreAllCounted() async throws {
        let guesser = try await makeUser("guesser")

        let refused = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    do {
                        _ = try await guesser.remote.joinListByCode("ZZZZ00")
                        return false
                    } catch is TooManyJoinAttempts {
                        return true
                    }
                }
            }
            return try await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }

        XCTAssertEqual(refused, 10)
    }

    // The unique constraint used to answer "duplicate key" exactly when another list had the code.
    func testGivingAListSomeoneElsesCodeTellsNothing() async throws {
        let owner = try await makeUser("owner")
        let guesser = try await makeUser("guesser")
        let victim = try await create(newList("Shared", by: owner, shareCode: newShareCode()), by: owner)
        let code = try XCTUnwrap(victim.shareCode)
        let own = try await create(newList("Own", by: guesser), by: guesser)

        let byUpdate = try await guesser.remote.setShareCode(listId: own.id, code: code)
        var another = newList("Another", by: guesser)
        another.shareCode = code
        let byInsert = try await create(another, by: guesser)

        XCTAssertNotNil(byUpdate)
        XCTAssertNotEqual(byUpdate, code)
        XCTAssertNotEqual(byInsert.shareCode, code)
    }

    func testAPushNeverChangesTheCodeOfASharedList() async throws {
        let owner = try await makeUser("owner")
        let list = try await create(newList("Shared", by: owner, shareCode: newShareCode()), by: owner)

        try await owner.remote.upsertLists([list])

        let stored = try await owner.remote.fetchList(listId: list.id, sinceIso: nil)
        XCTAssertEqual(stored.first?.shareCode, list.shareCode)
    }

    func testRightCodesAreNeverCounted() async throws {
        let owner = try await makeUser("owner")
        let partner = try await makeUser("partner")
        let list = try await create(newList("Shared", by: owner, shareCode: newShareCode()), by: owner)
        let code = try XCTUnwrap(list.shareCode)

        for _ in 0..<12 {
            let joined = try await partner.remote.joinListByCode(code)
            XCTAssertEqual(joined, list.id)
        }
    }

    // MARK: - 009 (who can read what is RowLevelSecurityIntegrationTests)

    func testAMemberReadsEveryListTheyAreOnAndNoOther() async throws {
        let owner = try await makeUser("owner")
        let partner = try await makeUser("partner")
        let solo = try await create(newList("Solo", by: owner), by: owner)
        let shared = try await sharedList("Shared", owner: owner, partner: partner)
        let soap = newItem("Soap", in: solo), milk = newItem("Milk", in: shared)
        try await owner.remote.upsertItems([soap, milk])

        let ownersLists = try await owner.remote.fetchAllLists()
        let ownersItems = try await owner.remote.fetchAccountItems(sinceIso: nil)
        let partnersLists = try await partner.remote.fetchAllLists()
        let partnersItems = try await partner.remote.fetchAccountItems(sinceIso: nil)

        XCTAssertEqual(Set(ownersLists.map(\.id)), [solo.id, shared.id])
        XCTAssertEqual(Set(ownersItems.map(\.id)), [soap.id, milk.id])
        XCTAssertEqual(partnersLists.map(\.id), [shared.id])
        XCTAssertEqual(partnersItems.map(\.id), [milk.id])
    }

    // MARK: - What the app relies on

    func testAPushReturnsTheServersTimeForEveryRow() async throws {
        let owner = try await makeUser("owner")
        let list = try await create(newList("Weekly", by: owner), by: owner)
        let milk = newItem("Milk", in: list)

        let inserted = try await owner.remote.fetchLists(ids: [list.id])
        let items = try await owner.remote.upsertItems([milk])
        let updated = try await owner.remote.upsertLists([list])

        let storedList = try await owner.remote.fetchList(listId: list.id, sinceIso: nil)
        let storedItems = try await owner.remote.fetchItems(listId: list.id, sinceIso: nil)
        XCTAssertEqual(inserted.map(\.id), [list.id])
        XCTAssertEqual(updated.map(\.updatedAt), storedList.compactMap(\.updatedAt))
        XCTAssertEqual(items.map(\.updatedAt), storedItems.compactMap(\.updatedAt))
    }

    func testClearingThePurchaseHistoryEmptiesOnlyTheCallersOwn() async throws {
        let owner = try await makeUser("owner")
        let partner = try await makeUser("partner")
        let list = try await sharedList("Household", owner: owner, partner: partner)
        var milk = newItem("Milk", in: list)
        try await owner.remote.upsertItems([milk])
        milk.isPickedUp = true
        try await owner.remote.upsertItems([milk])
        let before = try await purchases(of: owner)
        XCTAssertEqual(before, ["Milk"])

        try await SupabasePurchaseHistoryRemote(client: owner.client).clearPurchaseHistory()

        let ownersLeft = try await purchases(of: owner)
        let partnersLeft = try await purchases(of: partner)
        XCTAssertEqual(ownersLeft, [])
        XCTAssertEqual(partnersLeft, ["Milk"])
    }

    private func purchases(of user: TestUser) async throws -> [String] {
        struct Purchase: Decodable { let name: String }
        let rows: [Purchase] = try await user.client.from("purchases").select("name").execute().value
        return rows.map(\.name)
    }
}
