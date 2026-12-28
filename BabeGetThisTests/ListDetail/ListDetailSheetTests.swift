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
        window.isHidden = true
        window = nil
    }

    func testAFailedAddShowsItsErrorOverTheAddSheet() async throws {
        try hostAListMissingFromTheDatabase()
        try await tap(String(localized: .shoppingItemsAddFirstButton))
        await waitFor("the add sheet") { self.textFields.count >= 2 }
        let addSheet = try XCTUnwrap(window.rootViewController?.presentedViewController)

        textFields[0].insertText("Milk")
        textFields[1].insertText("1")
        try await tap(String(localized: .add), in: addSheet.view)

        await waitFor("the error") { self.shows(AppError.database().message, in: addSheet.view) }
        XCTAssertTrue(window.rootViewController?.presentedViewController === addSheet)
    }

    // MARK: - Helpers

    /// Adding an item to it breaks the items' foreign key, so the write fails.
    private func hostAListMissingFromTheDatabase() throws {
        let missing = ShoppingListSummary(id: "missing", name: "Weekly", totalItems: 0, pickedUpItems: 0,
                                          createdAt: .now)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            ListDetailPlaceholderView(list: missing)
        }.environment(AppContainer.preview))
        window.makeKeyAndVisible()
    }

    private var textFields: [UITextField] {
        window.rootViewController?.presentedViewController.map { Self.textFields(in: $0.view) } ?? []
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
