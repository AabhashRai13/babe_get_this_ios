import XCTest
@testable import BabeGetThis

final class PebbleLookTests: XCTestCase {
    func testHappyEyesFollowTheBlink() {
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 0.12).eyes, .open(0.12))
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 1).smile, 1)
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 1).browTilt, 0)
    }

    func testJoyfulEyesSmileWhateverTheBlink() {
        XCTAssertEqual(PebbleFace(expression: .joyful, blink: 0.12).eyes, .smiling)
        XCTAssertEqual(PebbleFace(expression: .joyful, blink: 1).smile, 1)
    }

    func testSleepyEyesStayClosed() {
        XCTAssertEqual(PebbleFace(expression: .sleepy, blink: 1).eyes, .closed)
        XCTAssertEqual(PebbleFace(expression: .sleepy, blink: 1).smile, 0.4)
    }

    func testWorriedLiftsTheBrowsAndTurnsTheMouthDown() {
        let face = PebbleFace(expression: .worried, blink: 0.12)
        XCTAssertEqual(face.eyes, .open(0.12))
        XCTAssertEqual(face.browTilt, 14)
        XCTAssertEqual(face.smile, -0.5)
    }
}
