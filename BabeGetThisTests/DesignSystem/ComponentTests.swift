import SwiftUI
import UIKit
import XCTest
@testable import BabeGetThis

@MainActor
final class RecordingHapticPlayer: HapticPlaying {
    private(set) var played: [Haptic] = []
    func play(_ haptic: Haptic) { played.append(haptic) }
}

@MainActor
final class HapticsTests: XCTestCase {
    func testHapticMapUsesNativeEffects() {
        XCTAssertEqual(Haptic.selection.effect, .selectionChanged)
        XCTAssertEqual(Haptic.light.effect, .lightImpact)
        XCTAssertEqual(Haptic.medium.effect, .mediumImpact)
        XCTAssertEqual(Haptic.heavy.effect, .heavyImpact)
        XCTAssertEqual(Haptic.success.effect, .successNotification)
        XCTAssertEqual(Haptic.allCases.count, 5)
    }
}

@MainActor
final class SwipeableCardTests: XCTestCase {
    func testSwipeFiresOncePerSettledSwipe() {
        let haptics = RecordingHapticPlayer()
        var lefts = 0
        var rights = 0
        let card = SwipeableCardController(onSwipeLeft: { lefts += 1 }, onSwipeRight: { rights += 1 }, haptics: haptics)

        // The permission check may be consulted repeatedly without firing anything.
        XCTAssertTrue(card.isAllowed(.towardLeading))
        XCTAssertTrue(card.isAllowed(.towardLeading))
        XCTAssertTrue(card.isAllowed(.towardTrailing))
        XCTAssertEqual(lefts, 0)
        XCTAssertEqual(rights, 0)

        card.settle(.towardLeading)
        XCTAssertEqual(lefts, 1)
        XCTAssertEqual(haptics.played, [.medium])

        card.settle(.towardTrailing)
        XCTAssertEqual(rights, 1)
        XCTAssertEqual(haptics.played, [.medium, .light])
    }

    func testRightSwipeDisallowedWithoutHandler() {
        let haptics = RecordingHapticPlayer()
        let card = SwipeableCardController(onSwipeLeft: {}, haptics: haptics)
        XCTAssertFalse(card.isAllowed(.towardTrailing))
        card.settle(.towardTrailing)
        XCTAssertTrue(haptics.played.isEmpty)
    }

    // Drag left to -150, then the next sample is already right of the start: with no right
    // action the card goes back to rest instead of keeping -150, and releasing there deletes nothing.
    func testDraggingBackAcrossTheStartDoesNotDelete() {
        var lefts = 0
        let card = SwipeableCardController(onSwipeLeft: { lefts += 1 }, haptics: RecordingHapticPlayer())

        XCTAssertEqual(card.offset(forTranslation: -150), -150)
        XCTAssertEqual(card.offset(forTranslation: 30), 0)
        card.end(translation: 30, velocity: 40)

        XCTAssertEqual(lefts, 0)
    }

    func testReleaseDecidesFromTheFinalTranslationAt56Points() {
        let card = SwipeableCardController(onSwipeLeft: {}, onSwipeRight: {}, haptics: RecordingHapticPlayer())
        XCTAssertNil(card.target(translation: -55, velocity: 0))
        XCTAssertEqual(card.target(translation: -56, velocity: 0), .towardLeading)
        XCTAssertEqual(card.target(translation: 56, velocity: 0), .towardTrailing)
        XCTAssertNil(card.target(translation: 0, velocity: 0))
    }

    func testAFlingDismissesBelowThePositionalThreshold() {
        let card = SwipeableCardController(onSwipeLeft: {}, onSwipeRight: {}, haptics: RecordingHapticPlayer())
        XCTAssertEqual(card.target(translation: -25, velocity: -125), .towardLeading)
        XCTAssertEqual(card.target(translation: 25, velocity: 400), .towardTrailing)
        XCTAssertNil(card.target(translation: -25, velocity: -124))
    }

    func testAFlingBackTowardRestSnapsBackEvenPastTheThreshold() {
        var lefts = 0
        let card = SwipeableCardController(onSwipeLeft: { lefts += 1 }, haptics: RecordingHapticPlayer())
        card.end(translation: -150, velocity: 600)
        XCTAssertEqual(lefts, 0)
    }

    func testADisallowedDirectionNeverSettles() {
        let card = SwipeableCardController(onSwipeLeft: {}, haptics: RecordingHapticPlayer())
        XCTAssertNil(card.target(translation: 200, velocity: 800))
        XCTAssertEqual(card.offset(forTranslation: 200), 0)
    }

