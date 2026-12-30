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

    func testFixedColorAssetsExistWithOneValueInBothModes() {
        let expected: [String: (CGFloat, CGFloat, CGFloat)] = [
            "SwipeDelete": (0xE5, 0x39, 0x35), "SwipeComplete": (0x43, 0xA0, 0x47), "OnSwipe": (0xFF, 0xFF, 0xFF),
            "Blush": (0xE8, 0x9B, 0x9B),
            "PebbleSlate": (0x5E, 0x7B, 0x87), "PebbleCream": (0xF3, 0xED, 0xE1), "PebblePupil": (0x17, 0x24, 0x2E),
            "PebbleBlush": (0xE8, 0x9B, 0x9B), "PebbleEye": (0xFF, 0xFF, 0xFF),
            "PebbleBody": (0x6D, 0x87, 0x94), "PebbleBodyDeep": (0x52, 0x6D, 0x7A),
            "PebbleMist": (0xA4, 0xB5, 0xBD), "PebbleMistDeep": (0x87, 0x9B, 0xA5),
            "PebbleOutline": (0xF5, 0xF2, 0xEB), "PebbleFoot": (0x41, 0x59, 0x67),
            "PebbleTick": (0x5F, 0x8B, 0x85),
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

    func testTheLightPaletteIsWarm() {
        let expected: [String: Int] = [
            "Background": 0xF7F3EC, "Surface": 0xF7F3EC, "SurfaceContainerLow": 0xFFFDFA,
            "SurfaceContainer": 0xEFEAE2, "SurfaceContainerHigh": 0xE8E2D9, "SurfaceContainerHighest": 0xDFD8CD,
            "Outline": 0xD8D0C4, "TextSecondary": 0x666666,
            "BlushContainer": 0xF6DADA, "OnBlushContainer": 0x8A4B4B,
        ]
        for (name, hex) in expected { XCTAssertEqual(Self.hex(name, .light), hex, name) }
        XCTAssertEqual(Self.hex("BlushContainer", .dark), 0x4A2E2E)
        XCTAssertEqual(Self.hex("OnBlushContainer", .dark), 0xF1C4C4)
        XCTAssertEqual(Self.hex("Background", .dark), 0x121212)
    }

    func testSecondaryTextReadsOnTheBackgroundAndOnCards() {
        for surface in ["Background", "SurfaceContainerLow"] {
            XCTAssertGreaterThanOrEqual(Self.contrast("TextSecondary", on: surface, .light), 4.5, surface)
        }
    }

    func testBlushBadgeTextReadsOnItsContainerInBothModes() {
        XCTAssertGreaterThanOrEqual(Self.contrast("OnBlushContainer", on: "BlushContainer", .light), 4.5)
        XCTAssertGreaterThanOrEqual(Self.contrast("OnBlushContainer", on: "BlushContainer", .dark), 4.5)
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

    private static func hex(_ name: String, _ style: UIUserInterfaceStyle) -> Int? {
        guard let color = UIColor(named: name, in: .main, compatibleWith: nil) else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) }
    }

    /// WCAG 2 contrast ratio; a missing colour counts as no contrast.
    private static func contrast(_ text: String, on surface: String, _ style: UIUserInterfaceStyle) -> Double {
        guard let textHex = hex(text, style), let surfaceHex = hex(surface, style) else { return 0 }
        let luminances = [relativeLuminance(textHex), relativeLuminance(surfaceHex)]
        let flare = 0.05
        return (luminances.max()! + flare) / (luminances.min()! + flare)
    }

    private static func relativeLuminance(_ hex: Int) -> Double {
        let red = linearChannel(hex >> 16), green = linearChannel(hex >> 8), blue = linearChannel(hex)
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    private static func linearChannel(_ byte: Int) -> Double {
        let encoded = Double(byte & 0xFF) / 255
        return encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
    }
}
