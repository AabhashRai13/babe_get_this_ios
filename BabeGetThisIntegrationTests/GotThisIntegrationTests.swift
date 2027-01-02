import XCTest
@testable import BabeGetThis

/// The purchase history between two phones and the real server functions of migration 006.
final class GotThisIntegrationTests: LocalSupabaseTestCase {
    /// Two people on one shared list, both up to date.
    private func sharedHousehold() async throws -> (mine: TestPhone, partners: TestPhone, listId: String) {
        let mine = try makePhone(for: try await makeUser("owner"))
        let partners = try makePhone(for: try await makeUser("partner"))
        let listId = try await mine.makeList("Household")
        let code = try await mine.share.share(listId: listId).get()
        _ = try await partners.share.join(code: code).get()
        return (mine, partners, listId)
    }

    private struct ServerPurchase: Decodable {
        let tick_id: String
        let deleted_at: String?
    }

    private func serverPurchases(of user: TestUser) async throws -> [ServerPurchase] {
        try await user.client.from("purchases").select("tick_id, deleted_at").execute().value
    }

    func testAPartnersTickShowsAsAHintOnMyOwnList() async throws {
        let (mine, partners, shared) = try await sharedHousehold()
        let eggs = try await partners.add("Eggs", to: shared)
        try await partners.tick(eggs)
        try await partners.sync()

        let myOwn = try await mine.makeList("Just mine")
        _ = try await mine.add("eggs", to: myOwn)
        try await mine.sync()

        let hints = try await mine.hints(on: myOwn)
        XCTAssertEqual(hints, ["eggs": 0])
    }

    func testATickAndAQuickUntickLeaveNeitherPhoneAPurchase() async throws {
        let (mine, partners, shared) = try await sharedHousehold()
        let eggs = try await mine.add("Eggs", to: shared)
        try await mine.tick(eggs)
        try await mine.sync()
        try await partners.sync()
        let afterTheTick = try await partners.boughtNames()
        XCTAssertEqual(afterTheTick, ["Eggs"])

        try await mine.untick(eggs)
        try await mine.sync()
        try await partners.sync()

        let (myPurchases, partnersPurchases) = try await (mine.boughtNames(), partners.boughtNames())
        XCTAssertEqual(myPurchases, [])
        XCTAssertEqual(partnersPurchases, [])
    }

    /// The server also records ticks of apps that send no tick time; this app's must not count as one of those.
    func testATickIsCountedOncePerPerson() async throws {
        let (mine, partners, shared) = try await sharedHousehold()
        let milk = try await mine.add("Milk", to: shared)
        try await mine.sync()
        try await mine.tick(milk)
        try await mine.sync()
        try await mine.sync()
        for phone in [mine, partners] {
            let purchases = try await serverPurchases(of: phone.user)
            XCTAssertEqual(purchases.count, 1)
        }
        let here = try await mine.boughtNames()
        XCTAssertEqual(here, ["Milk"], "the server's copy replaced this phone's instead of joining it")
    }

    func testAnItemAddedAndTickedBetweenSyncsIsCountedOnce() async throws {
        let (mine, _, shared) = try await sharedHousehold()
        try await mine.tick(try await mine.add("Bread", to: shared))
        try await mine.sync()
        let purchases = try await serverPurchases(of: mine.user)
        XCTAssertEqual(purchases.count, 1)
    }

    func testAnOfflineTickOnADeletedSharedListReachesThePartner() async throws {
        let (mine, partners, shared) = try await sharedHousehold()
        let butter = try await mine.add("Butter", to: shared)
        try await mine.sync()
        try await mine.tick(butter)
        try await mine.database.lists.softDeleteList(id: shared, now: TestPhone.now())
        try await mine.sync()
        try await partners.sync()
        let bought = try await partners.boughtNames()
        XCTAssertEqual(bought, ["Butter"])
    }

    func testClearingMyHistoryLeavesMyPartnersAlone() async throws {
        let (mine, partners, shared) = try await sharedHousehold()
        try await mine.tick(try await mine.add("Milk", to: shared))
        try await mine.sync()
        try await partners.sync()
        let mySecondPhone = try makePhone(for: mine.user)
        try await mySecondPhone.sync()
        let before = try await mySecondPhone.boughtNames()
        XCTAssertEqual(before, ["Milk"])

        _ = await mine.history.clearPurchaseHistory(ownerId: mine.user.id)
        try await mine.sync()
        try await mySecondPhone.sync()
        try await partners.sync()

        let (onMine, onMySecond, onPartners) = try await (
            mine.boughtNames(), mySecondPhone.boughtNames(), partners.boughtNames())
        XCTAssertEqual(onMine, [])
        XCTAssertEqual(onMySecond, [])
        XCTAssertEqual(onPartners, ["Milk"])
    }

    func testAGuestsHistoryMovesIntoTheAccountOnce() async throws {
        let phone = try makePhone(for: try await makeUser("guest"))
        let now = TestPhone.now()
        try await phone.database.lists.insertList(ShoppingListRecord(id: UUID().uuidString.lowercased(), name: "Guest", createdAt: now, updatedAt: now))
        let guestList = try await phone.database.lists.guestListIds()
        try await phone.tick(try await phone.add("Tea", to: try XCTUnwrap(guestList.first)))

        _ = try await phone.engine.claimDeviceLists(userId: phone.user.id).get()
        try await phone.sync()
        try await phone.sync()

        let onServer = try await serverPurchases(of: phone.user)
        XCTAssertEqual(onServer.count, 1)
        let secondPhone = try makePhone(for: phone.user)
        try await secondPhone.sync()
        let (here, there) = try await (phone.boughtNames(), secondPhone.boughtNames())
        XCTAssertEqual(here, ["Tea"])
        XCTAssertEqual(there, ["Tea"])
    }

    func testOnlyOneOfTwoPhonesWinsTheWeek() async throws {
        let user = try await makeUser("owner")
        let (first, second) = try await (
            user.gotThisRemote.claimRunningLowWeek("2027-W01"), user.gotThisRemote.claimRunningLowWeek("2027-W01"))
        let nextWeek = try await user.gotThisRemote.claimRunningLowWeek("2027-W02")
        XCTAssertEqual([first, second, nextWeek], [true, false, true])
    }
}
