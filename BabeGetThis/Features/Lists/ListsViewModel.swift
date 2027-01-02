import Foundation
import Observation

/// Every sheet the lists screen can show. One is up at a time.
enum ListsSheet: Identifiable, Equatable {
    case chooser
    case name
    case rename(ShoppingListSummary)
    case voice
    case authPrompt(AuthPromptContent)
    case join
    case joinAuthPrompt
    case auth(ListsViewModel.AuthRoute)
    case profile

    var id: String {
        switch self {
        case .chooser: "chooser"
        case .name: "name"
        case .rename(let list): "rename.\(list.id)"
        case .voice: "voice"
        case .authPrompt(let content): "authPrompt.\(content.title)"
        case .join: "join"
        case .joinAuthPrompt: "joinAuthPrompt"
        case .auth(let route): "auth.\(route.id)"
        case .profile: "profile"
        }
    }
}

/// Lists overview state (Android `ShoppingListViewModel` + `ShoppingListUiState`).
/// The lists come live from the `ShoppingListRepository`: one owner's lists, newest
/// created first. `init(lists:)` is a fixed snapshot for previews.
@Observable
@MainActor
final class ListsViewModel {
    enum Tab: Int, CaseIterable, Identifiable, Comparable {
        case active
        case completed

        var id: Self { self }
        var title: String { self == .active ? String(localized: .tabActive) : String(localized: .tabCompleted) }

        /// Outlined when inactive, filled when active (Android TabPill).
        func systemImage(selected: Bool) -> String {
            switch self {
            case .active: selected ? "cart.fill" : "cart"
            case .completed: selected ? "checkmark.circle.fill" : "checkmark.circle"
            }
        }

        static func < (lhs: Tab, rhs: Tab) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// One date bucket of lists inside a tab.
    struct Section: Identifiable, Equatable {
        let period: TimePeriod
        let lists: [ShoppingListSummary]
        var id: TimePeriod { period }
    }

    /// Everything one tab's pane renders. Both tabs can be built at once, so the
    /// outgoing pane keeps its own data while it slides away.
    struct Pane: Equatable {
        let tab: Tab
        /// Greeting card only on the Active tab, as its first row.
        let showsGreeting: Bool
        let sections: [Section]
        var isEmpty: Bool { sections.isEmpty }

        var emptyMessage: String {
            tab == .active ? String(localized: .shoppingListAllCompleted) : String(localized: .shoppingListNoCompleted)
        }
    }

    /// Repository order: `createdAt` newest first.
    private(set) var lists: [ShoppingListSummary]
    /// False until the repository's first value arrives. Until then `lists` is only the
    /// initial empty array, so the screen shows neither the empty state nor the tabs.
    private(set) var hasLoadedLists: Bool
    var selectedTab: Tab = .active
    /// A failed write's message, for the screen to show once.
    var errorMessage: String?

    /// One per delete, so two lists with the same name deleted back to back are two offers:
    /// the screen keys the snackbar's timer on the offer, and the second delete gets its own 4 s.
    struct UndoOffer: Equatable {
        let id: Int
        let message: String
    }

    /// While the Undo snackbar is up.
    private(set) var undoOffer: UndoOffer?
    /// "<name> deleted", while the Undo snackbar is up.
    var undoMessage: String? { undoOffer?.message }

    /// The repository's own models, kept so a delete can be undone with every field.
    @ObservationIgnored private var domainLists: [ShoppingList] = []
    /// Cached because the CASCADE wipes a guest list's items with the list row.
    @ObservationIgnored private var pendingDelete: (list: ShoppingList, items: [ShoppingItemRecord])?
    @ObservationIgnored private var undoOffersMade = 0
    @ObservationIgnored private let repository: (any ListsRepositoryProviding)?
    @ObservationIgnored private let authState: AuthStateManager?
    @ObservationIgnored private let shareJoiner: (any ListJoining)?
    @ObservationIgnored private let ownership: (any ListOwnershipStore)?
    /// Voice-created lists and joins (TEL-04); nil only for the preview snapshot, which writes nothing.
    @ObservationIgnored private let analytics: (any ListsAnalytics)?
    @ObservationIgnored private var signOutSubscription: AuthStateSubscription?

