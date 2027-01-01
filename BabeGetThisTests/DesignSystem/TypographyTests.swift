import XCTest
@testable import BabeGetThis

@MainActor
final class TypographyTests: XCTestCase {
    func testNavigationTitlesAreRoundedAtTheDefaultTextSize() {
        let large = NavigationBarTypography.largeTitleFont
        XCTAssertTrue(large.fontName.contains("Rounded"), large.fontName)
        XCTAssertEqual(large.pointSize, defaultPointSize(of: .largeTitle))
        let title = NavigationBarTypography.titleFont
        XCTAssertTrue(title.fontName.contains("Rounded"), title.fontName)
        XCTAssertEqual(title.pointSize, defaultPointSize(of: .headline))
    }

    func testNavigationTitlesKeepTheirWeights() {
        let large = NavigationBarTypography.largeTitleFont
        XCTAssertTrue(large.fontName.hasSuffix("-Bold"), large.fontName)
        let title = NavigationBarTypography.titleFont
        XCTAssertTrue(title.fontName.hasSuffix("-Semibold"), title.fontName)
    }

    private func defaultPointSize(of style: UIFont.TextStyle) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: .large)
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
    }
}
