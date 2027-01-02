import UIKit
import XCTest
@testable import BabeGetThis

/// APP-04: the launch screen is iOS's own (spec D8), the app icon art on the app background.
final class LaunchScreenTests: XCTestCase {
    func testLaunchShowsTheIconArtOnTheAppBackground() throws {
        let launch = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        let background = try XCTUnwrap(UIColor(named: try XCTUnwrap(launch["UIColorName"] as? String), in: .main, compatibleWith: nil))
        assertRGB(background.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)), 0xF7F3EC, "light background")
        assertRGB(background.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)), 0x121212, "dark background")

        let imageName = try XCTUnwrap(launch["UIImageName"] as? String)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let image = try XCTUnwrap(UIImage(named: imageName, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: style)))
            XCTAssertEqual(image.size, CGSize(width: 160, height: 160))
            XCTAssertEqual(image.pixel(atFraction: CGPoint(x: 0, y: 0))?.alpha, 0, "the corner is cut away")
            XCTAssertEqual(image.pixel(atFraction: CGPoint(x: 0.5, y: 0.5))?.alpha, 255, "the centre is drawn")
        }
    }

    private func assertRGB(_ color: UIColor, _ hex: Int, _ message: String,
                           file: StaticString = #filePath, line: UInt = #line) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertEqual(r * 255, CGFloat((hex >> 16) & 0xFF), accuracy: 0.5, "\(message) red", file: file, line: line)
        XCTAssertEqual(g * 255, CGFloat((hex >> 8) & 0xFF), accuracy: 0.5, "\(message) green", file: file, line: line)
        XCTAssertEqual(b * 255, CGFloat(hex & 0xFF), accuracy: 0.5, "\(message) blue", file: file, line: line)
    }
}
