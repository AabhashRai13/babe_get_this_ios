import SwiftUI
import XCTest
@testable import BabeGetThis

/// The lists screen in a window, driven through its view model: what SwiftUI really presents.
@MainActor
final class ListsViewSheetTests: XCTestCase {
    private var viewModel: ListsViewModel!
    private var openedLists: [String] = []
    private var sheetWasUpWhenOpening = false
    private var app: AppHost!

    override func setUp() async throws {
        viewModel = try guestOnAnEmptyDatabase()
        app = try await AppHost(hosting: listsScreen)
    }

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTheNameSheetFollowsTheChooser() async {
        viewModel.startCreating()
        await app.waitFor(String(localized: .createListType))

        viewModel.pickType()

        await app.waitFor(String(localized: .shoppingListCreateTitle))
        XCTAssertFalse(app.labels.contains(String(localized: .createListType)), "the chooser is gone")
    }

    func testTheNameSheetFollowsVoice() async {
        viewModel.isVoicePresented = true
        await app.waitUntil("never saw the voice sheet") { app.isShowingASheet }

        viewModel.typeInsteadOfVoice()

        await app.waitFor(String(localized: .shoppingListCreateTitle))
    }

    func testSignInFollowsTheJoinPrompt() async {
        viewModel.startJoining()
        await app.waitFor(AuthPromptContent.share.title)

        viewModel.promptSignIn()

        await app.waitFor(String(localized: .authWelcome))
    }

    // SwiftUI reports no dismissal for a sheet replaced before it reached the screen.
    func testASheetReplacedBeforeItAppearedStillGivesWayToTheNext() async {
        viewModel.startCreating()
        viewModel.pickType()

        await app.waitFor(String(localized: .shoppingListCreateTitle))
    }

    func testANewListOpensOnceItsNameSheetIsGone() async {
        viewModel.pickType()
        await app.waitFor(String(localized: .shoppingListCreateTitle))

        await viewModel.confirmCreate(named: "Weekly")

        await app.waitUntil("the new list never opened") { !openedLists.isEmpty }
        XCTAssertEqual(openedLists, ["Weekly"])
        XCTAssertFalse(sheetWasUpWhenOpening)
    }

    func testAFailedCreateShowsItsErrorOverTheNameSheet() async {
        viewModel.pickType()
        await app.waitFor(String(localized: .shoppingListCreateTitle))

        await viewModel.confirmCreate(named: "")

        await app.waitUntil("never saw the error alert") { topController is UIAlertController }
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

    private var listsScreen: some View {
        NavigationStack {
            ListsView(viewModel: viewModel, settings: .forTests(consent: InMemoryTelemetryConsentStore()),
                      onOpenList: { [weak self] list in self?.recordOpening(list) })
        }
        .environment(AppContainer.preview)
    }

    private func recordOpening(_ list: ShoppingListSummary) {
        openedLists.append(list.name)
        sheetWasUpWhenOpening = app.isShowingASheet
    }

    private var topController: UIViewController? {
        var top = app.presentedSheet
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
