import XCTest
@testable import BabeGetThis

final class TickMomentTests: XCTestCase {
    func testTheFirstTapShowsTheOppositeOfWhatIsStored() {
        let moment = TickMoment(stored: false)
        XCTAssertFalse(moment.origin)
        XCTAssertTrue(moment.shown)
        XCTAssertFalse(moment.isBackAtOrigin)
    }

    func testASecondTapGoesBackToTheOrigin() {
        var moment = TickMoment(stored: false)
        moment.tapAgain()
        XCTAssertFalse(moment.shown)
        XCTAssertTrue(moment.isBackAtOrigin)
    }

    func testOnlyAChangedStoredValueConfirms() {
        let ticked = TickMoment(stored: false)
        XCTAssertTrue(ticked.isConfirmed(byStored: true))
        XCTAssertFalse(ticked.isConfirmed(byStored: false))
        var backAgain = ticked
        backAgain.tapAgain()
        XCTAssertFalse(backAgain.isConfirmed(byStored: false), "a stale stored value looks the same as a confirmed one")
    }
}
