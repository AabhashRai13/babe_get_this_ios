import XCTest
@testable import BabeGetThis

/// A tap on the running-low notification.
@MainActor
final class NotificationRouterTests: XCTestCase {
    private let analytics = RecordingAnalytics()
    private var database: AppDatabase!
    private var router: NotificationRouter!
    private var app: AppHost?

    override func setUp() async throws {
        database = try AppDatabase.inMemory()
        router = NotificationRouter(lists: database.lists, ownerId: { nil }, analytics: analytics)
    }

    override func tearDown() async throws { app?.close() }

    private func seedTwoLists() async throws {
        try await database.insert([TestData.listEntity(id: "old", name: "Old", updatedAt: 1),
                                   TestData.listEntity(id: "recent", name: "Recent", updatedAt: 2)])
    }

    func testATapOpensTheListEditedLast() async throws {
        try await seedTwoLists()
        router.runningLowTapped()
        let destination = await router.takeDestination(on: .lists)
        guard case .list(let list) = destination else { return XCTFail("got \(String(describing: destination))") }
        XCTAssertEqual(list.id, "recent")
        XCTAssertEqual(list.name, "Recent")
    }

    func testATapWithNoListsAsksForANewOne() async {
        router.runningLowTapped()
        let destination = await router.takeDestination(on: .lists)
        XCTAssertEqual(destination, .newList)
    }

    func testATapIsUsedOnceAndCounted() async {
        router.runningLowTapped()
        _ = await router.takeDestination(on: .lists)
        let again = await router.takeDestination(on: .lists)
        XCTAssertNil(again)
        XCTAssertEqual(analytics.events, [.gotThisReminderOpened])
    }

    func testATapThatStartsTheAppWaitsForTheLists() async {
        router.runningLowTapped()
        let whileLaunching = await router.takeDestination(on: .launch)
        XCTAssertNil(whileLaunching)
        XCTAssertTrue(router.hasWaitingTap)
        let onceReady = await router.takeDestination(on: .lists)
        XCTAssertEqual(onceReady, .newList)
    }

    func testATapOnWelcomeIsDropped() async {
        router.runningLowTapped()
        let onWelcome = await router.takeDestination(on: .welcome)
        XCTAssertNil(onWelcome)
        XCTAssertFalse(router.hasWaitingTap)
    }

    // MARK: - On screen

    private func host(_ container: AppContainer) async throws -> AppHost {
        let host = try await AppHost(container)
        app = host
        return host
    }

    private func guestContainer() -> AppContainer {
        AppContainer(config: .preview, authState: authStateFor(nil), database: database, forcedScreen: .lists,
                     ownership: FakeListOwnershipStore(), gotThisPrefs: FakeGotThisPrefs(), notifications: FakeNotificationGate())
    }

    func testTheAppGoesToThatListWhateverWasOpen() async throws {
        try await seedTwoLists()
        let container = guestContainer()
        let app = try await host(container)
        await app.waitFor("Settings")
        container.lists.openSettings()
        await app.waitFor("Privacy policy, What is collected and how it is used")
        container.notificationRouter.runningLowTapped()
        await app.waitFor(String(localized: .shoppingItemsAddFirstButton))
        XCTAssertFalse(container.lists.isSettingsPresented)
    }

    func testWithNoListsTheAppOffersToNameOne() async throws {
        let container = guestContainer()
        let app = try await host(container)
        await app.waitFor("Settings")
        container.notificationRouter.runningLowTapped()
        await app.waitUntil("no name dialog") { container.lists.isNamingList && app.isShowingASheet }
    }
}