    /// How many guest lists just moved into the account; the screen says so once, then
    /// `dismissAdoptionNotice()` (Android `adoptionNotice`). A second claim while the notice
    /// is up adds to it, and one dismiss clears the total.
    private(set) var adoptionNotice = 0 {
        didSet { if adoptionNotice > 0 { adoptionNoticeShownCount = adoptionNotice } }
    }
    /// The count the notice shows: the latest pending count, kept after a dismiss so the
    /// closing alert never reads "Your 0 lists". nil until there has been a notice.
    private(set) var adoptionNoticeShownCount: Int?

    /// The notice shows once there is a count and no sheet is up or still sliding away: a claim lands
    /// right after signing in, often while the auth sheet is on screen, and iOS can drop an alert
    /// presented over it.
    var isAdoptionNoticePresented: Bool { adoptionNotice > 0 && !sheets.isBusy }

    init(lists: [ShoppingListSummary] = []) {
        self.lists = lists
        self.hasLoadedLists = true
        self.repository = nil
        self.authState = nil
        self.shareJoiner = nil
        self.ownership = nil
        self.analytics = nil
    }

    init(
        repository: any ListsRepositoryProviding,
        authState: AuthStateManager,
        shareJoiner: (any ListJoining)? = nil,
        ownership: (any ListOwnershipStore)? = nil,
        analytics: any ListsAnalytics
    ) {
        self.lists = []
        self.hasLoadedLists = false
        self.repository = repository
        self.authState = authState
        self.shareJoiner = shareJoiner
        self.ownership = ownership
        self.analytics = analytics
        let pending = ownership?.adoptionNotice ?? 0
        self.adoptionNotice = pending
        if pending > 0 { self.adoptionNoticeShownCount = pending }
        // The lists screen is gone once the account signs out (RootView shows Welcome), so no
        // view is left to clear its sheets; this view model outlives it and must do it itself.
        signOutSubscription = authState.observeSignOuts { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.closeEverythingAfterSignOut() }
            } else {
                Task { @MainActor in self?.closeEverythingAfterSignOut() }
            }
        }
    }

    /// Signing out clears the stack to Welcome (NAV-04; Android pops the lists screen and with it
    /// all its state). Android also closes the profile sheet as soon as the account goes
    /// (`LaunchedEffect(hasAccount)`). Nothing opened before the sign-out may reappear on the
    /// next sign-in, so every sheet, prompt, push and pending request is dropped here.
    private func closeEverythingAfterSignOut() {
        sheets.dismiss()
        // The screen that would report the dismissal is gone too.
        sheets.didDismiss()
        isSettingsPresented = false
        openListRequest = nil
        joinedListToOpen = nil
        // The Undo snackbar's timer died with the lists screen. Left on offer, the next account
        // could restore this account's list as its own.
        withdrawUndo()
    }

    /// A lost session keeps the account's lists on screen (Android decision 008); the screen
    /// asks the user to sign in again so they sync.
    var isSessionExpired: Bool {
        if case .sessionExpired = authState?.authState { true } else { false }
    }

    func dismissAdoptionNotice() {
        ownership?.setAdoptionNotice(0)
        adoptionNotice = 0
    }

    /// Follows the ownership store's notice until cancelled (the screen's `.task`), so a
    /// claim made after this view model was built, e.g. by signing in from the auth sheet
    /// on top of the lists, still shows (Android reads the store's StateFlow).
    func observeAdoptionNotice() async {
        guard let ownership else { return }
        for await count in ownership.adoptionNoticeUpdates() { adoptionNotice = count }
    }

    /// Shows a message through the same one-shot channel as failures (Android `showSnackBar`).
    func showSnackBar(_ message: String) { errorMessage = message }

    var activeLists: [ShoppingListSummary] { lists.filter { !$0.isCompleted } }
    var completedLists: [ShoppingListSummary] { lists.filter(\.isCompleted) }
    /// "No lists yet" only once the lists have loaded, so it doesn't flash on launch.
    var hasNoLists: Bool { hasLoadedLists && lists.isEmpty }
    var isActiveTab: Bool { selectedTab == .active }
    var activeItemsToGet: Int { activeLists.reduce(0) { $0 + $1.itemsToGet } }

    func lists(for tab: Tab) -> [ShoppingListSummary] {
        tab == .active ? activeLists : completedLists
    }

    func pane(for tab: Tab, now: Date = .now, calendar: Calendar = .current) -> Pane {
        var sections: [Section] = []
        for list in lists(for: tab) {
            let period = TimePeriod.of(list.createdAt, now: now, calendar: calendar)
            // Insertion order, like Android's linkedMapOf: lists arrive newest first.
            if let index = sections.firstIndex(where: { $0.period == period }) {
                sections[index] = Section(period: period, lists: sections[index].lists + [list])
            } else {
                sections.append(Section(period: period, lists: [list]))
            }
        }
        return Pane(tab: tab, showsGreeting: tab == .active, sections: sections)
    }

    var greetingSummary: String {
        Greeting.summary(listCount: activeLists.count, itemsToGet: activeItemsToGet)
    }

    /// "Good afternoon, Aabhash" while an account's name is known, else just the prefix.
    func greetingTitle(hour: Int) -> String {
        Greeting.title(hour: hour, userName: authState?.userName)
    }

    /// Follows the repository until cancelled (the screen's `.task`). Signing in or
    /// out swaps the lists, because the repository re-queries for the new owner.
    func observeLists() async {
        guard let repository else { return }
        do {
            for try await fresh in repository.allLists() {
                domainLists = fresh
                lists = fresh.map(ShoppingListSummary.init)
                hasLoadedLists = true
                openJoinedListIfShown()
            }
        } catch is CancellationError {
        } catch {
            // Nothing more will arrive: show the empty state rather than a blank screen.
            hasLoadedLists = true
            errorMessage = AppError.database().message
        }
    }

    /// Creates the list through the repository (which trims and validates the name)
    /// and returns its id, or nil after reporting a failure.
    @discardableResult
    func createList(named name: String) async -> String? {
        guard let repository else { return nil }
        let result: Result<String, AppError>
        do {
            result = try await repository.createList(name: name)
        } catch {
            return nil // Cancelled.
        }
        switch result {
        case .success(let id):
            selectedTab = .active
            return id
        case .failure(let error):
            errorMessage = error.message
            return nil
        }
    }

    /// A create from the name dialog is being written; Create is disabled meanwhile, so a
    /// double tap can't insert the list twice.
    private(set) var isCreatingList = false
    /// The list the screen should open next (Android `navigateToList`). The screen pushes it
    /// and calls `didOpenRequestedList()`.
    private(set) var openListRequest: ShoppingListSummary?

    /// The name dialog's Create (HOME-11): on success the dialog closes and the new list
    /// opens; on failure the error shows and the dialog stays open with the typed name.
    func confirmCreate(named name: String) async {
        guard !isCreatingList else { return }
        isCreatingList = true
        defer { isCreatingList = false }
        guard let id = await createList(named: name) else { return }
        isNamingList = false
        openListRequest = ShoppingListSummary(
            id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            totalItems: 0, pickedUpItems: 0, createdAt: .now)
    }

    func didOpenRequestedList() { openListRequest = nil }

    /// From outside the lists: leaves whatever is open over them first.
    func go(to destination: RunningLowDestination) {
        isSettingsPresented = false
        sheets.dismiss()
        switch destination {
        case .list(let list): openListRequest = list
        case .newList: isNamingList = true
        }
    }

    // MARK: - Sheets

    private(set) var sheets = SheetHandoff<ListsSheet>()

    /// A sheet is up, sliding away, or about to follow one that is.
    var isSheetPresented: Bool { sheets.isBusy }

    func sheetSwipedAway() { sheets.swipedAway() }

    func sheetDidDismiss() { sheets.didDismiss() }

    private func setRequested(_ isRequested: Bool, _ sheet: ListsSheet) {
        if isRequested {
            sheets.present(sheet)
        } else {
            dismiss(sheet)
        }
    }

    /// Leaves any other sheet alone: a sheet that already handed off may still report its closing.
    private func dismiss(_ sheet: ListsSheet?) {
        guard let sheet, sheets.isRequested(sheet) else { return }
        sheets.dismiss()
    }

    // MARK: - Create chooser and voice gate

    /// The Type / Voice chooser.
    private(set) var isChooserPresented: Bool {
        get { sheets.isRequested(.chooser) }
        set { setRequested(newValue, .chooser) }
    }

    /// Naming a new list (the Type path).
    var isNamingList: Bool {
        get { sheets.isRequested(.name) }
        set { setRequested(newValue, .name) }
    }

    /// Voice capture (signed-in accounts only).
    var isVoicePresented: Bool {
        get { sheets.isRequested(.voice) }
        set { setRequested(newValue, .voice) }
    }

    /// The sign-in prompt for a gated feature, nil when none is showing.
    var authPrompt: AuthPromptContent? {
        if case .authPrompt(let content) = sheets.requested { content } else { nil }
    }

    /// Create button: opens the chooser.
    func startCreating() { isChooserPresented = true }

    func pickType() { isNamingList = true }

    func typeInsteadOfVoice() { isNamingList = true }

    /// Voice needs a live account session (Android: guests get the auth prompt instead).
    func pickVoice() {
        if authState?.liveSessionUserId != nil {
            isVoicePresented = true
        } else {
            sheets.present(.authPrompt(.voice))
        }
    }

    /// Where the auth prompt sends a guest (AUTH-10).
    enum AuthRoute: String, Identifiable {
        case login, register
        var id: String { rawValue }
    }

    /// The sign-in or create-account screen presented over the lists, nil when none is.
    var authRoute: AuthRoute? {
        get { if case .auth(let route) = sheets.requested { route } else { nil } }
        set {
            if let newValue {
                sheets.present(.auth(newValue))
            } else {
                dismiss(authRoute.map(ListsSheet.auth))
            }
        }
    }

    /// The prompt's "Sign in": Login follows the prompt.
    func promptSignIn() { authRoute = .login }

    /// The prompt's "Create account": Register follows the prompt.
    func promptCreateAccount() { authRoute = .register }

    // MARK: - Top bar and session banner (HOME-13, HOME-14, NAV-05)

    /// The top bar's account control (Android `AccountAction`).
    enum AccountControl: Hashable {
        /// An account owns this phone's lists (signed in, or a lost session): a round avatar
        /// with this initial, or a person glyph when nil. Opens the profile sheet.
        case avatar(initial: String?)
        /// Nobody is signed in: a "Sign in" pill that opens Login.
        case signIn
    }

    static var sessionExpiredMessage: String { String(localized: .sessionExpiredBanner) }
    static var sessionExpiredAction: String { String(localized: .sessionExpiredSignIn) }
    static var signInPill: String { String(localized: .authSignIn) }

    /// Signed in or a lost session. The profile sheet is the only way to sign out, which is the
    /// only way the account's lists leave the phone, so it stays while the session is expired.
    var hasAccount: Bool { authState?.authState.ownerId != nil }

    var accountControl: AccountControl {
        guard hasAccount else { return .signIn }
        return .avatar(initial: Self.initial(name: authState?.userName))
    }

    /// The first letter of the name, upper-cased; nil (a person glyph) when there is no name.
    /// Never the email: Android `AccountAction` uses `userName?.trim()?.firstOrNull()` only.
    static func initial(name: String?) -> String? {
        name?.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() }
    }

    var profileName: String? { authState?.userName }
    var profileEmail: String? { authState?.userEmail }

    /// Asked for by the avatar, and only while an account exists.
    var isProfilePresented: Bool {
        get { sheets.isRequested(.profile) && hasAccount }
        set { setRequested(newValue, .profile) }
    }

    /// The account control: the profile sheet for an account, Login otherwise.
    func tapAccountControl() {
        if hasAccount {
            isProfilePresented = true
        } else {
            authRoute = .login
        }
    }

    /// The session-expired banner's "Sign in": Login, like Android `onNavigateToLogin`.
    func signInAgain() {
        authRoute = .login
    }

    /// Settings is pushed from the lists in every auth state (NAV-05).
    var isSettingsPresented = false

    /// The top bar's trailing actions, which the screen renders in this order.
    enum TopBarAction: Hashable {
        case join, settings, account(AccountControl)
    }

    /// HOME-13: Join, Settings, then the account control, in every auth state (so Settings is
    /// always reachable, NAV-05).
    var topBarActions: [TopBarAction] { [.join, .settings, .account(accountControl)] }

    /// A tap on one of `topBarActions`.
    func perform(_ action: TopBarAction) {
        switch action {
        case .join: startJoining()
        case .settings: openSettings()
        case .account: tapAccountControl()
        }
    }

    func openSettings() {
        isSettingsPresented = true
    }

    // MARK: - Delete, undo, rename

    /// Deletes a list (swipe) and offers Undo. Only offers it when the list was captured,
    /// so the snackbar never advertises an action that can't be honoured.
    func deleteList(id: String) async {
        guard let repository else { return }
        let captured = domainLists.first { $0.id == id }
        let result: Result<[ShoppingItemRecord], AppError>
        do {
            result = try await repository.deleteListAndCaptureItems(listId: id)
        } catch {
            return // Cancelled.
        }
        switch result {
        case .success(let items):
            if let captured {
                pendingDelete = (captured, items)
                undoOffersMade += 1
                undoOffer = UndoOffer(id: undoOffersMade, message: String(localized: .snackbarDeleted(captured.name)))
            }
        case .failure(let error):
            errorMessage = error.message
        }
    }

    /// Restores the last deleted list with its items. The pending copy is cleared only once
    /// the restore succeeded, so a failed attempt can be retried.
    func undoDelete() async {
        undoOffer = nil
        guard let repository, let pending = pendingDelete else { return }
        let result: Result<Void, AppError>
        do {
            // An unstructured Task, so cancelling the caller (tapping Undo, then leaving the
            // screen) can't abort the restore half way: Android runs it on applicationScope.
            result = try await Task {
                try await repository.restoreListWithItems(list: pending.list, items: pending.items)
            }.value
        } catch {
            return // Cancelled.
        }
        switch result {
        case .success:
            // Only what was restored: a list deleted while this restore ran keeps its Undo.
            if pendingDelete?.list.id == pending.list.id { pendingDelete = nil }
        case .failure(let error): errorMessage = error.message
        }
    }

    /// The snackbar for `offer` timed out: Undo is no longer on offer. A timer left from an
    /// earlier delete changes nothing.
    func dismissUndo(_ offer: UndoOffer) {
        guard undoOffer == offer else { return }
        withdrawUndo()
    }

    private func withdrawUndo() {
        undoOffer = nil
        pendingDelete = nil
    }

    /// The list being renamed (Android `editingList`).
    var renamingList: ShoppingListSummary? {
        if case .rename(let list) = sheets.requested { list } else { nil }
    }

    func startRenaming(id: String) {
        guard let list = lists.first(where: { $0.id == id }) else { return }
        sheets.present(.rename(list))
    }

    func cancelRenaming() { dismiss(renamingList.map(ListsSheet.rename)) }

    // MARK: - Voice

    /// The voice flow's persist step, in the voice sheet's `Persist` shape: names the list from
    /// the spoken items, creates it with them and opens it. Failure is returned, not shown: the
    /// voice sheet renders it inline, so a second error surface would double up. The error keeps
    /// the repository's message; a cancelled write is a failure too (the sheet ignores results
    /// that arrive after its own cancel).
    func createListWithVoice(_ drafts: [ItemDraft]) async -> Result<String, VoiceError> {
        guard let repository else { return .failure(.unknown()) }
        let name = autoNameVoiceList(drafts)
        let result: Result<String, AppError>
        do {
            result = try await repository.createListWithItems(name: name, drafts: drafts)
        } catch {
            return .failure(.unknown())
        }
        switch result {
        case .success(let id):
            openListRequest = ShoppingListSummary(id: id, name: name, totalItems: 0, pickedUpItems: 0, createdAt: .now)
            analytics?.voiceListCreated(categoryIds: drafts.map(\.categoryId))
            return .success(id)
        case .failure(let error):
            return .failure(.unknown(error.message))
        }
    }

    // MARK: - Join a shared list by code

    private(set) var isJoinDialogPresented: Bool {
        get { sheets.isRequested(.join) }
        set { setRequested(newValue, .join) }
    }
    private(set) var isJoinAuthPromptPresented: Bool {
        get { sheets.isRequested(.joinAuthPrompt) }
        set { setRequested(newValue, .joinAuthPrompt) }
    }
    private(set) var isJoining = false
    /// Why the last join failed, shown inline in the dialog.
    private(set) var joinError: String?
    /// The dialog's code field. Cleared each time the dialog opens (SHARE-04).
    let joinField = JoinListViewModel()

    /// Joining needs a live session; a guest or a lost session gets the sign-in prompt.
    /// Opening the dialog starts it with an empty code and no error.
    func startJoining() {
        if authState?.liveSessionUserId != nil {
            joinError = nil
            joinField.reset()
            isJoinDialogPresented = true
        } else {
            isJoinAuthPromptPresented = true
        }
    }

    func dismissJoinDialog() { isJoinDialogPresented = false }

    static var joinUnavailableMessage: String { String(localized: .joinListUnavailable) }

    /// On success the replica lands in the database and the list appears through the live
    /// query, so nothing else happens here. On failure the dialog stays open with the error.
    func joinList(code: String) async {
        guard let shareJoiner else {
            // Never silent: the dialog says why nothing happened.
            joinError = Self.joinUnavailableMessage
            return
        }
        isJoining = true
        joinError = nil
        defer { isJoining = false }
        analytics?.joinAttempted()
        let result: Result<String, AppError>
        do {
            result = try await shareJoiner.join(code: code)
        } catch {
            return // Cancelled.
        }
        switch result {
        case .success(let listId):
            isJoinDialogPresented = false
            analytics?.joinSucceeded(listId: listId)
            joinedListToOpen = listId
            openJoinedListIfShown()
        case .failure(let error):
            joinError = error.message
            analytics?.joinFailed(error)
        }
    }

    /// The list just joined by code, until it is among `lists` and can open. Android leaves the
    /// joiner on the lists screen; iOS opens the list so the join visibly did something.
    @ObservationIgnored private var joinedListToOpen: String?

    private func openJoinedListIfShown() {
        guard let joined = lists.first(where: { $0.id == joinedListToOpen }) else { return }
        joinedListToOpen = nil
        openListRequest = joined
    }

    /// Renames through the repository (which trims and validates). The dialog closes on
    /// success and stays open, with the error shown, on failure.
    func renameList(id: String, to newName: String) async {
        guard let repository else { return }
        let result: Result<Void, AppError>
        do {
            result = try await repository.updateListName(listId: id, newName: newName)
        } catch {
            return // Cancelled.
        }
        switch result {
        case .success: cancelRenaming()
        case .failure(let error): errorMessage = error.message
        }
    }
}

