import XCTest
@testable import BabeGetThis

/// The judging cases of Android's `GotThisRepositoryTest`, without a database.
final class PurchaseHistoryTests: XCTestCase {
    private let now = GotThisTestTime.now
    private let utc = GotThisTestTime.utc

    private func buy(_ name: String, daysAgo: Int..., category: String? = nil) -> [HistoryPurchase] {
        daysAgo.map {
            HistoryPurchase(name: name, itemKey: ItemKey.of(name), categoryId: category,
                            boughtAt: now - Int64($0) * GotThisTestTime.day)
        }
    }

    private func hints(_ purchases: [HistoryPurchase], on names: [String], muted: Set<String> = []) -> [String: BoughtHint] {
        PurchaseHistory(purchases).hints(for: names.map { ListedItem(id: "i-\($0)", name: $0) }, mutedKeys: muted, now: now, in: utc)
    }

    private func due(_ purchases: [HistoryPurchase], unticked: [String] = [], muted: Set<String> = [],
                     inDays days: Int = 0) -> [UsualItem] {
        PurchaseHistory(purchases).due(untickedNames: unticked, mutedKeys: muted,
                                       at: now + Int64(days) * GotThisTestTime.day, in: utc)
    }

    // MARK: - Hints

    func testAnItemBoughtTwoDaysAgoInAShortLifeCategoryShowsAHint() {
        let found = hints(buy("milk", daysAgo: 2, category: "cat-dairy-eggs"), on: ["milk"])
        XCTAssertEqual(found, ["i-milk": BoughtHint(itemId: "i-milk", daysAgo: 2, source: .category, canonicalKey: "milk")])
    }

    func testSixDaysAgoIsOutsideThatWindow() {
        XCTAssertEqual(hints(buy("milk", daysAgo: 6, category: "cat-dairy-eggs"), on: ["milk"]), [:])
    }

    func testATypoFindsPurchasesStoredUnderTheRightSpelling() {
        let found = hints(buy("banana", daysAgo: 1, category: "cat-fruits-vegetables"), on: ["bannana"])
        XCTAssertEqual(found["i-bannana"]?.daysAgo, 1)
        XCTAssertEqual(found["i-bannana"]?.canonicalKey, "banana")
    }

    func testAWeeklyRegularGetsTheRegularSource() {
        let found = hints(buy("eggs", daysAgo: 1, 8, 15, 22), on: ["eggs"])
        XCTAssertEqual(found["i-eggs"]?.source, .regular)
        XCTAssertEqual(found["i-eggs"]?.daysAgo, 1)
    }

    func testAMuteOnAnyKeyOfTheGroupHidesTheHint() {
        let purchases = buy("banana", daysAgo: 1, 2) + buy("bannana", daysAgo: 1)
        XCTAssertEqual(hints(purchases, on: ["banana"], muted: ["bannana"]), [:])
        XCTAssertEqual(hints(purchases, on: ["banana"]).count, 1)
    }

    func testAnItemNeverBoughtHasNoHint() {
        XCTAssertEqual(hints(buy("milk", daysAgo: 1), on: ["coconut milk"]), [:])
        XCTAssertEqual(hints([], on: ["milk"]), [:])
    }

    // MARK: - Usuals

    func testDueItemsCarryTheLatestNameAndCategoryMostOverdueFirst() {
        let usuals = due(buy("Eggs", daysAgo: 21, 14, 7, category: "cat-dairy-eggs")
                         + buy("Eggs", daysAgo: 6, category: "cat-other")
                         + buy("Rice", daysAgo: 28, 21, 14, category: "cat-pantry-dry-goods")
                         + buy("Tea", daysAgo: 20, 13, 6))
        XCTAssertEqual(usuals.map(\.name), ["Rice", "Eggs"])
        XCTAssertEqual(usuals.first?.daysOverdue, 7)
        XCTAssertEqual(usuals.last?.categoryId, "cat-other")
    }

    func testANearSpellingAlreadyOnAListRemovesTheUsual() {
        let purchases = buy("banana", daysAgo: 21, 14, 7) + buy("Eggs", daysAgo: 21, 14, 7)
        XCTAssertEqual(due(purchases, unticked: ["bannana"]).map(\.name), ["Eggs"])
    }

    func testAMutedGroupIsNotAUsual() {
        let purchases = buy("Rice", daysAgo: 21, 14, 7) + buy("Eggs", daysAgo: 21, 14, 7)
        XCTAssertEqual(due(purchases, muted: ["rice"]).map(\.name), ["Eggs"])
    }

    func testTheNameComesFromTheCanonicalKeyNotALaterTypo() {
        let usuals = due(buy("Banana", daysAgo: 28, 21, 14, category: "cat-fruit")
                         + buy("bannana", daysAgo: 7, category: "cat-other"))
        XCTAssertEqual(usuals.map(\.name), ["Banana"])
        XCTAssertEqual(usuals.first?.categoryId, "cat-fruit")
    }

    func testLookingAheadFindsWhatIsDueByThen() {
        let purchases = buy("Tea", daysAgo: 20, 13, 6) + buy("Eggs", daysAgo: 21, 14, 7)
        XCTAssertEqual(due(purchases).map(\.name), ["Eggs"])
        XCTAssertEqual(due(purchases, inDays: 1).map(\.name).sorted(), ["Eggs", "Tea"])
    }

    // MARK: - Predictions

    func testAPredictionIsScoredOverTheWholeGroup() {
        let history = PurchaseHistory(buy("banana", daysAgo: 21, 14, 7) + buy("bannana", daysAgo: 0))
        XCTAssertEqual(history.predictionError(forKey: "bannana", now: now, in: utc), 0)
        XCTAssertNil(history.predictionError(forKey: "kiwi", now: now, in: utc))
    }

    func testPurchasesDatedAfterNowAreNotScored() {
        let history = PurchaseHistory(buy("eggs", daysAgo: 21, 14, 7, -3))
        XCTAssertNil(history.predictionError(forKey: "egg", now: now, in: utc))
    }

    // MARK: - Size

    func testFiveThousandPurchasesAreJudgedInUnderAHundredMilliseconds() {
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        let names = (0..<200).map { "\(letters[$0 % 26])\(letters[$0 / 26])\(letters[($0 * 7) % 26]) item \(letters[$0 % 13])" }
        let purchases = names.flatMap { name in
            (0..<25).map { HistoryPurchase(name: name, itemKey: ItemKey.of(name), categoryId: nil,
                                           boughtAt: now - Int64($0 * 7) * GotThisTestTime.day) }
        }
        let list = names.prefix(30).map { ListedItem(id: $0, name: $0) }

        let taken = ContinuousClock().measure {
            _ = PurchaseHistory(purchases).hints(for: Array(list), mutedKeys: [], now: now, in: utc)
        }
        XCTAssertLessThan(taken, .milliseconds(100))
    }
}
