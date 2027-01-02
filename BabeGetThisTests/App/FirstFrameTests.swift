import SwiftUI
import UIKit
import XCTest
@testable import BabeGetThis

/// APP-04, the second half of spec D8: until auth is restored the app shows the launch screen's
/// own picture, in the same place.
@MainActor
final class FirstFrameTests: XCTestCase {
    /// On the slate pebble's body, which no background colour comes near.
    private static let onThePebble = CGPoint(x: 0.25, y: 0.5)

    private let suiteName = "first-frame-test-\(UUID().uuidString)"
    private var scratch: ScratchMarkers!
    private var app: AppHost!

    override func setUp() async throws {
        scratch = ScratchMarkers()
        let container = AppContainer(
            config: .preview, authState: AuthStateManager(tokenStore: InMemoryTokenStore()),
            database: try AppDatabase.inMemory(),
            welcome: WelcomeRepository(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)),
                                       isUpdateInstall: { false }),
            ownership: FakeListOwnershipStore(), telemetryConsentStore: InMemoryTelemetryConsentStore(),
            telemetryMarkers: scratch.markers)
        XCTAssertEqual(container.session.screen, .launch)
        app = try await AppHost(container)
    }

    override func tearDown() async throws {
        app?.close()
        app = nil
        scratch.remove()
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    func testTheFirstFrameShowsTheLaunchImageInTheMiddleOfTheWindow() async throws {
        try await waitForTheLaunchImage()
    }

    func testTheFirstFrameHasNothingForVoiceOver() async throws {
        try await waitForTheLaunchImage()
        let elements = HostedView.elements(under: app.window)
        XCTAssertTrue(elements.isEmpty, "\(elements.map { $0.accessibilityLabel ?? "unlabelled" })")
    }

    private func waitForTheLaunchImage(file: StaticString = #filePath, line: UInt = #line) async throws {
        let icon = try XCTUnwrap(UIImage(named: "LaunchIcon", in: .main, compatibleWith: app.window.traitCollection))
        let expected = try XCTUnwrap(icon.pixel(atFraction: Self.onThePebble))
        var drawn: Pixel?
        await app.waitUntil("the window shows \(String(describing: drawn)) where the icon has \(expected)",
                            file: file, line: line) {
            drawn = snapshot().pixel(atFraction: fractionOfTheWindow(under: Self.onThePebble, of: icon))
            return drawn?.isClose(to: expected) ?? false
        }
    }

    private func snapshot() -> UIImage {
        let bounds = app.window.bounds
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            app.window.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
    }

    /// Where a point of the icon lands in the window when the icon sits in the window's centre.
    private func fractionOfTheWindow(under point: CGPoint, of icon: UIImage) -> CGPoint {
        let window = app.window.bounds.size
        return CGPoint(x: 0.5 + (point.x - 0.5) * icon.size.width / window.width,
                       y: 0.5 + (point.y - 0.5) * icon.size.height / window.height)
    }
}
