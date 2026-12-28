import SwiftUI
import XCTest
@testable import BabeGetThis

/// The list detail screen in a window, driven by taps: what SwiftUI really presents.
@MainActor
final class ListDetailSheetTests: XCTestCase {
    private var window: UIWindow!

    override func setUp() async throws {
        XCTAssertTrue(HostedView.accessibilityEnabled, "could not enable accessibility automation")
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    func testAFailedAddShowsItsErrorOverTheAddSheet() async throws {
        try await hostAListMissingFromTheDatabase()
        try await tap(String(localized: .shoppingItemsAddFirstButton))
        await waitFor("the add sheet") { self.textFields.count >= 2 }
        let addSheet = try XCTUnwrap(presentedSheet)

        textFields[0].insertText("Milk")
        textFields[1].insertText("1")
        try await tap(String(localized: .add), in: addSheet.view)

        await waitFor("the error") { self.shows(AppError.database().message, in: addSheet.view) }
        XCTAssertTrue(presentedSheet === addSheet)
    }

    func testShareLiveFollowsAnAddSheetThatWasUpWhenTheCodeArrived() async throws {
        let shareLive = try await hostAnEmptyList()
        try await tap(String(localized: .shoppingItemsAddFirstButton))
        await waitFor("the add sheet") { self.textFields.count >= 2 }

        await shareLive.shareLive()
        try await tap(String(localized: .cancel))

        await waitFor("the code") { self.shows(ShareLiveCopy.title, in: self.window) }
    }

    // The list takes touches again as soon as Share live starts to slide away.
    func testAddItemOpensWhenTappedWhileShareLiveSlidesAway() async throws {
        let shareLive = try await hostAnEmptyList()
        await shareLive.shareLive()
        await waitFor("Share live to settle") { self.presentedSheet?.isBeingPresented == false }

        try await tap(ShareLiveCopy.done)
        await waitFor("Share live to slide away") { self.presentedSheet?.isBeingDismissed == true }
        try await tap(String(localized: .shoppingItemsAddFirstButton))

        await waitFor("the add sheet") { self.textFields.count >= 2 }
    }

    // Behind Share live the button takes no touches, so it is activated directly.
    func testShareLiveComesBackAfterAnAddSheetThatWasAskedForAsItAppeared() async throws {
        let shareLive = try await hostAnEmptyList()
        let addFirst = String(localized: .shoppingItemsAddFirstButton)
        await waitFor(addFirst) { self.isEnabled(addFirst, in: self.window) }
        let button = try XCTUnwrap(element(addFirst, in: window))

        await shareLive.shareLive()
        await waitFor("Share live") { self.presentedSheet != nil }
        XCTAssertTrue(button.accessibilityActivate())
        await waitFor("the add sheet") { self.textFields.count >= 2 }
        try await tap(String(localized: .cancel))

        await waitFor("the code") { self.shows(ShareLiveCopy.title, in: self.window) }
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
        // The first test of a run can start before the app's scene has connected.
        await waitFor("the app's scene") { self.scene != nil }
        window = UIWindow(windowScene: try XCTUnwrap(scene))
        window.rootViewController = UIHostingController(
            rootView: NavigationStack { screen }.environment(container))
        window.makeKeyAndVisible()
    }

    private var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private var presentedSheet: UIViewController? { window.rootViewController?.presentedViewController }

    private var textFields: [UITextField] {
        presentedSheet.map { Self.textFields(in: $0.view) } ?? []
    }

    private static func textFields(in view: UIView) -> [UITextField] {
        if let field = view as? UITextField { return [field] }
        return view.subviews.flatMap(textFields)
    }

    private func element(_ label: String, in root: UIView) -> NSObject? {
        HostedView.elements(under: root).first { $0.accessibilityLabel == label }
    }

    private func shows(_ label: String, in root: UIView) -> Bool { element(label, in: root) != nil }

    private func tap(_ label: String, in root: UIView? = nil, line: UInt = #line) async throws {
        let root: UIView = root ?? window
        await waitFor(label, line: line) { self.isEnabled(label, in: root) }
        XCTAssertTrue(try XCTUnwrap(element(label, in: root), line: line).accessibilityActivate(), line: line)
    }

    private func isEnabled(_ label: String, in root: UIView) -> Bool {
        element(label, in: root).map { !$0.accessibilityTraits.contains(.notEnabled) } ?? false
    }

    private func waitFor(_ what: String, line: UInt = #line, _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(8)
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("never saw \(what)", line: line) }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

private struct CodeSharer: ListSharing {
    func share(listId: String) async throws -> Result<String, AppError> { .success("ABC234") }
}