/// Copy for the lists overview (Android GreetingSection and ShoppingListCard strings).
enum Greeting {
    static func prefix(hour: Int) -> String {
        switch hour {
        case ..<12: String(localized: .greetingMorning)
        case ..<17: String(localized: .greetingAfternoon)
        default: String(localized: .greetingEvening)
        }
    }

    /// "Good afternoon, Aabhash" when a name is known, else just the prefix.
    static func title(hour: Int, userName: String?) -> String {
        let firstName = userName?
            .trimmingCharacters(in: .whitespaces)
            .split(separator: " ").first.map(String.init)
        guard let firstName, !firstName.isEmpty else { return prefix(hour: hour) }
        return String(localized: .greetingNamed(prefix(hour: hour), firstName))
    }

    static func summary(listCount: Int, itemsToGet: Int) -> String {
        let lists = String(localized: .greetingLists(listCount))
        let items = itemsToGet == 0
            ? String(localized: .greetingNothingToGet)
            : String(localized: .greetingItemsToGet(itemsToGet))
        return String(localized: .greetingSummary(lists, items))
    }

    /// "3/7 items" (pluralised on the total, like Android).
    static func progress(picked: Int, total: Int) -> String {
        String(localized: .shoppingListItemsProgress(picked, total: total))
    }

    /// "5 items": the Completed tab's plain count.
    static func count(_ total: Int) -> String {
        String(localized: .shoppingListItemsCount(total))
    }
}

/// What a list card shows (Android ShoppingListCard). Pure, so it is unit tested.
struct ListCardContent: Equatable {
    let name: String
    let subtitle: String
    /// A check on the Completed tab, a cart on Active.
    let systemImage: String
    /// The name is muted (regular weight, secondary colour) on the Completed tab.
    let isNameMuted: Bool

    init(list: ShoppingListSummary, isCompletedTab: Bool) {
        name = list.name
        subtitle = if list.totalItems == 0 {
            String(localized: .shoppingListNoItems)
        } else if isCompletedTab {
            Greeting.count(list.totalItems)
        } else {
            Greeting.progress(picked: list.pickedUpItems, total: list.totalItems)
        }
        systemImage = isCompletedTab ? "checkmark" : "cart"
        isNameMuted = isCompletedTab
    }
}

extension ListsViewModel.Pane {
    var emptyLook: PebbleLook { PebbleLook(expression: tab == .active ? .joyful : .sleepy) }
    var emptyShowsHearts: Bool { tab == .active }
}
