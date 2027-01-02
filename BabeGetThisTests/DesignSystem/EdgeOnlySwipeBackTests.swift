import SwiftUI
import XCTest
@testable import BabeGetThis

/// From iOS 26 a swipe anywhere on a screen goes back, which competes with the cards' own right swipe.
@MainActor
final class EdgeOnlySwipeBackTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testAListKeepsTheEdgeSwipeAndGivesUpTheOneFromAnywhere() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("the gesture is new in iOS 26") }
        let container = AppContainer.preview
        let path = PathHolder()
        app = try await AppHost(hosting: PushingList(holder: path).environment(container))
        await app.waitUntil("no navigation controller") { navigation != nil }
        XCTAssertEqual(navigation?.interactiveContentPopGestureRecognizer?.isEnabled, true)

        path.path = [ShoppingListSummary.samples[0]]
        await app.waitUntil("the list never turned the gesture off") {
            navigation?.viewControllers.count == 2 && navigation?.interactiveContentPopGestureRecognizer?.isEnabled == false
        }
        XCTAssertEqual(navigation?.interactivePopGestureRecognizer?.isEnabled, true)

        path.path = []
        await app.waitUntil("leaving the list never turned it on again") {
            navigation?.viewControllers.count == 1 && navigation?.interactiveContentPopGestureRecognizer?.isEnabled == true
        }
    }

    // An empty list hides the system's back button, and its first item brings it back.
    func testItStaysOffWhenTheBackButtonReturns() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("the gesture is new in iOS 26") }
        let container = AppContainer.preview
        try await container.database.lists.insertList(TestData.listEntity(id: "empty"))
        let empty = ShoppingListSummary(id: "empty", name: "Weekly", totalItems: 0, pickedUpItems: 0, createdAt: .now)
        app = try await AppHost(hosting: PushingList(holder: PathHolder(path: [empty])).environment(container))
        await app.waitUntil("the back button never changed") { navigation?.topViewController?.navigationItem.hidesBackButton == true }

        try await container.database.items.insertItem(TestData.itemEntity(id: "i1", listId: "empty"))

        await app.waitUntil("the back button never returned") { navigation?.topViewController?.navigationItem.hidesBackButton == false }
        XCTAssertEqual(navigation?.interactiveContentPopGestureRecognizer?.isEnabled, false)
    }

    private var navigation: UINavigationController? {
        app.window.rootViewController.flatMap(Self.navigation)
    }

    private static func navigation(in controller: UIViewController) -> UINavigationController? {
        controller as? UINavigationController ?? controller.children.lazy.compactMap(navigation).first
    }
}

@Observable
private final class PathHolder {
    var path: [ShoppingListSummary]

    init(path: [ShoppingListSummary] = []) { self.path = path }
}

private struct PushingList: View {
    @Bindable var holder: PathHolder

    var body: some View {
        NavigationStack(path: $holder.path) {
            Text(verbatim: "Lists").navigationDestination(for: ShoppingListSummary.self) { ListDetailPlaceholderView(list: $0) }
        }
    }
}