    // VoiceOver / Switch Control reach the actions without a drag.
    func testSwipeActionsAreNamedAccessibilityActions() throws {
        var lefts = 0
        var rights = 0
        let hosted = HostedView(SwipeableCard(
            onSwipeLeft: { lefts += 1 }, onSwipeRight: { rights += 1 },
            rightActionName: "Mark as picked up", haptics: RecordingHapticPlayer()
        ) { Text("Milk") })

        let element = try XCTUnwrap(hosted.element(labelled: "Milk"))
        let actions = element.accessibilityCustomActions ?? []
        XCTAssertEqual(actions.map(\.name), ["Delete", "Mark as picked up"])

        try XCTUnwrap(actions.first { $0.name == "Delete" }).perform()
        try XCTUnwrap(actions.first { $0.name == "Mark as picked up" }).perform()
        XCTAssertEqual(lefts, 1)
        XCTAssertEqual(rights, 1)
    }

    func testNoRightAccessibilityActionWithoutARightHandler() throws {
        let hosted = HostedView(SwipeableCard(onSwipeLeft: {}, haptics: RecordingHapticPlayer()) { Text("Milk") })

        let element = try XCTUnwrap(hosted.element(labelled: "Milk"))
        XCTAssertEqual((element.accessibilityCustomActions ?? []).map(\.name), ["Delete"])
    }
}

@MainActor
final class TopAppBarTests: XCTestCase {
    func testNavAndActionTapsPlayLightHaptic() {
        let haptics = RecordingHapticPlayer()
        var navTaps = 0
        var actionTaps = 0
        let bar = TopAppBarActions(onNavigationTap: { navTaps += 1 }, onActionTap: { actionTaps += 1 }, haptics: haptics)

        bar.navigationTapped()
        bar.actionTapped()

        XCTAssertEqual(navTaps, 1)
        XCTAssertEqual(actionTaps, 1)
        XCTAssertEqual(haptics.played, [.light, .light])
    }

    func testMissingHandlersPlayNothing() {
        let haptics = RecordingHapticPlayer()
        let bar = TopAppBarActions(onNavigationTap: nil, onActionTap: nil, haptics: haptics)
        bar.navigationTapped()
        bar.actionTapped()
        XCTAssertTrue(haptics.played.isEmpty)
    }
}

@MainActor
final class BackChevronTests: XCTestCase {
    func testTheSystemBackButtonIsGivenTheChevronAsDrawn() {
        BackChevron.install()

        let appearance = UINavigationBar.appearance()
        XCTAssertEqual(appearance.backIndicatorImage, BackChevron.image)
        XCTAssertEqual(appearance.backIndicatorTransitionMaskImage, BackChevron.image)
        XCTAssertEqual(BackChevron.image.renderingMode, .alwaysOriginal)
    }

    func testTheChevronIsTheAccentColourInLightAndDark() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            var drawn: UIImage?
            traits.performAsCurrent {
                drawn = UIGraphicsImageRenderer(size: BackChevron.image.size).image { _ in
                    BackChevron.image.draw(at: .zero)
                }
            }
            let ink = try XCTUnwrap(Pixels(XCTUnwrap(drawn?.cgImage)).solidColour)

            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            AppColors.primaryUIColor.resolvedColor(with: traits)
                .getRed(&red, green: &green, blue: &blue, alpha: nil)
            XCTAssertEqual(ink.red, red * 255, accuracy: 3, "style \(style.rawValue)")
            XCTAssertEqual(ink.green, green * 255, accuracy: 3, "style \(style.rawValue)")
            XCTAssertEqual(ink.blue, blue * 255, accuracy: 3, "style \(style.rawValue)")
        }
    }

    func testTheDrawnChevronPointsTheWayBackInBothDirections() throws {
        XCTAssertLessThan(try tipPosition(in: .leftToRight), 0.5)
        XCTAssertGreaterThan(try tipPosition(in: .rightToLeft), 0.5)
    }

    /// Where the ink of the middle row sits across the chevron, from 0 (left) to 1 (right).
    private func tipPosition(in direction: LayoutDirection) throws -> Double {
        let renderer = ImageRenderer(content: BackChevron.label.environment(\.layoutDirection, direction))
        renderer.scale = 3
        let pixels = try Pixels(XCTUnwrap(renderer.cgImage))
        return try XCTUnwrap(pixels.inkCentre(ofRow: pixels.height / 2))
    }
}

/// An image's pixels as sRGB bytes.
private struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = bytes
    }

    /// The colour of the first fully opaque pixel, past any anti-aliased edge.
    var solidColour: (red: Double, green: Double, blue: Double)? {
        stride(from: 0, to: bytes.count, by: 4)
            .first { bytes[$0 + 3] == 255 }
            .map { (Double(bytes[$0]), Double(bytes[$0 + 1]), Double(bytes[$0 + 2])) }
    }

    func inkCentre(ofRow row: Int) -> Double? {
        let inked = (0..<width).filter { bytes[(row * width + $0) * 4 + 3] > 127 }
        guard !inked.isEmpty else { return nil }
        return Double(inked.reduce(0, +)) / Double(inked.count) / Double(width - 1)
    }
}

