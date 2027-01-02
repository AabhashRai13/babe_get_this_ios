import XCTest
@testable import BabeGetThis

/// Port of Android `PredictionScoringTest`.
final class PredictionScoringTests: XCTestCase {
    private func score(_ offsets: Int...) -> Int? {
        let purchases = offsets.map {
            JudgedPurchase(boughtAt: Int64(20_000 + $0) * GotThisTestTime.day + 12 * GotThisTestTime.hour, categoryId: nil)
        }
        return ItemJudge.scoreLatestTrip(purchases, in: GotThisTestTime.utc)
    }

    func testTheErrorIsTheDayBoughtMinusTheDayPredicted() {
        XCTAssertEqual(score(0, 7, 14, 21), 0)
        XCTAssertEqual(score(0, 7, 14, 23), 2)
        XCTAssertEqual(score(0, 7, 14, 19), -2)
    }

    func testALapsedItemIsStillScored() {
        XCTAssertEqual(score(0, 7, 14, 74), 53)
    }

    func testWithoutAForecastNothingIsScored() {
        XCTAssertNil(score(0, 7, 14), "fewer than three earlier shops")
        XCTAssertNil(score(0, 7, 14, 15), "joins the last shop")
        XCTAssertNil(score(), "no purchases")
        XCTAssertNil(score(0, 3, 33, 37, 77, 90), "irregular")
    }

    func testThePredictedDayRoundsHalfUp() {
        XCTAssertEqual(score(0, 7, 15, 24), 1)
        XCTAssertEqual(score(0, 7, 15, 23), 0)
    }

    func testPurchasesAreTakenInTimeOrder() {
        XCTAssertEqual(score(21, 0, 14, 7), 0)
    }
}
