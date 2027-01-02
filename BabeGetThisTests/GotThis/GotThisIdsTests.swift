import XCTest
@testable import BabeGetThis

/// The same vectors as Android's `GotThisIdsTest` and the server's pgTAP tests: all three must agree.
final class GotThisIdsTests: XCTestCase {
    private let item = "11111111-1111-1111-1111-111111111111"
    private let user = "22222222-2222-2222-2222-222222222222"
    private var tick: String { GotThisIds.tickId(itemId: item, tickedAt: 1_793_527_200_000) }

    func testTickIdIsThePinnedHashOfItemAndTime() {
        XCTAssertEqual(tick, "ce0087de-31d1-fb82-a1e7-70abb1f8ce87")
    }

    func testPurchaseIdIsThePinnedHashOfUserAndTick() {
        XCTAssertEqual(GotThisIds.purchaseId(userId: user, tickId: tick), "c680a8ae-0383-3f3c-356c-4a16906dd012")
    }

    func testGuestPurchaseIdIsThePinnedHashOfGuestAndTick() {
        XCTAssertEqual(GotThisIds.guestPurchaseId(tickId: tick), "5ff805ee-b6fa-6688-3ae9-d990ea754c0f")
    }

    func testHoldoutNumberIsPinnedForKnownAccounts() {
        XCTAssertEqual(GotThisIds.holdoutNumber(accountId: user), 12)
        XCTAssertEqual(GotThisIds.holdoutNumber(accountId: item), 2)
    }

    func testHoldoutNumberStaysWithin0To99() {
        for _ in 0..<1000 {
            XCTAssertTrue((0...99).contains(GotThisIds.holdoutNumber(accountId: UUID().uuidString)))
        }
    }
}
