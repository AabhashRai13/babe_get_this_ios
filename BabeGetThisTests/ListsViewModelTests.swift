import XCTest
@testable import BabeGetThis

/// The lists overview on a real in-memory database (Android ShoppingListViewModel and the
/// ShoppingListComponentsTest card/tab/greeting cases that are logic rather than layout).
@MainActor
final class ListsViewModelTests: XCTestCase {
    private var db: AppDatabase!
    private var observation: Task<Void, Never>?

    override func setUp() async throws {
        db = try AppDatabase.inMemory()
    }

    override func tearDown() async throws {
        observation?.cancel()
        observation = nil
    }

    // MARK: - Helpers

    private func repository(_ auth: AuthStateManager) -> ShoppingListRepository {
        ShoppingListRepository(
            listDao: db.lists, itemDao: db.items, categoryDao: db.categories, authStateManager: auth,
            syncKicker: CountingSyncKicker(), safeCall: SafeCall(reporter: SilentAppErrorReporter()))
    }

    /// A view model following the database, as the screen's `.task` runs it.
    private func observedViewModel(_ auth: AuthStateManager = authStateFor(nil)) -> ListsViewModel {
        let vm = ListsViewModel(repository: repository(auth), authState: auth, analytics: NoopListsAnalytics())
        observation = Task { await vm.observeLists() }
        return vm
    }

    private func seedList(_ id: String, createdAt: Int64 = TestData.t0, accountId: String? = nil,
                          items: Int = 0, picked: Int = 0) async throws {
        try await db.lists.insertList(TestData.listEntity(id: id, name: id, createdAt: createdAt).with {
            $0.accountId = accountId
        })
        for index in 0..<items {
            try await db.items.insertItems([
                TestData.itemEntity(id: "\(id)-\(index)", listId: id, isPickedUp: index < picked),
            ])
        }
    }

    private func seedNamedLists(_ ids: [String], name: String) async throws {
        for (index, id) in ids.enumerated() {
            try await db.lists.insertList(TestData.listEntity(id: id, name: name, createdAt: TestData.t0 + Int64(index)))
        }
    }

    private func waitUntil(timeout: TimeInterval = 3, line: UInt = #line,
                           _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return XCTFail("timed out", line: line) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func list(_ id: String, total: Int, picked: Int, createdAt: Date = .now) -> ShoppingListSummary {
        .init(id: id, name: id, totalItems: total, pickedUpItems: picked, createdAt: createdAt)
    }

    // MARK: - Lists from the database (HOME-03)

    func testListsComeFromDatabaseNewestCreatedFirst() async throws {
        try await seedList("old", createdAt: TestData.t0)
        try await seedList("new", createdAt: TestData.t0 + TestData.day)
        let vm = observedViewModel()

        try await waitUntil { vm.lists.count == 2 }
        XCTAssertEqual(vm.lists.map(\.id), ["new", "old"])
    }

    func testListsUpdateLiveWhenTheDatabaseChanges() async throws {
        try await seedList("groceries")
        let vm = observedViewModel()
        // The first emission is in (the list, still empty) before anything else changes, so
        // the counts below can only come from a later, live emission.
        try await waitUntil { vm.lists.count == 1 }
        XCTAssertEqual(vm.lists.first?.totalItems, 0)

        try await db.items.insertItems([
            TestData.itemEntity(id: "i1", listId: "groceries", isPickedUp: true),
            TestData.itemEntity(id: "i2", listId: "groceries"),
        ])

        try await waitUntil { vm.lists.first?.totalItems == 2 }
        XCTAssertEqual(vm.lists.first?.pickedUpItems, 1)
    }

    func testSignedInUserSeesOnlyTheirAccountLists() async throws {
        try await seedList("guest")
        try await seedList("mine", accountId: "u1")
        try await seedList("theirs", accountId: "u2")
        let vm = observedViewModel(authStateFor("u1"))

        try await waitUntil { !vm.lists.isEmpty }
        XCTAssertEqual(vm.lists.map(\.id), ["mine"])
    }

    func testSplitsActiveAndCompleted() async throws {
        try await seedList("empty")
        try await seedList("partial", items: 3, picked: 1)
        try await seedList("done", items: 2, picked: 2)
        let vm = observedViewModel()

        try await waitUntil { vm.lists.count == 3 }
        XCTAssertEqual(Set(vm.activeLists.map(\.id)), ["empty", "partial"])
        XCTAssertEqual(vm.completedLists.map(\.id), ["done"])
    }

    func testCreateListGoesThroughTheRepositoryAndSwitchesToActive() async throws {
        let vm = observedViewModel()
        vm.selectedTab = .completed

        let id = await vm.createList(named: "  Groceries \n")

        XCTAssertNotNil(id)
        XCTAssertEqual(vm.selectedTab, .active)
        try await waitUntil { vm.lists.count == 1 }
        XCTAssertEqual(vm.lists.first?.name, "Groceries")
        XCTAssertEqual(vm.lists.first?.id, id)
    }

    func testCreateListRejectsBlankName() async throws {
        let vm = observedViewModel()

        let id = await vm.createList(named: "   ")

        XCTAssertNil(id)
        XCTAssertEqual(vm.errorMessage, "List name can't be empty.")
        let stored = try await db.lists.listsWithItemCount(accountId: nil)
        XCTAssertTrue(stored.isEmpty)
    }

    // MARK: - Delete, undo and rename (HOME-09, HOME-10, HOME-11)

    func testDeleteThenUndoRestoresList() async throws {
        try await seedList("groceries", items: 3, picked: 3)
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 1 }
        XCTAssertTrue(vm.lists[0].isCompleted)

        await vm.deleteList(id: "groceries")

        XCTAssertEqual(vm.undoMessage, "groceries deleted")
        try await waitUntil { vm.lists.isEmpty }

        await vm.undoDelete()

        XCTAssertNil(vm.undoMessage)
        try await waitUntil { vm.lists.count == 1 }
        // The items came back with the list, so it is still completed.
        XCTAssertEqual(vm.lists.first?.totalItems, 3)
        XCTAssertTrue(vm.lists[0].isCompleted)
    }

