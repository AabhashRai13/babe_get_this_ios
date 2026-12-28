import SwiftUI
import XCTest
@testable import BabeGetThis

/// The lists screen in a window, driven through its view model: what SwiftUI really presents.
@MainActor
final class ListsViewSheetTests: XCTestCase {
    private var viewModel: ListsViewModel!
    private var openedLists: [String] = []
    private var sheetWasUpWhenOpening = false
    private var window: UIWindow!

    override func setUp() async throws {
        XCTAssertTrue(HostedView.accessibilityEnabled, "could not enable accessibility automation")
        viewModel = try guestOnAnEmptyDatabase()
        try hostTheListsScreen()
    }

    override func tearDown() async throws {
        window.isHidden = true
        window = nil
    }

    func testTheNameSheetFollowsTheChooser() async {
        viewModel.startCreating()
        await waitFor("the chooser") { self.shows(String(localized: .createListType)) }

        viewModel.pickType()

        await waitFor("the name sheet") { self.shows(String(localized: .shoppingListCreateTitle)) }
        XCTAssertFalse(shows(String(localized: .createListType)), "the chooser is gone")
    }

    func testTheNameSheetFollowsVoice() async {
        viewModel.isVoicePresented = true
        await waitFor("the voice sheet") { self.isASheetUp }

        viewModel.typeInsteadOfVoice()

        await waitFor("the name sheet") { self.shows(String(localized: .shoppingListCreateTitle)) }
    }

    func testSignInFollowsTheJoinPrompt() async {
        viewModel.startJoining()
        await waitFor("the prompt") { self.shows(AuthPromptContent.share.title) }

        viewModel.promptSignIn()

        await waitFor("Login") { self.shows(String(localized: .authWelcome)) }
    }

    // SwiftUI reports no dismissal for a sheet replaced before it reached the screen.
    func testASheetReplacedBeforeItAppearedStillGivesWayToTheNext() async {
        viewModel.startCreating()
        viewModel.pickType()

        await waitFor("the name sheet") { self.shows(String(localized: .shoppingListCreateTitle)) }
    }

    func testANewListOpensOnceItsNameSheetIsGone() async {
        viewModel.pickType()
        await waitFor("the name sheet") { self.shows(String(localized: .shoppingListCreateTitle)) }

        await viewModel.confirmCreate(named: "Weekly")

        await waitFor("the new list") { !self.openedLists.isEmpty }
        XCTAssertEqual(openedLists, ["Weekly"])
        XCTAssertFalse(sheetWasUpWhenOpening)
    }

    func testAFailedCreateShowsItsErrorOverTheNameSheet() async {
        viewModel.pickType()
        await waitFor("the name sheet") { self.shows(String(localized: .shoppingListCreateTitle)) }

        await viewModel.confirmCreate(named: "")

        await waitFor("the error alert") { self.topController is UIAlertController }
        XCTAssertTrue(viewModel.isNamingList)
    }

    // MARK: - Helpers

    private func guestOnAnEmptyDatabase() throws -> ListsViewModel {
        let database = try AppDatabase.inMemory()
        let guest = authStateFor(nil)
        let repository = ShoppingListRepository(
            listDao: database.lists, itemDao: database.items, categoryDao: database.categories,
            authStateManager: guest, syncKicker: CountingSyncKicker(),
            safeCall: SafeCall(reporter: SilentAppErrorReporter()))
        return ListsViewModel(repository: repository, authState: guest, analytics: NoopListsAnalytics())
    }

    private func hostTheListsScreen() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: listsScreen)
        window.makeKeyAndVisible()
    }

    private var listsScreen: some View {
        NavigationStack {
            ListsView(viewModel: viewModel, telemetryConsent: InMemoryTelemetryConsentStore(),
                      onOpenList: { [weak self] list in self?.recordOpening(list) })
        }
        .environment(AppContainer.preview)
    }

    private func recordOpening(_ list: ShoppingListSummary) {
        openedLists.append(list.name)
        sheetWasUpWhenOpening = isASheetUp
    }

    private var isASheetUp: Bool { window.rootViewController?.presentedViewController != nil }

    private var topController: UIViewController? {
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private func shows(_ label: String) -> Bool {
        HostedView.elements(under: window).contains { $0.accessibilityLabel == label }
    }

    private func waitFor(_ what: String, line: UInt = #line, _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(8)
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("never saw \(what)", line: line) }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
