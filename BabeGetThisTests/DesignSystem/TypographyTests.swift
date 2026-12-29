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

    func testNavigationTitlesKeepTheirWeights() {
        let large = NavigationBarTypography.largeTitleFont
        XCTAssertTrue(large.fontName.hasSuffix("-Bold"), large.fontName)
        let title = NavigationBarTypography.titleFont
        XCTAssertTrue(title.fontName.hasSuffix("-Semibold"), title.fontName)
    }

    func testNavigationTitlesFollowStandardTextSizes() {
        assertTitleSizes(at: .large, matchTextStylesAt: .large)
    }

    func testNavigationTitlesStopGrowingAtTheLargestStandardTextSize() {
        assertTitleSizes(at: .accessibilityExtraExtraExtraLarge, matchTextStylesAt: .extraExtraExtraLarge)
    }

    private func assertTitleSizes(at category: UIContentSizeCategory,
                                  matchTextStylesAt expected: UIContentSizeCategory,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(NavigationBarTypography.largeTitleFont(for: category).pointSize,
                       pointSize(of: .largeTitle, at: expected), file: file, line: line)
        XCTAssertEqual(NavigationBarTypography.titleFont(for: category).pointSize,
                       pointSize(of: .headline, at: expected), file: file, line: line)
    }

    private func pointSize(of style: UIFont.TextStyle, at category: UIContentSizeCategory) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
    }
}
