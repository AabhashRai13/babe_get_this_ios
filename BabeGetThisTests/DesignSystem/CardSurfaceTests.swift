import XCTest
@testable import BabeGetThis

final class CardSurfaceTests: XCTestCase {
    func testElevationValues() {
        XCTAssertEqual(Elevation.flat.shadowOpacity, 0)
        XCTAssertEqual(Elevation.card.shadowOpacity, 0.08)
        XCTAssertEqual(Elevation.card.shadowRadius, 6)
        XCTAssertEqual(Elevation.card.shadowY, 2)
        XCTAssertEqual(Elevation.raised.shadowOpacity, 0.14)
        XCTAssertEqual(Elevation.raised.shadowRadius, 10)
        XCTAssertEqual(Elevation.raised.shadowY, 4)
    }
}
