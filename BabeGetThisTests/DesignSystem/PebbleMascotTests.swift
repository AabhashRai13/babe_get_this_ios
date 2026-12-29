import XCTest
@testable import BabeGetThis

@MainActor
final class PebbleMascotTests: XCTestCase {
    func testTheMascotIsHiddenFromVoiceOver() {
        XCTAssertEqual(HostedView(PebbleMascot()).labels, [])
        XCTAssertEqual(HostedView(PebbleDuo()).labels, [])
    }

    func testTheBrandMarkIsThePebblePairAndStaysDecorative() {
        XCTAssertEqual(HostedView(BrandMark()).labels, [])
    }
}
