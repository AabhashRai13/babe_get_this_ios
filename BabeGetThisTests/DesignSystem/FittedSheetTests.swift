import SwiftUI
import XCTest
@testable import BabeGetThis

final class FittedSheetTests: XCTestCase {
    func testUnmeasuredContentOpensAtMedium() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 0, maxHeight: 700), .medium)
    }
    func testShortContentGetsItsOwnHeightRoundedUp() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 189.2, maxHeight: 700), .height(190))
    }
    func testContentThatExactlyFitsIsStillFitted() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 700, maxHeight: 700), .height(700))
    }
    func testTallContentOpensLarge() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 701, maxHeight: 700), .large)
    }
    func testWithNoKnownMaximumContentIsFitted() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 2_000, maxHeight: .infinity), .height(2_000))
    }
    func testSubPointChangesAreIgnoredSoMeasuringCannotOscillate() {
        XCTAssertFalse(FittedSheetSizing.accepts(300.4, replacing: 300))
        XCTAssertTrue(FittedSheetSizing.accepts(301, replacing: 300))
        XCTAssertTrue(FittedSheetSizing.accepts(300, replacing: 0))
    }
}

@MainActor
final class SheetLayoutTests: XCTestCase {
    private func row() -> some View {
        SheetActionRow(cancel: { Button("Cancel") {}.buttonStyle(OutlinedButtonStyle()) },
                       confirm: { Button("Create") {}.buttonStyle(PrimaryButtonStyle()) })
    }
    func testActionsSitSideBySideAtStandardSizes() {
        XCTAssertEqual(size(of: row(), at: .large).height, AppMetrics.buttonHeight, accuracy: 0.5)
    }
    func testActionsStackAtAccessibilitySizes() {
        XCTAssertGreaterThanOrEqual(size(of: row(), at: .accessibility3).height, 2 * AppMetrics.buttonHeight)
    }
    func testAnIconFieldShowsItsLabelAndCounter() {
        let hosted = HostedView(IconField(systemImage: "cart", label: "Item name", counter: "60/60") { Text("Milk") })
        XCTAssertTrue(hosted.labels.contains("Item name"), "labels: \(hosted.labels)")
        XCTAssertTrue(hosted.labels.contains("60/60"), "labels: \(hosted.labels)")
        XCTAssertTrue(hosted.labels.contains("Milk"))
    }
}