/// Port of Android SettingsRowTest: renders the row and asserts on what is shown and tapped.
@MainActor
final class SettingsRowTests: XCTestCase {
    func testARowShowsItsTitle() throws {
        let hosted = HostedView(SettingsRow(title: "Change PIN", onTap: {}))
        XCTAssertNotNil(hosted.element(labelled: "Change PIN"))
    }

    func testASubtitleIsShownWhenSupplied() throws {
        let hosted = HostedView(SettingsRow(title: "Set up a PIN", subtitle: "Lock individual lists", onTap: {}))
        XCTAssertTrue(hosted.labels.contains { $0.contains("Lock individual lists") }, "labels: \(hosted.labels)")
    }

    func testNoSubtitleRowIsRenderedWhenNoneIsSupplied() throws {
        let hosted = HostedView(SettingsRow(title: "Change PIN", onTap: {}))
        XCTAssertFalse(hosted.labels.contains { $0.contains("Lock individual lists") })
        XCTAssertEqual(hosted.labels, ["Change PIN"])
    }

    func testTappingARowDispatchesItsCallback() throws {
        var clicked = false
        let hosted = HostedView(SettingsRow(title: "Change PIN", onTap: { clicked = true }))

        let row = try XCTUnwrap(hosted.element(labelled: "Change PIN"))
        XCTAssertTrue(row.accessibilityTraits.contains(.button))
        XCTAssertTrue(row.accessibilityActivate())

        XCTAssertTrue(clicked)
    }

    func testTheIconIsDecorative() {
        let hosted = HostedView(SettingsRow(title: "Crash reports", icon: "ladybug", onTap: {}))
        XCTAssertEqual(hosted.labels, ["Crash reports"])
    }

    // With a trailing Toggle the row and the toggle are separate elements, so the toggle's
    // value and action stay reachable with VoiceOver.
    func testATrailingToggleIsItsOwnAccessibilityElement() throws {
        var rowTaps = 0
        let hosted = HostedView(SettingsRow(title: "Analytics", onTap: { rowTaps += 1 }) {
            Toggle("Share analytics", isOn: .constant(true)).labelsHidden()
        })

        let row = try XCTUnwrap(hosted.element(labelled: "Analytics"))
        let toggle = try XCTUnwrap(hosted.element(labelled: "Share analytics"))
        XCTAssertFalse(row === toggle)
        XCTAssertNotNil(toggle.accessibilityValue)
        XCTAssertTrue(row.accessibilityActivate())
        XCTAssertEqual(rowTaps, 1)
    }
}

/// Hosts a SwiftUI view in a window and reads its accessibility elements, so tests assert on
/// what is rendered rather than on a helper.
@MainActor
final class HostedView {
    private let window: UIWindow
    private let root: UIView

    /// SwiftUI only builds its accessibility tree while an assistive client is active. Turn on
    /// automation mode (what UI tests and accessibility snapshot tools do) for this test process.
    static let accessibilityEnabled: Bool = {
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(handle, "_AXSSetAutomationEnabled") else { return false }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
        return true
    }()

    init<V: View>(_ view: V) {
        precondition(Self.accessibilityEnabled, "could not enable accessibility automation")
        let host = UIHostingController(rootView: view)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        root = host.view
    }

    var elements: [NSObject] { Self.elements(under: root) }

    /// Every accessibility element under `root`, in reading order. Walking a window also finds
    /// what it presents (sheets, dialogs).
    static func elements(under root: NSObject) -> [NSObject] {
        var found: [NSObject] = []
        func walk(_ node: NSObject, depth: Int) {
            guard depth < 40 else { return }
            if node.isAccessibilityElement { found.append(node); return }
            if let children = node.accessibilityElements as? [NSObject], !children.isEmpty {
                children.forEach { walk($0, depth: depth + 1) }
                return
            }
            let count = node.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                for i in 0..<count {
                    if let child = node.accessibilityElement(at: i) as? NSObject { walk(child, depth: depth + 1) }
                }
                return
            }
            (node as? UIView)?.subviews.forEach { walk($0, depth: depth + 1) }
        }
        walk(root, depth: 0)
        return found
    }

    var labels: [String] { elements.compactMap(\.accessibilityLabel) }

    func element(labelled text: String) -> NSObject? {
        elements.first { ($0.accessibilityLabel ?? "").contains(text) }
    }

    func element(withIdentifier identifier: String) -> NSObject? {
        elements.first { $0.value(forKey: "accessibilityIdentifier") as? String == identifier }
    }

    /// Waits for an element with exactly this label, then activates the last one.
    func activateLast(_ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        waitUntil { labels.contains(label) }
        let element = try XCTUnwrap(elements.last { $0.accessibilityLabel == label },
                                    "no \(label) in \(labels)", file: file, line: line)
        XCTAssertTrue(element.accessibilityActivate(), file: file, line: line)
    }

    /// Lets SwiftUI update until the condition holds; the caller asserts on what it then sees.
    func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(8)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}

private extension UIAccessibilityCustomAction {
    func perform() {
        if let actionHandler { _ = actionHandler(self) }
    }
}
