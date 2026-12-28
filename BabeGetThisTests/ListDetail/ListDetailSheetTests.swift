import SwiftUI
import XCTest
@testable import BabeGetThis

/// The list detail screen in a window, driven by taps: what SwiftUI really presents.
@MainActor
final class ListDetailSheetTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTheAddSheetArrivesWithItsNameFieldFocused() async throws {
        _ = try await hostAnEmptyList()
        try await app.tap(String(localized: .shoppingItemsAddFirstButton))
        await app.waitUntil("the name field never took focus") { textFields.first?.isFirstResponder == true }
    }

    func testAFailedAddShowsItsErrorOverTheAddSheet() async throws {
        try await hostAListMissingFromTheDatabase()
        try await app.tap(String(localized: .shoppingItemsAddFirstButton))
        await app.waitUntil("never saw the add sheet") { textFields.count >= 2 }
        let addSheet = try XCTUnwrap(app.presentedSheet)

        textFields[0].insertText("Milk")
        textFields[1].insertText("1")
        try await app.tap(String(localized: .add), in: addSheet.view)

        await app.waitUntil("never saw the error") { app.element(AppError.database().message, in: addSheet.view) != nil }
        XCTAssertTrue(app.presentedSheet === addSheet)
    }

    func testAFailedAddLeavesTheSheetsButtonsUncovered() async throws {
        try await hostAListMissingFromTheDatabase()
        try await app.tap(String(localized: .shoppingItemsAddFirstButton))
        await app.waitUntil("never saw the add sheet") { textFields.count >= 2 }
        let sheet = try XCTUnwrap(app.presentedSheet).view
        textFields[0].insertText("Milk")
        textFields[1].insertText("1")
        try await app.tap(String(localized: .add), in: sheet)
        await app.waitUntil("never saw the error") { app.element(AppError.database().message, in: sheet) != nil }

        let error = try XCTUnwrap(app.element(AppError.database().message, in: sheet)).accessibilityFrame
        for title in [String(localized: .cancel), String(localized: .add)] {
            let button = try XCTUnwrap(app.element(title, in: sheet)).accessibilityFrame
            XCTAssertFalse(error.intersects(button), "the error at \(error) covers \(title) at \(button)")
        }
    }

    func testShareLiveFollowsAnAddSheetThatWasUpWhenTheCodeArrived() async throws {
        let shareLive = try await hostAnEmptyList()
        try await app.tap(String(localized: .shoppingItemsAddFirstButton))
        await app.waitUntil("never saw the add sheet") { textFields.count >= 2 }

        await shareLive.shareLive()
        try await app.tap(String(localized: .cancel))

        await app.waitFor(ShareLiveCopy.title)
    }

    // The list takes touches again as soon as Share live starts to slide away.
    func testAddItemOpensWhenTappedWhileShareLiveSlidesAway() async throws {
        let shareLive = try await hostAnEmptyList()
        await shareLive.shareLive()
        await app.waitUntil("Share live never settled") { app.presentedSheet?.isBeingPresented == false }

        try await app.tap(ShareLiveCopy.done)
        await app.waitUntil("Share live never slid away") { app.presentedSheet?.isBeingDismissed == true }
        try await app.tap(String(localized: .shoppingItemsAddFirstButton))

        await app.waitUntil("never saw the add sheet") { textFields.count >= 2 }
    }

    // Behind Share live the button takes no touches, so it is activated directly.
    func testShareLiveComesBackAfterAnAddSheetThatWasAskedForAsItAppeared() async throws {
        let shareLive = try await hostAnEmptyList()
        let addFirst = String(localized: .shoppingItemsAddFirstButton)
        await app.waitUntil("never saw \(addFirst)") { app.isEnabled(addFirst) }
        let button = try XCTUnwrap(app.element(addFirst))

        await shareLive.shareLive()
        await app.waitUntil("never saw Share live") { app.presentedSheet != nil }
        XCTAssertTrue(button.accessibilityActivate())
        await app.waitUntil("never saw the add sheet") { textFields.count >= 2 }
        try await app.tap(String(localized: .cancel))

        await app.waitFor(ShareLiveCopy.title)
    }

    // MARK: - Helpers

    /// Adding an item to it breaks the items' foreign key, so the write fails.
    private func hostAListMissingFromTheDatabase() async throws {
        try await host(ListDetailPlaceholderView(list: Self.emptyList(id: "missing")), in: AppContainer.preview)
    }

    private func hostAnEmptyList() async throws -> ShareLiveViewModel {
        let container = AppContainer.preview
        let models = container.makeListDetailModels(forList: "empty")
        let signedIn = AuthState.authenticated(userId: "u1")
        let shareLive = ShareLiveViewModel(listId: "empty", authState: { signedIn }, sharer: CodeSharer(),
                                           analytics: NoopListDetailAnalytics(), reportError: { _ in },
                                           copyToClipboard: { _ in })
        try await host(ListDetailScreen(
            list: Self.emptyList(id: "empty"), models: ListDetailModels(items: models.items, shareLive: shareLive),
            authState: { signedIn }, makeVoiceViewModel: { container.makeVoiceCaptureViewModel() },
            leaveCleaner: container.listRepository), in: container)
        return shareLive
    }

    private static func emptyList(id: String) -> ShoppingListSummary {
        ShoppingListSummary(id: id, name: "Weekly", totalItems: 0, pickedUpItems: 0, createdAt: .now)
    }

    private func host(_ screen: some View, in container: AppContainer) async throws {
        app = try await AppHost(hosting: NavigationStack { screen }.environment(container))
    }

    private var textFields: [UITextField] {
        app.presentedSheet.map { Self.textFields(in: $0.view) } ?? []
    }

    private static func textFields(in view: UIView) -> [UITextField] {
        if let field = view as? UITextField { return [field] }
        return view.subviews.flatMap(textFields)
    }
}

private struct CodeSharer: ListSharing {
    func share(listId: String) async throws -> Result<String, AppError> { .success("ABC234") }
}
