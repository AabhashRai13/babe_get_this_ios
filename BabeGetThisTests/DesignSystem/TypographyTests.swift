import XCTest
@testable import BabeGetThis

@MainActor
final class TypographyTests: XCTestCase {
    func testNavigationTitlesAreRoundedAtTheirTextStyleSize() {
        let large = NavigationBarTypography.largeTitleFont
        XCTAssertTrue(large.fontName.contains("Rounded"), large.fontName)
        XCTAssertEqual(large.pointSize, UIFont.preferredFont(forTextStyle: .largeTitle).pointSize)
        let title = NavigationBarTypography.titleFont
        XCTAssertTrue(title.fontName.contains("Rounded"), title.fontName)
        XCTAssertEqual(title.pointSize, UIFont.preferredFont(forTextStyle: .headline).pointSize)
    }
}
