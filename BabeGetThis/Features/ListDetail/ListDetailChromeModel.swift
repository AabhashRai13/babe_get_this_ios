import Foundation
import Observation

/// A top-bar action of the list detail screen, in display order (Android `ShoppingItemsScreen` top bar).
/// Android's lock toggle is out of v1.
enum ListDetailTopBarAction: String, CaseIterable, Identifiable, Equatable {
    case shareLive
    case shareAsText

    var id: String { rawValue }

    /// Android `share_live_action` / `share_as_text`; also the accessibility label.
    var title: String {
        switch self {
        case .shareLive: String(localized: .shareLiveAction)
        case .shareAsText: String(localized: .shareAsText)
        }
    }

    var systemImage: String {
        switch self {
        case .shareLive: "person.2"
        case .shareAsText: "square.and.arrow.up"
        }
    }
}

/// The sheets the list detail screen routes. One is up at a time. The Share live sheet has its own
/// presentation but waits until no routed sheet is up; the system share sheet is on its own.
enum ListDetailSheet: Identifiable, Equatable {
    case authPrompt(AuthPromptContent)
    case auth(ListDetailChromeModel.AuthRoute)
    case voice
    case addItem
    case editItem(ShoppingItem)

    var id: String {
        switch self {
        case .authPrompt(let content): "authPrompt.\(content.title)"
        case .auth(let route): "auth.\(route.id)"
        case .voice: "voice"
        case .addItem: "addItem"
        case .editItem(let item): "editItem.\(item.id)"
        }
    }
}

/// Chrome state of the list detail screen: its sheets, the voice FAB's sign-in gate and the
/// top-bar actions (Android `ShoppingItemsScreen` FABs and top bar, DET-10, DET-11).
@MainActor
@Observable
final class ListDetailChromeModel {
    /// Display order: "Share live", then "Share as text".
    static let topBarActions: [ListDetailTopBarAction] = [.shareLive, .shareAsText]

    let listName: String
    @ObservationIgnored private let authState: () -> AuthState
    @ObservationIgnored private let haptics: any HapticPlaying

    private(set) var sheets = SheetHandoff<ListDetailSheet>()
    /// The share-live flow; nil where the screen has none (tests of the other chrome).
    @ObservationIgnored let shareLive: ShareLiveViewModel?
    /// The running share, so a second tap doesn't start another.
    @ObservationIgnored private(set) var shareTask: Task<Void, Never>?
    /// The Share live sheet is up: only once the share has produced a code, as Android's dialog,
    /// and only once no routed sheet is up. Closing it drops the code.
    var isShareLivePresented: Bool {
        get { shareLive?.isCodeDialogPresented == true && !sheets.isBusy }
        set { if !newValue { shareLive?.dismissShareCode() } }
    }
    /// Text handed to the system share sheet; nil when it isn't showing.
    var sharedText: String?
    /// The list's items as they are now. Read when "Share as text" is tapped, never captured
    /// earlier, so the share always matches the screen.
    @ObservationIgnored private let items: @MainActor () -> [ShoppingItem]

    typealias AuthRoute = ListsViewModel.AuthRoute

    init(listName: String,
         authState: @escaping () -> AuthState,
         haptics: any HapticPlaying = SystemHapticPlayer(),
         items: @escaping @MainActor () -> [ShoppingItem] = { [] },
         shareLive: ShareLiveViewModel? = nil) {
        self.listName = listName
        self.authState = authState
        self.haptics = haptics
        self.items = items
        self.shareLive = shareLive
    }

    private var isAuthenticated: Bool {
        if case .authenticated = authState() { true } else { false }
    }

    /// Mic FAB: medium haptic, then the voice sheet when signed in, else the sign-in prompt.
    func voiceFabTapped() {
        haptics.play(.medium)
        if isAuthenticated {
            sheets.present(.voice)
        } else {
            sheets.present(.authPrompt(.voice))
        }
    }

    /// Both top-bar actions play a Light haptic first (Android `haptic(Haptic.Light)`).
    func perform(_ action: ListDetailTopBarAction) {
        haptics.play(.light)
        switch action {
        case .shareLive: shareLiveTapped()
        case .shareAsText: shareAsTextTapped()
        }
    }

    /// Signed in: share, and the sheet opens when the code arrives. A guest, or a session lost
    /// before the share reached the server, gets the share sign-in prompt instead.
    private func shareLiveTapped() {
        guard isAuthenticated else {
            presentSharePrompt()
            return
        }
        guard let shareLive, shareTask == nil else { return }
        shareTask = Task { [weak self] in
            await shareLive.shareLive()
            guard let self else { return }
            presentWaitingSharePrompt()
            shareTask = nil
        }
    }

    /// Waits for a sheet the user opened during the share: closing it would drop what they typed.
    private func presentWaitingSharePrompt() {
        guard shareLive?.showsAuthPrompt == true, !sheets.isBusy else { return }
        presentSharePrompt()
    }

    private func presentSharePrompt() {
        shareLive?.dismissAuthPrompt()
        sheets.present(.authPrompt(.share))
    }

    private func shareAsTextTapped() {
        sharedText = ShoppingListShareText.format(listName: listName, items: items())
    }

    /// The system share sheet finished (an activity ran, or it was closed). UIKit dismisses it
    /// without SwiftUI noticing, so this clears the text and the next share presents again.
    func shareSheetFinished() { sharedText = nil }

    // MARK: - Sheets

    func sheetSwipedAway() { sheets.swipedAway() }

    func sheetDidDismiss() {
        sheets.didDismiss()
        presentWaitingSharePrompt()
    }

    var isCoveringTheList: Bool { sheets.isBusy || isShareLivePresented || sharedText != nil }

    func closeEverything() {
        sheets.dismiss()
        shareLive?.dismissShareCode()
        sharedText = nil
    }

    /// Leaves any other sheet alone: a sheet that already handed off may still report its closing.
    private func dismiss(_ sheet: ListDetailSheet?) {
        guard let sheet, sheets.isRequested(sheet) else { return }
        sheets.dismiss()
    }

    func addItemTapped() { sheets.present(.addItem) }

    func edit(_ item: ShoppingItem) { sheets.present(.editItem(item)) }

    /// Voice capture (signed-in accounts only).
    var isVoicePresented: Bool {
        get { sheets.isRequested(.voice) }
        set {
            if newValue {
                sheets.present(.voice)
            } else {
                dismiss(.voice)
            }
        }
    }

    func typeInsteadOfVoice() { sheets.present(.addItem) }

    /// The sign-in prompt for a gated feature, nil when none is showing.
    var authPrompt: AuthPromptContent? {
        if case .authPrompt(let content) = sheets.requested { content } else { nil }
    }

    /// Where the prompt sends a guest.
    var authRoute: AuthRoute? {
        get { if case .auth(let route) = sheets.requested { route } else { nil } }
        set {
            if let newValue {
                sheets.present(.auth(newValue))
            } else {
                dismiss(authRoute.map(ListDetailSheet.auth))
            }
        }
    }

    /// The prompt's "Sign in": Login follows the prompt.
    func promptSignIn() { authRoute = .login }

    /// The prompt's "Create account": Register follows the prompt.
    func promptCreateAccount() { authRoute = .register }
}
