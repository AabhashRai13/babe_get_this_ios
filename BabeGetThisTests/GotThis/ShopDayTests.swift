import XCTest
@testable import BabeGetThis

/// Port of Android `ShopDayTest`. Epoch day 20_001 is a Saturday.
final class ShopDayTests: XCTestCase {
    private let now = Int64(20_001) * GotThisTestTime.day + 12 * GotThisTestTime.hour

    private func usual(daysAgo: Int...) -> Int? {
        ShopDay.usualWeekday(daysAgo.map { now - Int64($0) * GotThisTestTime.day }, now: now, in: GotThisTestTime.utc)
    }

    func testMostCommonWeekdayWins() {
        XCTAssertEqual(usual(daysAgo: 0, 7, 14, 21, 3, 10), 6)
    }

    func testScatteredWeekdaysDoNotCount() {
        XCTAssertNil(usual(daysAgo: 0, 1, 2, 3, 4))
    }

    func testFewerThanFourPurchaseDaysDoNotCount() {
        XCTAssertNil(usual(daysAgo: 0, 7, 14))
        XCTAssertNil(usual(daysAgo: 0, 0, 7, 14), "two purchases on one day count once")
        XCTAssertEqual(usual(daysAgo: 0, 0, 7, 14, 21), 6)
    }

    func testOnlyTheLast56DaysCount() {
        XCTAssertNil(usual(daysAgo: 56, 63, 70, 77, 84, 0))
        XCTAssertEqual(usual(daysAgo: 0, 7, 14, 21, 56, 63), 6)
        XCTAssertEqual(usual(daysAgo: 55, 41, 27, 13), 7)
        XCTAssertNil(usual(daysAgo: 56, 42, 28, 14))
    }

    func testATieGoesToTheEarlierWeekday() {
        XCTAssertEqual(usual(daysAgo: 0, 7, 6, 13), 6)
    }
}
