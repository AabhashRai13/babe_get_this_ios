import SwiftUI
import UIKit
import XCTest
@testable import BabeGetThis

/// Hosts the app in a window and drives it by accessibility label, as VoiceOver would.
@MainActor
final class AppHost {
    private static let patience = Duration.seconds(8)
    /// On a slow machine the app can keep the main thread busy for longer than `patience`; the screen
    /// still gets this many looks once it is free.
    private static let fewestLooks = 100

    let window: UIWindow

    /// The whole app, as `BabeGetThisApp` shows it.
    convenience init(_ container: AppContainer) async throws {
        try await self.init(hosting: RootView().environment(container))
    }

    init(hosting view: some View) async throws {
        XCTAssertTrue(HostedView.accessibilityEnabled, "could not enable accessibility automation")
        // The first test of a run can start before the app's scene has connected.
        await Self.poll { Self.scene != nil }
        window = UIWindow(windowScene: try XCTUnwrap(Self.scene, "the app's scene never connected"))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
    }

    func close() { window.isHidden = true }

    // MARK: - What is on screen

    /// Every accessibility label in the window, sheets included.
    var labels: [String] { HostedView.elements(under: window).compactMap(\.accessibilityLabel) }

    var isShowingASheet: Bool { presentedSheet != nil }

    var presentedSheet: UIViewController? { window.rootViewController?.presentedViewController }

    /// `identifier` tells apart two elements with the same label, such as one on the screen
    /// behind a sheet.
    func element(_ label: String, identifier: String? = nil, in root: UIView? = nil) -> NSObject? {
        HostedView.elements(under: root ?? window).first {
            $0.accessibilityLabel == label
                && (identifier == nil || $0.value(forKey: "accessibilityIdentifier") as? String == identifier)
        }
    }

    func isEnabled(_ label: String, identifier: String? = nil, in root: UIView? = nil) -> Bool {
        element(label, identifier: identifier, in: root).map { !$0.accessibilityTraits.contains(.notEnabled) } ?? false
    }

    // MARK: - Driving it

    /// Waits for the element to be there and enabled, then activates it.
    func tap(_ label: String, identifier: String? = nil, in root: UIView? = nil,
             file: StaticString = #filePath, line: UInt = #line) async throws {
        await Self.poll { self.isEnabled(label, identifier: identifier, in: root) }
        let element = try XCTUnwrap(element(label, identifier: identifier, in: root),
                                    "no element \"\(label)\" in \(labels)", file: file, line: line)
        XCTAssertTrue(element.accessibilityActivate(), "could not activate \"\(label)\"", file: file, line: line)
    }

    func waitFor(_ label: String, file: StaticString = #filePath, line: UInt = #line) async {
        await waitUntil("never saw \"\(label)\" in \(labels)", file: file, line: line) { element(label) != nil }
    }

    /// `message` is read when the wait fails, so it can describe what the screen had become.
    func waitUntil(_ message: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line,
                   _ condition: () -> Bool) async {
        guard await !Self.poll(until: condition) else { return }
        XCTFail(message(), file: file, line: line)
    }

    @discardableResult
    private static func poll(until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + patience
        var looks = 0
        while !condition() {
            looks += 1
            guard ContinuousClock.now < deadline || looks < fewestLooks else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    private static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }
}

extension AppContainer {
    /// A signed-out guest on an in-memory database, never started, so nothing reaches the network.
    static func guest(on screen: StartScreen, defaults: UserDefaults, markers: TelemetryMarkers,
                      telemetry: TelemetryVendors = .noOp) throws -> AppContainer {
        let authState = AuthStateManager(tokenStore: InMemoryTokenStore())
        authState.initialize()
        return AppContainer(
            config: .preview, authState: authState, database: try AppDatabase.inMemory(),
            welcome: WelcomeRepository(defaults: defaults, isUpdateInstall: { false }),
            forcedScreen: screen, ownership: FakeListOwnershipStore(), telemetry: telemetry,
            telemetryConsentStore: InMemoryTelemetryConsentStore(), telemetryMarkers: markers)
    }
}
