import SwiftUI
import XCTest
@testable import BabeGetThis

/// TEL-03 from the real screens: the app is hosted in a window, navigation is driven through the
/// view models, and `screen_view` plus the per-screen crash keys must reach the container's
/// telemetry. Each screen reports as it comes on top, and again when what covered it goes away,
/// the way Android's destination listener does.
@MainActor
final class ScreenTrackingTests: XCTestCase {
    private var analytics: RecordingAnalytics!
    private var crashReporter: RecordingCrashReporter!
    private var scratch: ScratchMarkers!
    private var suiteName = ""
    private var app: AppHost?

    override func setUp() async throws {
        try await super.setUp()
        analytics = RecordingAnalytics()
        crashReporter = RecordingCrashReporter()
        scratch = ScratchMarkers()
        suiteName = "screen-tracking-test-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        app?.close()
        app = nil
        scratch.remove()
        UserDefaults().removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private func makeContainer(screen: StartScreen) throws -> AppContainer {
        try .guest(on: screen, defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)), markers: scratch.markers,
                   telemetry: TelemetryVendors(analytics: analytics, crashReporter: crashReporter))
    }

    @discardableResult
    private func hostApp(_ container: AppContainer) async throws -> AppHost {
        let app = try await AppHost(container)
        self.app = app
        return app
    }

    /// Every `screen_view` so far, in order.
    private var screens: [Screen] {
        analytics.events.compactMap { event in
            if case .screenViewed(let screen) = event { screen } else { nil }
        }
    }

    /// Waits (pushes and sheets animate first) for `screen` to be the latest reported.
    private func waitForScreen(_ screen: Screen, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await XCTUnwrap(app).waitUntil("never reached \(screen), screens so far: \(screens)", file: file, line: line) {
            screens.last == screen
        }
    }

    func testTheListsReportThemselvesAndSetTheScreenCrashKeys() async throws {
        let app = try await hostApp(try makeContainer(screen: .lists))

        try await waitForScreen(.shoppingList)
        XCTAssertEqual(["shopping_list"], crashReporter.values(for: .lastScreen))
        XCTAssertTrue(crashReporter.breadcrumbs.contains("screen: shopping_list"))
        let network = crashReporter.values(for: .networkState)
        XCTAssertEqual(1, network.count)
        XCTAssertTrue(["online", "offline"].contains(network.first ?? ""), "network_state: \(network)")
        // The data-shape keys are counted off the main actor, from the empty database.
        await app.waitUntil("the data-shape keys were never set") { !crashReporter.values(for: .syncQueueDepth).isEmpty }
        XCTAssertEqual(["0"], crashReporter.values(for: .itemCountBucket))
        XCTAssertEqual(["0"], crashReporter.values(for: .syncQueueDepth))
    }

    func testWelcomeReportsItself() async throws {
        try await hostApp(try makeContainer(screen: .welcome))

        try await waitForScreen(.welcome)
        XCTAssertEqual([.welcome], screens)
    }

    func testOpeningAListReportsTheListScreen() async throws {
        let container = try makeContainer(screen: .lists)
        try await hostApp(container)
        try await waitForScreen(.shoppingList)

        await container.lists.confirmCreate(named: "Weekly")

        try await waitForScreen(.shoppingItems)
        XCTAssertEqual([.shoppingList, .shoppingItems], screens)
        XCTAssertEqual("shopping_items", crashReporter.values(for: .lastScreen).last)
    }

    func testSettingsReportsItselfAndLeavingItReportsTheListsAgain() async throws {
        let container = try makeContainer(screen: .lists)
        try await hostApp(container)
        try await waitForScreen(.shoppingList)

        container.lists.openSettings()
        try await waitForScreen(.settings)
        container.lists.isSettingsPresented = false

        try await waitForScreen(.shoppingList)
        XCTAssertEqual([.shoppingList, .settings, .shoppingList], screens)
    }

    func testSignInOverTheListsReportsLoginAndClosingItReportsTheListsAgain() async throws {
        let container = try makeContainer(screen: .lists)
        try await hostApp(container)
        try await waitForScreen(.shoppingList)

        container.lists.authRoute = .login
        try await waitForScreen(.login)
        container.lists.authRoute = nil

        try await waitForScreen(.shoppingList)
        XCTAssertEqual([.shoppingList, .login, .shoppingList], screens)
    }

    func testCreateAccountOverTheListsReportsRegister() async throws {
        let container = try makeContainer(screen: .lists)
        try await hostApp(container)
        try await waitForScreen(.shoppingList)

        container.lists.authRoute = .register

        try await waitForScreen(.register)
        XCTAssertEqual([.shoppingList, .register], screens)
    }

    // A guest's mic opens the sign-in prompt over a list, and Log in opens auth on top. Closing auth
    // pops the list screen too (NAV-03), so the lists come back on top: like Android, which pops
    // to the lists, the list screen must not report itself on the way out.
    func testClosingSignInOpenedFromAListReportsTheListsAndNotTheList() async throws {
        let container = try makeContainer(screen: .lists)
        let app = try await hostApp(container)
        try await waitForScreen(.shoppingList)
        await container.lists.confirmCreate(named: "Weekly")
        try await waitForScreen(.shoppingItems)

        try await app.tap(String(localized: .voiceAdd))
        try await app.tap(AuthPromptContent.confirmTitle, identifier: "authPrompt.login")
        try await waitForScreen(.login)
        try await app.tap(String(localized: .close))

        try await waitForScreen(.shoppingList)
        // Give a late report from the list screen time to land before checking the whole sequence.
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual([.shoppingList, .shoppingItems, .login, .shoppingList], screens)
    }

    // Forgot password is only reached by a tap on Login, so the auth sheet is hosted on its own,
    // already on that screen, with the tracker `RootView` hands to everything it shows.
    func testForgotPasswordReportsItself() async throws {
        let container = try makeContainer(screen: .lists)

        app = try await AppHost(hosting: AuthSheet(flow: AuthFlow(start: .forgotPassword, below: .lists)) { _ in }
            .environment(container)
            .environment(\.screenTracker, container.screenTracker))

        try await waitForScreen(.forgotPassword)
    }
}
