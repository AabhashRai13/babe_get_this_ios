import XCTest
@testable import BabeGetThis

/// Port of Android `ItemJudgeTest`.
final class ItemJudgeTests: XCTestCase {
    private let baseDay = 20_000

    private func noon(_ offset: Int) -> Int64 {
        Int64(baseDay + offset) * GotThisTestTime.day + 12 * GotThisTestTime.hour
    }

    private func days(_ offsets: Int..., category: String? = nil) -> [JudgedPurchase] {
        offsets.map { JudgedPurchase(boughtAt: noon($0), categoryId: category) }
    }

    private func judge(_ purchases: [JudgedPurchase], today: Int) -> ItemProfile {
        ItemJudge.profile(purchases, now: noon(today), in: GotThisTestTime.utc)
    }

    func testOnePurchaseIsNotRegularAndHintsByCategory() {
        let profile = judge(days(0, category: "cat-dairy-eggs"), today: 3)
        XCTAssertFalse(profile.isRegular)
        XCTAssertNil(profile.usualGapDays)
        XCTAssertEqual(profile.hintSource, .category)
        XCTAssertEqual(profile.hintWindowDays, 5)
        XCTAssertTrue(profile.showsHint)
        XCTAssertEqual(profile.hintDaysAgo, 3)
        XCTAssertEqual(profile.tripDays, [baseDay])
    }

    func testThreeWeeklyShopsAreRegular() {
        let profile = judge(days(0, 7, 14), today: 14)
        XCTAssertTrue(profile.isRegular)
        XCTAssertFalse(profile.isLapsed)
        XCTAssertEqual(profile.usualGapDays, 7)
        XCTAssertEqual(profile.hintSource, .regular)
        XCTAssertEqual(profile.hintWindowDays, 3)
        XCTAssertTrue(profile.showsHint)
        XCTAssertEqual(profile.hintDaysAgo, 0)
    }

    func testTwoShopsAreNotRegularButHaveAUsualGap() {
        let profile = judge(days(0, 7), today: 7)
        XCTAssertFalse(profile.isRegular)
        XCTAssertEqual(profile.usualGapDays, 7)
    }

    func testAPartyWeekFailsTheSpanRule() {
        XCTAssertFalse(judge(days(0, 1, 2), today: 2).isRegular)
        XCTAssertFalse(judge(days(0, 2, 4), today: 4).isRegular)
    }

    func testPurchasesJoinAShopUntilTwoDaysApart() {
        XCTAssertEqual(judge(days(0, 0), today: 0).tripDays.count, 1)
        XCTAssertEqual(judge(days(0, 1), today: 1).tripDays.count, 1)
        XCTAssertEqual(judge(days(0, 2), today: 2).tripDays.count, 2)
    }

    func testOneExtraPurchaseDoesNotBreakAWeeklyItem() {
        let profile = judge(days(0, 7, 9, 14, 21, 28, 35), today: 35)
        XCTAssertTrue(profile.isRegular)
        XCTAssertEqual(profile.usualGapDays, 7)
    }

    func testALongBreakLeavesTheItemRegularOnTheDayItIsBoughtAgain() {
        let profile = judge(days(0, 7, 14, 21, 28, 35, 95), today: 95)
        XCTAssertTrue(profile.isRegular)
        XCTAssertEqual(profile.usualGapDays, 7)
    }

    func testErraticGapsFailTheSteadyRule() {
        let profile = judge(days(0, 3, 33, 37, 77), today: 77)
        XCTAssertFalse(profile.isRegular)
        XCTAssertFalse(profile.isLapsed)
    }

    func testOnlyTheLastSevenShopsCount() {
        XCTAssertEqual(judge(days(0, 7, 14, 21, 28, 35, 42, 49, 56), today: 56).tripDays.count, 7)
        let oldOddGapLeftTheWindow = judge(days(0, 3, 33, 40, 47, 54, 61, 68, 75), today: 75)
        XCTAssertTrue(oldOddGapLeftTheWindow.isRegular)
        XCTAssertEqual(oldOddGapLeftTheWindow.usualGapDays, 7)
    }

    func testMonthlyShopsGetAHalfMonthWindow() {
        let profile = judge(days(0, 30, 60), today: 60)
        XCTAssertTrue(profile.isRegular)
        XCTAssertEqual(profile.hintWindowDays, 15)
    }

    func testAnEvenNumberOfGapsUsesTheMeanOfTheMiddleTwo() {
        let profile = judge(days(0, 7, 15), today: 15)
        XCTAssertEqual(profile.usualGapDays, 7.5)
        XCTAssertEqual(profile.hintWindowDays, 3)
        XCTAssertFalse(judge(days(0, 7, 15), today: 21).isDue)
        XCTAssertTrue(judge(days(0, 7, 15), today: 22).isDue)
    }

