import XCTest
@testable import BabeGetThis

@MainActor
final class PebbleMascotTests: XCTestCase {
    /// A canvas has no accessibility element until it is labelled, so a label from outside is
    /// what tells a hidden mascot from one that is merely silent.
    private static let probe = "probe"

    func testTheMascotIsHiddenFromVoiceOver() {
        XCTAssertTrue(HostedView(PebbleMascot().accessibilityLabel(Self.probe)).elements.isEmpty)
        XCTAssertTrue(HostedView(PebbleDuo().accessibilityLabel(Self.probe)).elements.isEmpty)
    }

    func testTheBrandMarkStaysDecorative() {
        XCTAssertTrue(HostedView(BrandMark().accessibilityLabel(Self.probe)).elements.isEmpty)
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
