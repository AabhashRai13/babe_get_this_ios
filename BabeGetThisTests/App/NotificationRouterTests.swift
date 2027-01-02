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
        router = NotificationRouter(database: database, ownerId: { nil }, analytics: analytics)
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

    /// SwiftUI cancels the screen's task as soon as the tap is taken, while the lists are still being read.
    func testATapStillFindsTheListWhenItsTaskIsCancelled() async throws {
        try await seedTwoLists()
        router.runningLowTapped()
        let following = Task { [router] in await router!.takeDestination(on: .lists) }
        following.cancel()
        guard case .list(let list) = await following.value else { return XCTFail("the person has lists") }
        XCTAssertEqual(list.id, "recent")
    }

    func testATapWhenTheListsCannotBeReadDoesNotOfferANewOne() async throws {
        try await database.writer.write { db in try db.execute(sql: "DROP TABLE shopping_items; DROP TABLE shopping_lists") }
        router.runningLowTapped()
        let destination = await router.takeDestination(on: .lists)
        XCTAssertNil(destination)
    }

    func testATapStaysOnTheListItWouldOpen() async throws {
        try await seedTwoLists()
        router.runningLowTapped()
        let destination = await router.takeDestination(on: .lists, openListId: "recent")
        XCTAssertNil(destination)
    }

    /// Leaving an empty list deletes it, and its screen shows the suggestions too.
    func testATapNeverLeavesAnEmptyList() async throws {
        try await seedTwoLists()
        router.runningLowTapped()
        let fromAnEmptyList = await router.takeDestination(on: .lists, openListId: "old")
        XCTAssertNil(fromAnEmptyList)

        try await database.insert([TestData.itemEntity(id: "i1", listId: "old", updatedAt: 1)])
        router.runningLowTapped()
        let fromAListWithItems = await router.takeDestination(on: .lists, openListId: "old")
        XCTAssertNotNil(fromAListWithItems)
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

    func testAnOpenEmptyListSurvivesATap() async throws {
        try await seedTwoLists()
        let container = guestContainer()
        let app = try await host(container)
        try await app.tap("Old, No items yet")
        await app.waitFor(String(localized: .shoppingItemsAddFirstButton))
        container.notificationRouter.runningLowTapped()
        await app.waitUntil("the tap was never handled") { !container.notificationRouter.hasWaitingTap }
        try await Task.sleep(for: .milliseconds(800))
        let lists = try await database.all(ShoppingListRecord.self)
        XCTAssertEqual(Set(lists.map(\.id)), ["old", "recent"])
        XCTAssertNotNil(app.element(String(localized: .shoppingItemsAddFirstButton)))
    }

    func testWithNoListsTheAppOffersToNameOne() async throws {
        let container = guestContainer()
        let app = try await host(container)
        await app.waitFor("Settings")
        container.notificationRouter.runningLowTapped()
        await app.waitUntil("no name dialog") { container.lists.isNamingList && app.isShowingASheet }
    }
}
