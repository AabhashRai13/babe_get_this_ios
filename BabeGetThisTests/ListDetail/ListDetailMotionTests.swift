import SwiftUI
import XCTest
@testable import BabeGetThis

final class ListDetailMotionTests: XCTestCase {
    func testTheTickPopsAndTheRowSpringsWhenMotionIsAllowed() {
        XCTAssertEqual(ListDetailMotion.tickPeakScale(reduceMotion: false), 1.15)
        XCTAssertEqual(ListDetailMotion.tickPop(reduceMotion: false),
                       .interpolatingSpring(stiffness: 1500, damping: 2 * 0.5 * sqrt(1500)))
        XCTAssertEqual(ListDetailMotion.rowMove(reduceMotion: false),
                       .interpolatingSpring(stiffness: 400, damping: 2 * sqrt(400)))
    }

    func testUnderReduceMotionTheTickDoesNotScaleAndTheRowDoesNotTravel() {
        XCTAssertEqual(ListDetailMotion.tickPeakScale(reduceMotion: true), 1)
        XCTAssertNil(ListDetailMotion.tickPop(reduceMotion: true))
        XCTAssertNil(ListDetailMotion.rowMove(reduceMotion: true))
    }

    func testTheColourChangeFadesEitherWay() {
        XCTAssertEqual(ListDetailMotion.tickFade(reduceMotion: true), .easeOut(duration: 0.22))
        XCTAssertEqual(ListDetailMotion.tickFade(reduceMotion: false), .easeOut(duration: 0.22))
    }

    func testTheErrorSnackbarSlidesInUnlessMotionIsReduced() {
        XCTAssertEqual(ListDetailMotion.snackbarSlideEdge(reduceMotion: false), .bottom)
        XCTAssertNil(ListDetailMotion.snackbarSlideEdge(reduceMotion: true))
    }
}
