import UIKit
import XCTest
@testable import BabeGetThis

final class ThemeTests: XCTestCase {
    func testEveryColorAssetExistsInLightAndDark() {
        for name in AppColors.assetNames {
            let color = UIColor(named: name, in: .main, compatibleWith: nil)
            XCTAssertNotNil(color, "missing colour asset \(name)")
            let light = color?.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = color?.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            XCTAssertNotEqual(light, dark, "\(name) has no dark variant")
        }
    }

    func testFixedColorAssetsExistAndMatchAndroidInBothModes() {
        let expected: [String: (CGFloat, CGFloat, CGFloat)] = [
            "SwipeDelete": (0xE5, 0x39, 0x35), "SwipeComplete": (0x43, 0xA0, 0x47), "OnSwipe": (0xFF, 0xFF, 0xFF),
            "PebbleSlate": (0x5E, 0x7B, 0x87), "PebbleCream": (0xF3, 0xED, 0xE1), "PebblePupil": (0x17, 0x24, 0x2E),
            "PebbleBlush": (0xE8, 0x9B, 0x9B), "PebbleEye": (0xFF, 0xFF, 0xFF),
            "PebbleBody": (0x6D, 0x87, 0x94), "PebbleBodyDeep": (0x52, 0x6D, 0x7A),
            "PebbleMist": (0xA4, 0xB5, 0xBD), "PebbleMistDeep": (0x87, 0x9B, 0xA5),
            "PebbleOutline": (0xF5, 0xF2, 0xEB), "PebbleFoot": (0x41, 0x59, 0x67),
        ]
        XCTAssertEqual(Set(AppColors.fixedAssetNames), Set(expected.keys))
        for name in AppColors.fixedAssetNames {
            let color = UIColor(named: name, in: .main, compatibleWith: nil)
            XCTAssertNotNil(color, "missing colour asset \(name)")
            for style in [UIUserInterfaceStyle.light, .dark] {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                color?.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
                let want = expected[name]!
                XCTAssertEqual(r * 255, want.0, accuracy: 0.5, "\(name) red")
                XCTAssertEqual(g * 255, want.1, accuracy: 0.5, "\(name) green")
                XCTAssertEqual(b * 255, want.2, accuracy: 0.5, "\(name) blue")
            }
        }
    }

    // Android's theme sets no error colours, so Compose uses the Material 3 baseline.
    func testErrorColorsAreTheMaterial3Baseline() {
        let expected: [String: [UIUserInterfaceStyle: (CGFloat, CGFloat, CGFloat)]] = [
            "Error": [.light: (0xB3, 0x26, 0x1E), .dark: (0xF2, 0xB8, 0xB5)],
            "OnError": [.light: (0xFF, 0xFF, 0xFF), .dark: (0x60, 0x14, 0x10)],
        ]
        for (name, styles) in expected {
            let color = UIColor(named: name, in: .main, compatibleWith: nil)
            XCTAssertNotNil(color, "missing colour asset \(name)")
            for (style, want) in styles {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                color?.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
                XCTAssertEqual(r * 255, want.0, accuracy: 0.5, "\(name) red")
                XCTAssertEqual(g * 255, want.1, accuracy: 0.5, "\(name) green")
                XCTAssertEqual(b * 255, want.2, accuracy: 0.5, "\(name) blue")
            }
        }
    }

    func testShadowIsBlackInLightAndClearInDark() throws {
        let shadow = try XCTUnwrap(UIColor(named: "Shadow", in: .main, compatibleWith: nil))
        var white: CGFloat = 0, alpha: CGFloat = 0
        shadow.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getWhite(&white, alpha: &alpha)
        XCTAssertEqual(white, 0)
        XCTAssertEqual(alpha, 1)
        shadow.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
        XCTAssertEqual(alpha, 0)
    }

    // Expected values are java.lang.String.hashCode() results.
    func testJavaHashCodeMatchesJVM() {
        XCTAssertEqual(javaHashCode(""), 0)
        XCTAssertEqual(javaHashCode("hello"), 99_162_322)
        XCTAssertEqual(javaHashCode("polygenelubricants"), Int32.min)
    }

    func testListAccentMatchesAndroidIndex() {
        XCTAssertEqual(ListAccent(listId: "hello").index, 2)            // 99162322 % 8
        XCTAssertEqual(ListAccent(listId: "polygenelubricants").index, 0) // abs(MIN_VALUE) % 8 on the JVM
        for id in ["a", "list-1", UUID().uuidString] {
            XCTAssertTrue((0..<ListAccent.count).contains(ListAccent(listId: id).index))
        }
    }
}