    func testATinyGapStillGetsAWindowOfOneDay() {
        let everyThreeDays = days(0, 3, 6, 9, 12, 15, 18)
        let profile = judge(everyThreeDays, today: 18)
        XCTAssertTrue(profile.isRegular)
        XCTAssertEqual(profile.hintWindowDays, 1)
        XCTAssertTrue(profile.showsHint)
        XCTAssertFalse(judge(everyThreeDays, today: 19).showsHint)
    }

    func testDueAndOverdueFollowTheDaysSinceTheLastShop() {
        let weekly = days(0, 7, 14)
        XCTAssertFalse(judge(weekly, today: 20).isDue)
        XCTAssertEqual(judge(weekly, today: 20).daysOverdue, 0)
        XCTAssertTrue(judge(weekly, today: 21).isDue)
        XCTAssertEqual(judge(weekly, today: 21).daysOverdue, 0)
        XCTAssertEqual(judge(weekly, today: 23).daysOverdue, 2)
    }

    func testAnItemUnboughtForMoreThanTwoAndAHalfGapsIsLapsed() {
        let weekly = days(0, 7, 14)
        XCTAssertTrue(judge(weekly, today: 31).isRegular)
        let lapsed = judge(weekly, today: 32)
        XCTAssertTrue(lapsed.isLapsed)
        XCTAssertFalse(lapsed.isRegular)
        XCTAssertFalse(lapsed.isDue)
        XCTAssertEqual(lapsed.daysOverdue, 0)
        XCTAssertEqual(lapsed.hintSource, .category)
        XCTAssertEqual(lapsed.hintWindowDays, 7)
    }

    func testTheBarbecueCase() {
        let sausages = judge(days(0, category: "cat-meat-seafood"), today: 7)
        XCTAssertFalse(sausages.showsHint)
        XCTAssertEqual(sausages.hintDaysAgo, 7)
        XCTAssertTrue(judge(days(0, category: "cat-household-cleaning"), today: 12).showsHint)
    }

    func testTheLatestPurchaseWithACategoryDecidesTheWindow() {
        let profile = judge([JudgedPurchase(boughtAt: noon(0), categoryId: "cat-clothing"),
                             JudgedPurchase(boughtAt: noon(5), categoryId: nil)], today: 10)
        XCTAssertEqual(profile.hintWindowDays, 90)
        XCTAssertEqual(profile.hintDaysAgo, 5)
        XCTAssertEqual(judge(days(0), today: 1).hintWindowDays, 7)
    }

    func testHintAgeCountsFromTheLatestPurchaseNotTheShop() {
        let profile = judge(days(0, 1, category: "cat-snacks"), today: 3)
        XCTAssertEqual(profile.daysSinceLastTrip, 3)
        XCTAssertEqual(profile.hintDaysAgo, 2)
    }

    func testPurchasesDatedTomorrowAreIgnored() {
        let profile = judge(days(0, 1), today: 0)
        XCTAssertEqual(profile.tripDays.count, 1)
        XCTAssertEqual(profile.hintDaysAgo, 0)
    }

    func testUnsortedPurchasesAreJudgedInTimeOrder() {
        XCTAssertEqual(judge(days(14, 0, 7), today: 14).tripDays, [baseDay, baseDay + 7, baseDay + 14])
    }

    func testLateEveningAndJustAfterMidnightAreOneShopOfTwoLocalDays() {
        let london = GotThisTestTime.london
        let late = GotThisTestTime.millis(2026, 6, 10, 23, 30, in: london)
        let early = late + GotThisTestTime.hour
        let profile = ItemJudge.profile([JudgedPurchase(boughtAt: late, categoryId: nil),
                                         JudgedPurchase(boughtAt: early, categoryId: nil)],
                                        now: early + GotThisTestTime.hour, in: london)
        XCTAssertEqual(profile.tripDays, [GotThisDays.epochDay(late, in: london)])
        XCTAssertEqual(profile.hintDaysAgo, 0)
    }

    func testNoPurchasesMeansNothingIsTrue() {
        let profile = judge([], today: 0)
        XCTAssertEqual(profile.tripDays, [])
        XCTAssertNil(profile.usualGapDays)
        XCTAssertFalse(profile.isRegular)
        XCTAssertFalse(profile.isLapsed)
        XCTAssertNil(profile.daysSinceLastTrip)
        XCTAssertFalse(profile.isDue)
        XCTAssertEqual(profile.hintWindowDays, 7)
        XCTAssertFalse(profile.showsHint)
        XCTAssertNil(profile.hintDaysAgo)
    }
}
