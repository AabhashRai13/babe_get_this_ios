import XCTest
@testable import BabeGetThis

/// Port of Android `DaysTest`.
final class GotThisDaysTests: XCTestCase {
    private let utc = GotThisTestTime.utc
    private let london = GotThisTestTime.london

    func testPinnedInstantIsASunday() {
        XCTAssertEqual(GotThisDays.weekday(GotThisDays.epochDay(1_793_527_200_000, in: utc)), 7)
    }

    func testEpochDayZeroIsAThursday() {
        XCTAssertEqual(GotThisDays.weekday(0), 4)
    }

    func testMondayIsWeek46Of2026() {
        let monday = GotThisTestTime.millis(2026, 11, 9, 12)
        XCTAssertEqual(GotThisDays.isoWeek(monday, in: utc), "2026-W46")
        XCTAssertEqual(GotThisDays.weekday(GotThisDays.epochDay(monday, in: utc)), 1)
    }

    func testNewYearsDay2027BelongsToWeek53Of2026() {
        XCTAssertEqual(GotThisDays.isoWeek(GotThisTestTime.millis(2027, 1, 1, 12), in: utc), "2026-W53")
    }

    func testEndOfDecember2024BelongsToWeek1Of2025() {
        XCTAssertEqual(GotThisDays.isoWeek(GotThisTestTime.millis(2024, 12, 30, 12), in: utc), "2025-W01")
    }

    func testWeekNumberIsZeroPadded() {
        XCTAssertEqual(GotThisDays.isoWeek(GotThisTestTime.millis(2026, 1, 1, 12), in: utc), "2026-W01")
    }

    func testWeekStaysAsciiWhateverThePhonesLanguage() {
        let week = GotThisDays.isoWeek(GotThisTestTime.millis(2026, 11, 9, 12), in: utc)
        XCTAssertTrue(week.allSatisfy(\.isASCII))
        XCTAssertEqual(week, "2026-W46")
    }

    func testDaysEitherSideOfTheLondonSpringChangeAreConsecutive() {
        let before = GotThisDays.epochDay(GotThisTestTime.millis(2026, 3, 28, 23, 30), in: london)
        let after = GotThisDays.epochDay(GotThisTestTime.millis(2026, 3, 29, 0, 30), in: london)
        XCTAssertEqual(after, before + 1)
    }

    func testMillisAtHourLandsOnTheRequestedHourAcrossBothLondonChanges() {
        for noon in [GotThisTestTime.millis(2026, 3, 28, 12), GotThisTestTime.millis(2026, 3, 29, 12),
                     GotThisTestTime.millis(2026, 3, 30, 12), GotThisTestTime.millis(2026, 10, 25, 12)] {
            let day = GotThisDays.epochDay(noon, in: london)
            let evening = GotThisDays.millis(onDay: day, atHour: 18, in: london)
            XCTAssertEqual(GotThisTestTime.localHour(of: evening, in: london), 18)
            XCTAssertEqual(GotThisDays.epochDay(evening, in: london), day)
        }
    }

    func testTimesBefore1970FloorToTheDayBefore() {
        XCTAssertEqual(GotThisDays.epochDay(-1, in: utc), -1)
        XCTAssertEqual(GotThisDays.weekday(-1), 3)
        XCTAssertEqual(GotThisDays.weekday(-4), 7)
    }
}
