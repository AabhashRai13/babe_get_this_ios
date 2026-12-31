import XCTest

/// The journeys every user makes, through the real app on its sample lists. `-sampleData` keeps the
/// lists in memory and off the network, so each test starts from the same data.
@MainActor
final class SampleListsUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        app.launchArguments = ["-sampleData"]
        app.launch()
    }

    func testOpeningAListShowsItsItems() {
        element("lists.card.sample-sunday-roast").tapWhenReady()

        XCTAssertTrue(element("Lamb leg").waitForExistence(timeout: 10))
    }

    func testCreatingAListOpensItEmpty() {
        element("lists.create").tapWhenReady()
        element("chooser.type").tapWhenReady()
        let nameField = element("lists.nameField")
        nameField.tapWhenReady()
        nameField.typeText("Camping")
        element("lists.dialog.confirm").tapWhenReady()

        XCTAssertTrue(element("add-first-item-button").waitForExistence(timeout: 10))
    }

    func testSettingsOpenFromTheListsScreen() {
        element("lists.settings").tapWhenReady()

        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 10))
    }

    private func element(_ identifierOrLabel: String) -> XCUIElement {
        app.descendants(matching: .any)[identifierOrLabel].firstMatch
    }
}

private extension XCUIElement {
    @MainActor
    func tapWhenReady(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 10), "\(self) never appeared", file: file, line: line)
        tap()
    }
}
