import XCTest
@testable import BabeGetThis

private enum Route: Equatable {
    case a, b, c
}

final class SheetHandoffTests: XCTestCase {
    func testWithNothingUpASheetOpensAtOnce() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a)
        XCTAssertEqual(sheets.presented, .a); XCTAssertTrue(sheets.isBusy); XCTAssertFalse(sheets.isDismissing)
    }
    func testASecondSheetWaitsForTheFirstToFinishClosing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b)
        XCTAssertNil(sheets.presented); XCTAssertEqual(sheets.pending, .b)
        XCTAssertTrue(sheets.isDismissing); XCTAssertTrue(sheets.isBusy)
        XCTAssertTrue(sheets.isRequested(.b)); XCTAssertFalse(sheets.isRequested(.a))
        sheets.didDismiss()
        XCTAssertEqual(sheets.presented, .b); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isDismissing)
    }
    func testItStaysBusyThroughTheWholeHandoff() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a)
        sheets.present(.b); XCTAssertTrue(sheets.isBusy)
        sheets.didDismiss(); XCTAssertTrue(sheets.isBusy)
    }
    func testASheetAskedForWhileAnotherIsStillSlidingAwayWaits() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.dismiss()
        sheets.present(.b)
        XCTAssertNil(sheets.presented); XCTAssertEqual(sheets.pending, .b)
        sheets.didDismiss(); XCTAssertEqual(sheets.presented, .b)
    }
    func testTheLatestRequestWins() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b); sheets.present(.c)
        sheets.didDismiss(); XCTAssertEqual(sheets.presented, .c)
    }
    func testSwipingASheetAwayOpensNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.swipedAway()
        XCTAssertTrue(sheets.isBusy, "still sliding away")
        sheets.didDismiss()
        XCTAssertNil(sheets.presented); XCTAssertFalse(sheets.isBusy)
    }
    func testCancellingForgetsTheSheetThatWasWaiting() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b); sheets.dismiss()
        sheets.didDismiss()
        XCTAssertNil(sheets.presented); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isBusy)
    }
    func testALateOrRepeatedDismissReportChangesNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b)
        sheets.didDismiss(); sheets.didDismiss()
        XCTAssertEqual(sheets.presented, .b)
    }
    func testAskingForTheSheetAlreadyUpDoesNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.a)
        XCTAssertEqual(sheets.presented, .a); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isDismissing)
    }
}
