import SwiftUI
import XCTest
@testable import BabeGetThis

/// The whole app in a window, tapped from sheet to sheet by a guest with no lists.
@MainActor
final class SheetPresentationTests: XCTestCase {
    private let create = String(localized: .shoppingListEmptyCta)
    private let suiteName = "sheet-presentation-test-\(UUID().uuidString)"
    private var scratch: ScratchMarkers!
    private var container: AppContainer!
    private var app: AppHost!

    override func setUp() async throws {
        scratch = ScratchMarkers()
        container = try .guest(on: .lists, defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)),
                               markers: scratch.markers)
        app = try await AppHost(container)
    }

    override func tearDown() async throws {
        app?.close()
        app = nil
        container = nil
        scratch.remove()
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    func testTheNameSheetFollowsTheChooser() async throws {
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        XCTAssertEqual(container.lists.sheets.presented, .name)
        XCTAssertFalse(app.labels.contains(String(localized: .createListVoice)), "the chooser is gone")
    }

    func testTheListsStayBusyForTheWholeHandoff() async throws {
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        var sawIdle = false
        await app.waitUntil("the name sheet never opened") {
            if !container.lists.isSheetPresented { sawIdle = true }
            return container.lists.sheets.presented == .name
        }
        XCTAssertFalse(sawIdle, "isSheetPresented dropped to false between the two sheets")
    }

    // The lists' own "Sign in" pill stays behind the prompt, so the prompt's button is found by identifier.
    func testAGuestsVoiceChoiceLeadsToThePromptAndThenToSignIn() async throws {
        try await app.tap(create)
        try await app.tap(String(localized: .createListVoice))
        await app.waitFor(AuthPromptContent.voice.title)
        try await app.tap(AuthPromptContent.confirmTitle, identifier: "authPrompt.login")
        await app.waitFor(String(localized: .authWelcome))
        XCTAssertEqual(container.lists.sheets.presented, .auth(.login))
    }

    func testCancellingTheNameSheetLeavesNoSheet() async throws {
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        try await app.tap(String(localized: .cancel))
        await app.waitUntil("a sheet stayed up after Cancel") {
            !container.lists.isSheetPresented && !app.isShowingASheet
        }
        XCTAssertNil(container.lists.sheets.presented)
        XCTAssertNil(container.lists.sheets.pending)
    }

    func testCreatingTheListClosesTheNameSheet() async throws {
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        await container.lists.confirmCreate(named: "Weekly")
        await app.waitUntil("the name sheet stayed up after creating") { !container.lists.isSheetPresented }
    }
}

/// Each prompt on its own in a sheet: its height, what it shows and what its buttons do.
@MainActor
final class PromptSheetTests: XCTestCase {
    private var app: AppHost!
    private var calls: [String] = []

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTheNameSheetFitsItsTitleFieldAndButtons() async throws {
        try await present(CreateListDialog(onDismiss: { self.calls.append("dismiss") }, onConfirm: { _ in }))

        await app.waitFor(String(localized: .shoppingListCreateTitle))
        await waitForAFittedSheet()
        XCTAssertNotNil(app.element(String(localized: .shoppingListNameHint), identifier: "lists.nameField"))
        XCTAssertNotNil(app.element(String(localized: .create), identifier: "lists.dialog.confirm"))
        XCTAssertFalse(app.isEnabled(String(localized: .create)), "nothing to create without a name")
        try await app.tap(String(localized: .cancel), identifier: "lists.dialog.cancel")
        XCTAssertEqual(calls, ["dismiss"])
    }

    func testTheRenameSheetOffersToSaveTheCurrentName() async throws {
        var outcome: CreateListDialogState.Outcome?
        try await present(CreateListDialog(currentName: "Weekly", onDismiss: {}, onConfirm: { outcome = $0 }))

        await app.waitFor(String(localized: .shoppingListEditTitle))
        try await app.tap(String(localized: .save))
        XCTAssertEqual(outcome, .rename("Weekly"))
    }

    func testTheSignInPromptFitsItsText() async throws {
        try await presentTheSignInPrompt()

        await app.waitFor(AuthPromptContent.share.title)
        await app.waitFor(AuthPromptContent.share.body)
        await waitForAFittedSheet()
    }

    func testSignInOnlySignsIn() async throws {
        try await presentTheSignInPrompt()
        try await app.tap(AuthPromptContent.confirmTitle, identifier: "authPrompt.login")
        XCTAssertEqual(calls, ["login"])
    }

    func testCreateAccountOnlyRegisters() async throws {
        try await presentTheSignInPrompt()
        try await app.tap(AuthPromptContent.dismissTitle, identifier: "authPrompt.register")
        XCTAssertEqual(calls, ["register"])
    }

    func testTheJoinSheetFitsItsFieldErrorAndButtons() async throws {
        let field = JoinListViewModel()
        field.updateCode("ABC234")
        try await present(JoinListDialog(model: field, error: "No such list", isJoining: false,
                                         onDismiss: { self.calls.append("dismiss") },
                                         onJoin: { self.calls.append("join \($0)") }))

        await app.waitFor(JoinListCopy.title)
        await app.waitFor("No such list")
        await waitForAFittedSheet()
        XCTAssertEqual(app.labels.filter { $0 == JoinListCopy.fieldLabel }.count, 1, "in \(app.labels)")
        XCTAssertEqual(app.element(JoinListCopy.fieldLabel)?.accessibilityValue, "ABC234")
        try await app.tap(JoinListCopy.join, identifier: "join.confirm")
        try await app.tap(JoinListCopy.cancel, identifier: "join.cancel")
        XCTAssertEqual(calls, ["join ABC234", "dismiss"])
    }

    // MARK: - Helpers

    private func presentTheSignInPrompt() async throws {
        try await present(AuthPromptDialog(content: .share,
                                           onLogin: { self.calls.append("login") },
                                           onRegister: { self.calls.append("register") },
                                           onDismiss: { self.calls.append("dismiss") }))
    }

    private func present(_ prompt: some View) async throws {
        app = try await AppHost(hosting: Color.clear.sheet(isPresented: .constant(true)) { prompt })
    }

    private func waitForAFittedSheet(file: StaticString = #filePath, line: UInt = #line) async {
        let halfTheWindow = app.window.bounds.height / 2
        var height: CGFloat { app.presentedSheet?.view.frame.height ?? .infinity }
        await app.waitUntil("the sheet is \(height) pt tall", file: file, line: line) { height < halfTheWindow }
    }
}
