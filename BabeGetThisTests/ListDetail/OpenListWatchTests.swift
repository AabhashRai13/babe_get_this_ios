import SwiftUI
import XCTest
@testable import BabeGetThis

@MainActor
final class OpenListWatchTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    private func isGone(after lists: [ShoppingList?]) async -> Bool {
        let watch = OpenListWatch()
        await watch.follow(AsyncThrowingStream { continuation in
            for list in lists { continuation.yield(list) }
            continuation.finish()
        })
        return watch.isGone
    }

    private let list = ShoppingList(id: "l1", name: "Groceries", createdAt: 1, updatedAt: 1)

    func testAListIsGoneOnceItDisappears() async {
        let stillThere = await isGone(after: [list, list])
        let deleted = await isGone(after: [list, nil])

        XCTAssertFalse(stillThere)
        XCTAssertTrue(deleted)
    }

    func testAListThatComesBackIsNotGone() async {
        let restored = await isGone(after: [list, nil, list])
        XCTAssertFalse(restored)
    }

    func testAListNotReadYetIsNotGone() async {
        let neverRead = await isGone(after: [nil])
        XCTAssertFalse(neverRead)
    }

    // A partner's deletion arrives as a tombstone while the list is open, here with the add sheet up.
    func testTheScreenSaysTheListIsGoneAndClosesItsSheet() async throws {
        let container = AppContainer.preview
        let sample = try XCTUnwrap(ShoppingListSummary.samples.first)
        app = try await AppHost(hosting: NavigationStack { ListDetailPlaceholderView(list: sample) }.environment(container))
        try await app.tap(String(localized: .add))
        await app.waitUntil("never saw the add sheet") { app.element(String(localized: .shoppingItemsAddTitle)) != nil }

        try await container.database.lists.softDeleteList(id: sample.id, now: 1)

        await app.waitUntil("never saw the message in \(app.labels)") { app.presentedSheet is UIAlertController }
        let alert = app.presentedSheet as? UIAlertController
        XCTAssertEqual(alert?.title, String(localized: .errorListGone))
    }
}