    func testUndoWithNothingDeletedDoesNothing() async throws {
        let vm = observedViewModel()
        await vm.undoDelete()
        XCTAssertNil(vm.errorMessage)
        XCTAssertTrue(vm.lists.isEmpty)
    }

    func testDeletingUnknownListOffersNoUndo() async throws {
        let vm = observedViewModel()
        await vm.deleteList(id: "missing")
        XCTAssertNil(vm.undoMessage)
    }

    func testDismissUndoClearsTheSnackbar() async throws {
        try await seedList("a")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 1 }
        await vm.deleteList(id: "a")
        let offer = try XCTUnwrap(vm.undoOffer)
        vm.dismissUndo(offer)
        XCTAssertNil(vm.undoMessage)
    }

    func testAnUndoThatTimedOutNoLongerRestores() async throws {
        try await seedList("a")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 1 }
        await vm.deleteList(id: "a")

        vm.dismissUndo(try XCTUnwrap(vm.undoOffer))
        await vm.undoDelete()

        let stored = try await db.lists.listRaw(id: "a")
        XCTAssertNil(stored, "a guest delete is a hard delete, and nothing brought it back")
    }

    // The screen keys the snackbar's 4 s timer on the offer. Keyed on the text, a second delete
    // of a list with the same name kept the first delete's timer and lost most of its Undo.
    func testDeletingTwoListsWithTheSameNameMakesTwoUndoOffers() async throws {
        try await seedNamedLists(["a", "b"], name: "Groceries")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 2 }

        await vm.deleteList(id: "a")
        let first = try XCTUnwrap(vm.undoOffer)
        await vm.deleteList(id: "b")
        let second = try XCTUnwrap(vm.undoOffer)

        XCTAssertEqual(first.message, "Groceries deleted")
        XCTAssertEqual(second.message, "Groceries deleted")
        XCTAssertNotEqual(first, second)
    }

    func testTheFirstDeletesTimeoutLeavesTheSecondDeletesUndoOnOffer() async throws {
        try await seedNamedLists(["a", "b"], name: "Groceries")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 2 }
        await vm.deleteList(id: "a")
        let first = try XCTUnwrap(vm.undoOffer)
        await vm.deleteList(id: "b")
        let second = try XCTUnwrap(vm.undoOffer)

        vm.dismissUndo(first)

        XCTAssertEqual(vm.undoOffer, second)
        await vm.undoDelete()
        try await waitUntil { vm.lists.map(\.id) == ["b"] }
    }

    // The snackbar's timer lives in the lists screen, which sign-out tears down, while this
    // view model lives on. Without this the next account is offered "groceries deleted · Undo",
    // and the restore re-creates the old account's list under the new one.
    func testSigningOutWithdrawsAPendingUndo() async throws {
        let auth = AuthStateManager(tokenStore: InMemoryTokenStore())
        auth.initialize()
        auth.login(token: "t", userId: "user-a", userName: "A", userEmail: "a@x.y")
        try await seedList("groceries", accountId: "user-a", items: 2)
        let vm = observedViewModel(auth)
        try await waitUntil { vm.lists.count == 1 }
        await vm.deleteList(id: "groceries")
        XCTAssertEqual(vm.undoMessage, "groceries deleted")

        // Sign-out takes the account's lists off the phone (SyncEngine.evictAccountLists), then
        // ends the session; someone else signs in.
        try await db.lists.deleteAccountLists()
        auth.logout()
        auth.login(token: "t2", userId: "user-b", userName: "B", userEmail: "b@x.y")

        XCTAssertNil(vm.undoMessage)
        await vm.undoDelete()
        let stored = try await db.lists.listRaw(id: "groceries")
        XCTAssertNil(stored, "user-a's list must not come back as user-b's")
    }

    func testRenameListUpdatesTheName() async throws {
        try await seedList("a")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 1 }
        vm.startRenaming(id: "a")
        XCTAssertEqual(vm.renamingList?.id, "a")

        await vm.renameList(id: "a", to: "  Hardware ")

        XCTAssertNil(vm.renamingList)
        try await waitUntil { vm.lists.first?.name == "Hardware" }
    }

    func testRenameToBlankReportsErrorAndKeepsDialog() async throws {
        try await seedList("a")
        let vm = observedViewModel()
        try await waitUntil { vm.lists.count == 1 }
        vm.startRenaming(id: "a")

        await vm.renameList(id: "a", to: "   ")

        XCTAssertEqual(vm.errorMessage, "List name can't be empty.")
        XCTAssertNotNil(vm.renamingList)
    }

    // MARK: - Create chooser and voice gate (HOME-12, AUTH-10, VOICE-08)

    func testCreateOpensTheChooser() {
        let vm = observedViewModel()
        vm.startCreating()
        XCTAssertTrue(vm.isChooserPresented)
        vm.sheetSwipedAway()
        XCTAssertFalse(vm.isChooserPresented)
    }

    func testPickTypeClosesChooserAndOpensNameDialog() {
        let vm = observedViewModel()
        vm.startCreating()
        vm.pickType()
        XCTAssertFalse(vm.isChooserPresented)
        XCTAssertTrue(vm.isNamingList)
    }

    func testVoiceRequiresAuthenticated() {
        let guest = observedViewModel(authStateFor(nil))
        guest.startCreating()
        guest.pickVoice()
        XCTAssertFalse(guest.isChooserPresented)
        XCTAssertFalse(guest.isVoicePresented)
        XCTAssertEqual(guest.authPrompt, .voice)

        let signedIn = observedViewModel(authStateFor("u1"))
        signedIn.startCreating()
        signedIn.pickVoice()
        XCTAssertFalse(signedIn.isChooserPresented)
        XCTAssertTrue(signedIn.isVoicePresented)
        XCTAssertNil(signedIn.authPrompt)
    }

    func testExpiredSessionIsPromptedLikeAGuest() {
        let tokens = InMemoryTokenStore()
        tokens.saveUserId("u1")
        let auth = AuthStateManager(tokenStore: tokens)
        auth.initialize()
        let vm = ListsViewModel(repository: repository(auth), authState: auth, analytics: NoopListsAnalytics())
        vm.pickVoice()
        XCTAssertEqual(vm.authPrompt, .voice)
        XCTAssertFalse(vm.isVoicePresented)
    }

    func testDismissAuthPromptClearsIt() {
        let vm = observedViewModel()
        vm.pickVoice()
        vm.sheetSwipedAway()
        XCTAssertNil(vm.authPrompt)
    }

    func testPromptSignInOpensLogin() {
        let vm = observedViewModel()
        vm.pickVoice()
        vm.promptSignIn()
        XCTAssertNil(vm.authPrompt)
        XCTAssertEqual(vm.authRoute, .login)
    }

    func testPromptCreateAccountOpensRegister() {
        let vm = observedViewModel()
        vm.pickVoice()
        vm.promptCreateAccount()
        XCTAssertNil(vm.authPrompt)
        XCTAssertEqual(vm.authRoute, .register)
    }

    // MARK: - Create from the name dialog (HOME-11)

    func testCreateClosesTheDialogAndOpensTheNewList() async throws {
        let vm = observedViewModel()
        vm.pickType()

        await vm.confirmCreate(named: "Groceries")

        XCTAssertFalse(vm.isNamingList)
        XCTAssertFalse(vm.isCreatingList)
        let opened = try XCTUnwrap(vm.openListRequest)
        XCTAssertEqual(opened.name, "Groceries")
        let stored = try await db.lists.list(id: opened.id)
        XCTAssertEqual(stored?.name, "Groceries", "the list opened is the one just created")
        vm.didOpenRequestedList()
        XCTAssertNil(vm.openListRequest)
    }

    func testAFailedCreateKeepsTheDialogOpenAndOpensNothing() async throws {
        let vm = observedViewModel()
        vm.pickType()

        await vm.confirmCreate(named: "   ")

        XCTAssertTrue(vm.isNamingList)
        XCTAssertNil(vm.openListRequest)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isCreatingList)
    }

    // MARK: - Tabs, panes and date buckets (HOME-05, HOME-08)

    func testPaneFollowsTab() {
        let vm = ListsViewModel(lists: [list("a", total: 1, picked: 0), list("b", total: 1, picked: 1)])
        XCTAssertEqual(vm.pane(for: .active).sections.flatMap(\.lists).map(\.id), ["a"])
        XCTAssertEqual(vm.pane(for: .completed).sections.flatMap(\.lists).map(\.id), ["b"])
    }

    func testPaneGroupsListsByCreatedDateInOrder() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2024, month: 6, day: 25, hour: 12))!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let lastYear = calendar.date(byAdding: .year, value: -1, to: now)!
        let vm = ListsViewModel(lists: [
            list("t1", total: 1, picked: 0, createdAt: now),
            list("t2", total: 1, picked: 0, createdAt: now.addingTimeInterval(-60)),
            list("y", total: 1, picked: 0, createdAt: yesterday),
            list("o", total: 1, picked: 0, createdAt: lastYear),
        ])

        let sections = vm.pane(for: .active, now: now, calendar: calendar).sections

        XCTAssertEqual(sections.map(\.period), [.today, .yesterday, .older])
        XCTAssertEqual(sections.map { $0.lists.map(\.id) }, [["t1", "t2"], ["y"], ["o"]])
    }

    func testEmptyTabMessages() {
        let vm = ListsViewModel(lists: [list("done", total: 1, picked: 1)])
        XCTAssertTrue(vm.pane(for: .active).isEmpty)
        XCTAssertEqual(vm.pane(for: .active).emptyMessage, "All done! All your lists are completed.")
        XCTAssertEqual(vm.pane(for: .completed).emptyMessage, "No completed lists yet")
    }

    func testTabIconsAreOutlinedWhenInactiveAndFilledWhenActive() {
        XCTAssertEqual(ListsViewModel.Tab.active.systemImage(selected: false), "cart")
        XCTAssertEqual(ListsViewModel.Tab.active.systemImage(selected: true), "cart.fill")
        XCTAssertEqual(ListsViewModel.Tab.completed.systemImage(selected: false), "checkmark.circle")
        XCTAssertEqual(ListsViewModel.Tab.completed.systemImage(selected: true), "checkmark.circle.fill")
        XCTAssertEqual(ListsViewModel.Tab.allCases.map(\.title), ["Active", "Completed"])
    }

    // MARK: - Greeting (HOME-18)

    func testGreetingShowsOnActiveTabOnly() {
        let vm = ListsViewModel(lists: [list("a", total: 2, picked: 0), list("done", total: 1, picked: 1)])
        XCTAssertTrue(vm.pane(for: .active).showsGreeting)
        XCTAssertFalse(vm.pane(for: .completed).showsGreeting)
    }

    func testGreetingSummaryCountsOnlyActiveLists() {
        let vm = ListsViewModel(lists: [list("a", total: 7, picked: 3), list("b", total: 5, picked: 0),
                                        list("done", total: 2, picked: 2)])
        XCTAssertEqual(vm.greetingSummary, "2 lists · 9 items to get")
    }

    func testGreetingUsesTheSignedInUsersFirstName() {
        let tokens = InMemoryTokenStore()
        tokens.saveUserId("u1")
        tokens.saveToken("t")
        tokens.saveUserName("Aabhash Rai")
        let auth = AuthStateManager(tokenStore: tokens)
        auth.initialize()
        let vm = ListsViewModel(repository: repository(auth), authState: auth, analytics: NoopListsAnalytics())

        XCTAssertEqual(vm.greetingTitle(hour: 14), "Good afternoon, Aabhash")
    }

    func testGreetingStaysImpersonalForGuests() {
        let auth = authStateFor(nil)
        let vm = ListsViewModel(repository: repository(auth), authState: auth, analytics: NoopListsAnalytics())
        XCTAssertEqual(vm.greetingTitle(hour: 9), "Good morning")
    }

    // MARK: - Adoption notice (HOME-15)

    func testAdoptionNoticeShownOnce() async throws {
        let suite = "ListsViewModelTests-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = PrefsListOwnershipStore(defaults: UserDefaults(suiteName: suite)!)
        let auth = authStateFor("u1")
        let vm = ListsViewModel(repository: repository(auth), authState: auth, ownership: store,
                                analytics: NoopListsAnalytics())
        let following = Task { await vm.observeAdoptionNotice() }
        defer { following.cancel() }
        XCTAssertEqual(vm.adoptionNotice, 0)

        // A claim (F29) writes the count; the screen picks it up live.
        store.setAdoptionNotice(2)
        try await waitUntil { vm.adoptionNotice == 2 }
        XCTAssertTrue(vm.isAdoptionNoticePresented)

        // A second claim while it shows adds to the count (SyncEngine.claimDeviceLists).
        store.setAdoptionNotice(store.adoptionNotice + 1)
        try await waitUntil { vm.adoptionNotice == 3 }
        XCTAssertEqual(vm.adoptionNoticeShownCount, 3)

        // One dismiss clears the combined total.
        vm.dismissAdoptionNotice()

        XCTAssertEqual(vm.adoptionNotice, 0)
        XCTAssertFalse(vm.isAdoptionNoticePresented)
        XCTAssertEqual(store.adoptionNotice, 0, "the pending count is cleared in the store")
        // A new screen over the same store doesn't show it again.
        let again = ListsViewModel(repository: repository(auth), authState: auth, ownership: store,
                                   analytics: NoopListsAnalytics())
        XCTAssertEqual(again.adoptionNotice, 0)
    }

    // The closing alert keeps the count it showed: dismissing never makes it read "Your 0 lists".
    func testDismissingKeepsTheShownCount() async throws {
        let store = FakeListOwnershipStore()
        let auth = authStateFor("u1")
        store.setAdoptionNotice(2)
        let vm = ListsViewModel(repository: repository(auth), authState: auth, ownership: store,
                                analytics: NoopListsAnalytics())
        XCTAssertEqual(vm.adoptionNoticeShownCount, 2)

        vm.dismissAdoptionNotice()

        XCTAssertFalse(vm.isAdoptionNoticePresented)
        XCTAssertEqual(vm.adoptionNoticeShownCount, 2)
    }

    // A claim lands right after signing in, while the auth sheet is still up on this screen:
    // the notice waits until the sheet has gone.
    func testTheNoticeWaitsUntilNoSheetIsUp() async throws {
        let store = FakeListOwnershipStore()
        let auth = authStateFor("u1")
        let vm = ListsViewModel(repository: repository(auth), authState: auth, ownership: store,
                                analytics: NoopListsAnalytics())
        let following = Task { await vm.observeAdoptionNotice() }
        defer { following.cancel() }
        vm.authRoute = .login

        store.setAdoptionNotice(1)
        try await waitUntil { vm.adoptionNotice == 1 }
        XCTAssertFalse(vm.isAdoptionNoticePresented, "held while the auth sheet is up")

        vm.authRoute = nil
        XCTAssertFalse(vm.isAdoptionNoticePresented, "held while the sheet slides away")
        vm.sheetDidDismiss()
        XCTAssertTrue(vm.isAdoptionNoticePresented)

        // The other sheets on this screen hold it too.
        vm.startCreating()
        XCTAssertFalse(vm.isAdoptionNoticePresented)
        vm.sheetSwipedAway()
        vm.isVoicePresented = true
        XCTAssertFalse(vm.isAdoptionNoticePresented)
        vm.sheetDidDismiss()
        vm.isVoicePresented = false
        vm.sheetDidDismiss()
        XCTAssertTrue(vm.isAdoptionNoticePresented)
        XCTAssertEqual(vm.adoptionNotice, 1, "holding it never clears it")
    }

    // MARK: - List card (HOME-17)

    func testCompletedCardShowsCheckAndItemCount() {
        let card = ListCardContent(list: list("Groceries", total: 5, picked: 5), isCompletedTab: true)
        XCTAssertEqual(card.systemImage, "checkmark")
        XCTAssertEqual(card.subtitle, "5 items")
        XCTAssertTrue(card.isNameMuted)

        let single = ListCardContent(list: list("One", total: 1, picked: 1), isCompletedTab: true)
        XCTAssertEqual(single.subtitle, "1 item")
    }

    func testActiveCardShowsCartAndProgress() {
        let card = ListCardContent(list: list("Groceries", total: 5, picked: 3), isCompletedTab: false)
        XCTAssertEqual(card.systemImage, "cart")
        XCTAssertEqual(card.subtitle, "3/5 items")
        XCTAssertFalse(card.isNameMuted)
        XCTAssertEqual(ListCardContent(list: list("x", total: 5, picked: 0), isCompletedTab: false).subtitle, "0/5 items")
        XCTAssertEqual(ListCardContent(list: list("x", total: 1, picked: 0), isCompletedTab: false).subtitle, "0/1 item")
    }

    func testEmptyListSubtitleIsNoItemsYet() {
        let empty = list("Groceries", total: 0, picked: 0)
        XCTAssertEqual(ListCardContent(list: empty, isCompletedTab: false).subtitle, "No items yet")
        XCTAssertEqual(ListCardContent(list: empty, isCompletedTab: true).subtitle, "No items yet")
    }

    // MARK: - Empty tabs

    func testAnEmptyActiveTabCelebratesAndAnEmptyCompletedTabSleeps() {
        let active = ListsViewModel.Pane(tab: .active, showsGreeting: false, sections: [])
        let completed = ListsViewModel.Pane(tab: .completed, showsGreeting: false, sections: [])
        XCTAssertEqual(active.emptyLook, PebbleLook(expression: .joyful))
        XCTAssertTrue(active.emptyShowsHearts)
        XCTAssertEqual(completed.emptyLook, PebbleLook(expression: .sleepy))
        XCTAssertFalse(completed.emptyShowsHearts)
    }
}

