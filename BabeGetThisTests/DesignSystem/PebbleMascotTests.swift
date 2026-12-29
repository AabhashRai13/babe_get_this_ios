import XCTest
@testable import BabeGetThis

@MainActor
final class PebbleMascotTests: XCTestCase {
    func testTheMascotIsHiddenFromVoiceOver() {
        XCTAssertTrue(HostedView(PebbleMascot()).elements.isEmpty)
        XCTAssertTrue(HostedView(PebbleDuo()).elements.isEmpty)
    }

    func testTheBrandMarkIsThePebblePairAndStaysDecorative() {
        XCTAssertTrue(HostedView(BrandMark()).elements.isEmpty)
    }

    func testReduceMotionHoldsTheRestingPoseWhateverTheTime() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        for offset in [-5.0, 0, 2.5, 3600] {
            let now = start.addingTimeInterval(offset)
            XCTAssertEqual(PebbleStage.elapsed(at: now, since: start, reduceMotion: true), 0)
        }
    }

    func testTheClockRunsFromTheStartAndNeverBackwards() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertEqual(PebbleStage.elapsed(at: start.addingTimeInterval(2.5), since: start, reduceMotion: false), 2.5)
        XCTAssertEqual(PebbleStage.elapsed(at: start.addingTimeInterval(-5), since: start, reduceMotion: false), 0)
    }
}