final class GreetingTests: XCTestCase {
    func testPrefixByHour() {
        XCTAssertEqual(Greeting.prefix(hour: 0), "Good morning")
        XCTAssertEqual(Greeting.prefix(hour: 11), "Good morning")
        XCTAssertEqual(Greeting.prefix(hour: 12), "Good afternoon")
        XCTAssertEqual(Greeting.prefix(hour: 16), "Good afternoon")
        XCTAssertEqual(Greeting.prefix(hour: 17), "Good evening")
    }

    func testTitleUsesFirstNameOnly() {
        XCTAssertEqual(Greeting.title(hour: 14, userName: "Aabhash Rai"), "Good afternoon, Aabhash")
        XCTAssertEqual(Greeting.title(hour: 14, userName: "  "), "Good afternoon")
        XCTAssertEqual(Greeting.title(hour: 14, userName: nil), "Good afternoon")
    }

    func testSummaryPlurals() {
        XCTAssertEqual(Greeting.summary(listCount: 1, itemsToGet: 1), "1 list · 1 item to get")
        XCTAssertEqual(Greeting.summary(listCount: 3, itemsToGet: 14), "3 lists · 14 items to get")
        XCTAssertEqual(Greeting.summary(listCount: 0, itemsToGet: 0), "0 lists · nothing to pick up yet")
        XCTAssertEqual(Greeting.summary(listCount: 1, itemsToGet: 0), "1 list · nothing to pick up yet")
        XCTAssertEqual(Greeting.summary(listCount: 3, itemsToGet: 1), "3 lists · 1 item to get")
    }

    func testProgressPluralisedOnTotal() {
        XCTAssertEqual(Greeting.progress(picked: 0, total: 1), "0/1 item")
        XCTAssertEqual(Greeting.progress(picked: 3, total: 7), "3/7 items")
    }
}
