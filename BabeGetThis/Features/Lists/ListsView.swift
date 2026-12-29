import SwiftUI

/// Lists overview (Android ShoppingListScreen): tab pills, then per tab the greeting
/// (Active only) and the lists grouped into date buckets.
struct ListsView: View {
    @Bindable var viewModel: ListsViewModel
    /// Handed to Settings: the container's `TelemetryConsent`, so a toggle applies at once (TEL-02).
    let telemetryConsent: any TelemetryConsentStore
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Builds the voice sheet's view model; nil where voice isn't wired (previews).
    var makeVoiceViewModel: (() -> VoiceCaptureViewModel)?
    /// Pushes a list's detail screen onto the navigation path (a tap on a card, or a new list).
    var onOpenList: (ShoppingListSummary) -> Void = { _ in }

    /// The 280 ms of Android's AnimatedContent.
    private static let tabMotion = Animation.easeInOut(duration: 0.28)

    /// A list pushed while a sheet is up or still sliding away leaves the list's screen with an
    /// empty large-title bar, so the push waits until the sheet is gone.
    @State private var listToOpenAfterSheet: ShoppingListSummary?

    private func open(_ list: ShoppingListSummary) {
        if viewModel.isSheetPresented {
            listToOpenAfterSheet = list
        } else {
            onOpenList(list)
        }
    }

    private func sheetDidClose() {
        viewModel.sheetDidDismiss()
        guard !viewModel.isSheetPresented, let list = listToOpenAfterSheet else { return }
        listToOpenAfterSheet = nil
        onOpenList(list)
    }

    var body: some View {
        VStack(spacing: 0) {
            // A lost session keeps the lists on screen and editable; the banner asks for a
            // fresh sign-in so they sync again. It sits under the top bar and pushes the content down.
            if viewModel.isSessionExpired {
                SessionExpiredBanner {
                    SystemHapticPlayer().play(.light)
                    viewModel.signInAgain()
                }
            }
            if !viewModel.hasLoadedLists {
                // Only the background until the first value: no empty state flashing on launch.
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasNoLists {
                CenteredScrollView {
                    EmptyListsView { viewModel.startCreating() }
                        .padding(AppMetrics.screenPadding)
                }
            } else {
                TabPillRow(selected: viewModel.selectedTab) { tab in
                    SystemHapticPlayer().play(.selection)
                    withAnimation(Self.tabMotion) { viewModel.selectedTab = tab }
                }
                ZStack {
                    ListsPaneView(pane: viewModel.pane(for: viewModel.selectedTab),
                                  greetingTitle: viewModel.greetingTitle(hour: Calendar.current.component(.hour, from: .now)),
                                  greetingSummary: viewModel.greetingSummary,
                                  onOpen: open,
                                  onDelete: { id in Task { await viewModel.deleteList(id: id) } },
                                  onRename: { id in viewModel.startRenaming(id: id) })
                        .id(viewModel.selectedTab)
                        .transition(paneTransition(for: viewModel.selectedTab))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .background(AppColors.background)
        .navigationTitle(Text(.appName))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // HOME-13 order, from the view model; Settings is there in every auth state (NAV-05).
                ForEach(viewModel.topBarActions, id: \.self) { action in
                    topBarButton(action)
                }
            }
        }
        .navigationDestination(isPresented: $viewModel.isSettingsPresented) {
            SettingsView(consent: telemetryConsent)
        }
        .overlay(alignment: .bottomTrailing) {
            // Android: the FAB shows on the Active tab only, and not over the empty state.
            if viewModel.hasLoadedLists && viewModel.isActiveTab && !viewModel.hasNoLists {
                Button { viewModel.startCreating() } label: {
                    Label(.shoppingListCreate, systemImage: "plus")
                }
                .buttonStyle(TonalFABStyle())
                .padding(AppMetrics.screenPadding)
                .accessibilityIdentifier("lists.create")
            }
        }
        .task { await viewModel.observeLists() }
        .task { await viewModel.observeAdoptionNotice() }
        .reportsScreen(.shoppingList)
        .overlay(alignment: .bottom) {
            if let offer = viewModel.undoOffer {
                Snackbar(message: offer.message, actionTitle: String(localized: .undo)) {
                    SystemHapticPlayer().play(.light)
                    // Unstructured: leaving the screen right after tapping Undo must not cancel the restore.
                    Task { await viewModel.undoDelete() }
                }
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                // Restarts for each delete, even one with the same text; 4 s like Android's
                // SnackbarDuration.Short.
                .task(id: offer) {
                    try? await Task.sleep(for: SnackbarDuration.short)
                    if !Task.isCancelled { viewModel.dismissUndo(offer) }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.undoMessage)
        .onChange(of: viewModel.openListRequest) { _, request in
            guard let request else { return }
            open(request)
            viewModel.didOpenRequestedList()
        }
        .sheet(item: presentedSheet, onDismiss: sheetDidClose) { sheet in
            content(of: sheet)
                // The screen's own alert can't show over a sheet.
                .errorAlert(message: $viewModel.errorMessage, isEnabled: viewModel.sheets.presented == sheet)
        }
        .sheetDismissalWatchdog(isDismissing: viewModel.sheets.isDismissing, onTimeout: sheetDidClose)
        // Android's dialog has body text only, no title. The count is the one captured for the
        // notice, so it can't drop to 0 while the alert closes; the notice waits until no
        // sheet (such as the auth sheet it follows) is up.
        .alert(Text(verbatim: ""), isPresented: Binding(
            get: { viewModel.isAdoptionNoticePresented },
            set: { if !$0 { viewModel.dismissAdoptionNotice() } }
        ), presenting: viewModel.adoptionNoticeShownCount) { _ in
            Button(AdoptionNoticeCopy.ok, role: .cancel) {}
            Button(AdoptionNoticeCopy.privacyPolicy) {
                openURL(AdoptionNoticeCopy.privacyPolicyURL)
            }
        } message: { count in
            Text(AdoptionNoticeCopy.message(count: count))
        }
        .errorAlert(message: $viewModel.errorMessage, isEnabled: !viewModel.isSheetPresented)
        .navigationDestination(for: ShoppingListSummary.self) { list in
            ListDetailPlaceholderView(list: list)
        }
    }

    /// Active sits left of Completed, so each pane enters and leaves on its own side.
    private func paneTransition(for tab: ListsViewModel.Tab) -> AnyTransition {
        guard TabPillMotion(reduceMotion: reduceMotion).slidesPanes else { return .opacity }
        return .move(edge: tab == .active ? .leading : .trailing).combined(with: .opacity)
    }

    private var presentedSheet: Binding<ListsSheet?> {
        Binding(get: { viewModel.sheets.presented },
                set: { if $0 == nil { viewModel.sheetSwipedAway() } })
    }

    @ViewBuilder
    private func content(of sheet: ListsSheet) -> some View {
        switch sheet {
        case .chooser:
            CreateListChooserSheet(onPickType: { viewModel.pickType() },
                                   onPickVoice: { viewModel.pickVoice() })
        case .name: nameSheet
        case .rename(let list): renameSheet(list)
        case .voice: voiceSheet
        case .authPrompt(let prompt): authPromptSheet(prompt)
        case .join: joinSheet
        case .joinAuthPrompt: authPromptSheet(.share)
        case .auth(let route):
            AuthSheet(initialRoute: route) { _ in viewModel.authRoute = nil }
        case .profile:
            ProfileSheet(name: viewModel.profileName, email: viewModel.profileEmail)
        }
    }

    private var nameSheet: some View {
        CreateListDialog(isBusy: viewModel.isCreatingList,
                         onDismiss: { viewModel.isNamingList = false }) { outcome in
            // Closes only once the list exists; on failure the typed name stays.
            if case .create(let name) = outcome {
                Task { await viewModel.confirmCreate(named: name) }
            }
        }
    }

    private func renameSheet(_ list: ShoppingListSummary) -> some View {
        CreateListDialog(currentName: list.name, onDismiss: { viewModel.cancelRenaming() }) { outcome in
            if case .rename(let name) = outcome {
                Task { await viewModel.renameList(id: list.id, to: name) }
            }
        }
    }

    @ViewBuilder
    private var voiceSheet: some View {
        if let makeVoiceViewModel {
            VoiceCaptureSheet(
                viewModel: makeVoiceViewModel(),
                persist: { await viewModel.createListWithVoice($0) },
                onDismiss: { viewModel.isVoicePresented = false },
                onSwitchToType: { viewModel.typeInsteadOfVoice() })
        }
    }

    /// Joining a shared list (SHARE-04).
    private var joinSheet: some View {
        JoinListDialog(model: viewModel.joinField, error: viewModel.joinError, isJoining: viewModel.isJoining,
                       onDismiss: { viewModel.dismissJoinDialog() },
                       onJoin: { code in Task { await viewModel.joinList(code: code) } })
    }

    private func authPromptSheet(_ prompt: AuthPromptContent) -> some View {
        AuthPromptDialog(content: prompt,
                         onLogin: { viewModel.promptSignIn() },
                         onRegister: { viewModel.promptCreateAccount() })
    }

    @ViewBuilder
    private func topBarButton(_ action: ListsViewModel.TopBarAction) -> some View {
        let tap = {
            SystemHapticPlayer().play(.light)
            viewModel.perform(action)
        }
        switch action {
        case .join:
            Button(JoinListCopy.action, systemImage: "person.badge.plus", action: tap)
                .accessibilityIdentifier("lists.join")
        case .settings:
            Button(SettingsView.title, systemImage: "gearshape", action: tap)
                .accessibilityIdentifier("lists.settings")
        case .account(let control):
            AccountControlButton(control: control, action: tap)
        }
    }
}

private extension View {
    func errorAlert(message: Binding<String?>, isEnabled: Bool) -> some View {
        alert(Text(.errorAlertTitle), isPresented: Binding(
            get: { isEnabled && message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button(String(localized: .ok), role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// The top bar's account control (Android `AccountAction`): an initial avatar while an account
/// owns the lists, else an outlined "Sign in" pill.
struct AccountControlButton: View {
    let control: ListsViewModel.AccountControl
    let action: () -> Void
    /// 36 pt at the default text size; grows with the initial inside it.
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 36

    var body: some View {
        switch control {
        case .avatar(let initial):
            Button(action: action) {
                Group {
                    if let initial {
                        Text(initial)
                            .font(.headline.bold())
                    } else {
                        Image(systemName: "person")
                            .font(.subheadline)
                    }
                }
                .foregroundStyle(AppColors.onPrimaryContainer)
                .frame(width: avatarSize, height: avatarSize)
                .background(AppColors.primaryContainer, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(.account))
            .accessibilityIdentifier("lists.account")
        case .signIn:
            Button(action: action) {
                Text(ListsViewModel.signInPill)
                    .font(.subheadline.weight(.semibold))
                    // The toolbar offers less than the text needs at large sizes ("Sign…").
                    .fixedSize()
                    .foregroundStyle(AppColors.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .overlay { Capsule().strokeBorder(AppColors.outline, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lists.signIn")
        }
    }
}

/// HOME-14: under the top bar while the session is lost.
private struct SessionExpiredBanner: View {
    let onSignIn: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(ListsViewModel.sessionExpiredMessage)
                .font(.subheadline)
                .foregroundStyle(AppColors.onSecondaryContainer)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(ListsViewModel.sessionExpiredAction, action: onSignIn)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.primary)
                .accessibilityIdentifier("lists.sessionExpired.signIn")
        }
        .padding(.leading, AppMetrics.screenPadding)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(AppColors.secondaryContainer)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lists.sessionExpired")
    }
}

/// One tab's content. Built from its own `Pane`, so the outgoing pane keeps its data mid-slide.
private struct ListsPaneView: View {
    /// Keeps the last rows from resting under the create button.
    private static let fabClearance: CGFloat = 96

    let pane: ListsViewModel.Pane
    let greetingTitle: String
    let greetingSummary: String
    let onOpen: (ShoppingListSummary) -> Void
    let onDelete: (String) -> Void
    let onRename: (String) -> Void

    var body: some View {
        if pane.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if pane.showsGreeting {
                        GreetingCard(title: greetingTitle, summary: greetingSummary)
                            .padding(.top, 8)
                    }
                    ForEach(pane.sections) { section in
                        TimePeriodHeader(period: section.period)
                        ForEach(section.lists) { list in
                            SwipeableCard(onSwipeLeft: { onDelete(list.id) }) {
                                // Android combinedClickable: a tap opens, a long press renames,
                                // never both. A NavigationLink would still fire on the long
                                // press's touch-up.
                                ListCard(list: list, isCompletedTab: pane.tab == .completed)
                                    .contentShape(Rectangle())
                                    .pressFeedback(onTap: { onOpen(list) }, onLongPress: {
                                        SystemHapticPlayer().play(.medium)
                                        onRename(list.id)
                                    })
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityAction(named: Text(.actionRename)) { onRename(list.id) }
                            }
                            .padding(.bottom, 8)
                        }
                        Spacer().frame(height: 4)
                    }
                }
                .padding(.horizontal, AppMetrics.screenPadding)
                .padding(.bottom, Self.fabClearance)
            }
        }
    }

    private var emptyState: some View {
        CenteredScrollView {
            MascotEmptyState(look: pane.emptyLook, hearts: pane.emptyShowsHearts, message: pane.emptyMessage)
                .padding(.horizontal, AppMetrics.screenPadding)
                .padding(.bottom, Self.fabClearance)
        }
    }
}

/// Pill-style tab row (Android TabPillRow): the selected tab sits on a pill in the primary
/// colour and its icon is filled. `TabPillMotion` decides how both change.
struct TabPillRow: View {
    let selected: ListsViewModel.Tab
    let onSelect: (ListsViewModel.Tab) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace
    @State private var bounceCounts: [ListsViewModel.Tab: Int] = [:]

    private var motion: TabPillMotion { TabPillMotion(reduceMotion: reduceMotion) }

    /// At the accessibility sizes two half-width pills break "Completed" mid-word, so the pills
    /// stack, each the full width.
    static func stacksVertically(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    var body: some View {
        let stacked = Self.stacksVertically(at: typeSize)
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let track = stacked ? AnyShape(RoundedRectangle(cornerRadius: 28, style: .continuous)) : AnyShape(Capsule())
        layout {
            ForEach(ListsViewModel.Tab.allCases) { tab in
                tabButton(tab)
            }
        }
        .background { slidingPill }
        .padding(4)
        .background(AppColors.surfaceContainer, in: track)
        .padding(.horizontal, AppMetrics.screenPadding)
        .padding(.vertical, 8)
        .animation(motion.animation, value: selected)
        .onChange(of: selected) { old, new in
            guard let tab = motion.tabToBounce(from: old, to: new) else { return }
            bounceCounts[tab, default: 0] += 1
        }
    }

    private func tabButton(_ tab: ListsViewModel.Tab) -> some View {
        let isSelected = tab == selected
        return Button { onSelect(tab) } label: {
            tabLabel(tab, isSelected: isSelected)
                .foregroundStyle(isSelected ? AppColors.onPrimary : AppColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background { tabBackground(tab, isSelected: isSelected) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("lists.tab.\(tab.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func tabLabel(_ tab: ListsViewModel.Tab, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.systemImage(selected: isSelected))
                .font(.subheadline)
                .symbolEffect(.bounce, value: bounceCounts[tab, default: 0])
                .accessibilityHidden(true)
            Text(tab.title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
        }
    }

    /// The one pill, which takes the frame of the selected tab.
    @ViewBuilder
    private var slidingPill: some View {
        if motion.slidesPill {
            pill(isVisible: true)
                .matchedGeometryEffect(id: selected, in: pillNamespace, isSource: false)
        }
    }

    /// The frame the sliding pill travels to or, when it doesn't slide, this tab's own pill.
    @ViewBuilder
    private func tabBackground(_ tab: ListsViewModel.Tab, isSelected: Bool) -> some View {
        if motion.slidesPill {
            Color.clear.matchedGeometryEffect(id: tab, in: pillNamespace)
        } else {
            pill(isVisible: isSelected)
        }
    }

    private func pill(isVisible: Bool) -> some View {
        Capsule()
            .fill(isVisible ? AppColors.primary : Color.clear)
            .shadow(color: AppColors.shadow.opacity(isVisible ? 0.12 : 0), radius: 2, y: 1)
    }
}

/// Date bucket header: a 6 pt primary dot and a bold label (Android TimePeriodHeader).
private struct TimePeriodHeader: View {
    let period: TimePeriod

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(AppColors.primary)
                .frame(width: 6, height: 6)
            Text(period.displayName)
                .font(.subheadline.bold())
                .tracking(0.5)
                .foregroundStyle(AppColors.primary)
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
        .padding(.leading, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct GreetingCard: View {
    private static let mascotHeight: CGFloat = 56
    /// How much of the pebble, feet first, is hidden under the card's bottom edge.
    private static let mascotSink: CGFloat = 10

    let title: String
    let summary: String
    @Environment(\.dynamicTypeSize) private var typeSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
    }

    var body: some View {
        layout {
            words
            peekingPebble
        }
        .background(AppColors.primaryContainer.opacity(0.4))
        .clipShape(shape)
    }

    /// At the accessibility sizes the words need the card's full width, so the pebble peeks
    /// from under them instead of beside them.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: AppMetrics.headerSpacing))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(AppColors.onPrimaryContainer)
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private var peekingPebble: some View {
        CappedPebbleMascot(look: PebbleLook(), height: Self.mascotHeight)
            .padding(.trailing, AppMetrics.screenPadding)
            .padding(.bottom, -Self.mascotSink)
    }
}

struct ListCard: View {
    let list: ShoppingListSummary
    var isCompletedTab = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let accent = ListAccent(listId: list.id)
        let content = ListCardContent(list: list, isCompletedTab: isCompletedTab)
        let tile = ListIconTile(systemImage: content.systemImage, accent: accent)
        let chevron = Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppColors.textSecondary)
        let texts = VStack(alignment: .leading, spacing: 4) {
            Text(content.name)
                .font(.headline.weight(content.isNameMuted ? .regular : .semibold))
                .foregroundStyle(content.isNameMuted ? AppColors.textSecondary : AppColors.textPrimary)
                .lineLimit(typeSize.nameLineLimit)
            Text(content.subtitle)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
        }
        Group {
            if typeSize.isAccessibilitySize {
                // Beside the tile the name's column broke words ("Sun-day"), so the tile and
                // chevron take their own row and the texts get the card's full width.
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        tile
                        Spacer(minLength: 8)
                        chevron
                    }
                    texts
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 16) {
                    tile
                    texts
                    Spacer(minLength: 8)
                    chevron
                }
            }
        }
        .padding(16)
        .cardSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lists.card.\(list.id)")
    }
}

/// The tinted icon tile at the start of a list card.
struct ListIconTile: View {
    let systemImage: String
    let accent: ListAccent
    var body: some View {
        // Decorative, so it stops growing at the first accessibility size: all the way it
        // reached ~130 pt.
        ListIconTileFace(systemImage: systemImage, accent: accent)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct ListIconTileFace: View {
    let systemImage: String
    let accent: ListAccent
    /// 48 pt at the default text size; grows with the title3 glyph inside it.
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = AppMetrics.listTileSize

    var body: some View {
        Image(systemName: systemImage)
            .font(.title3)
            .foregroundStyle(accent.onContainer)
            .frame(width: side, height: side)
            .background(accent.container, in: RoundedRectangle(cornerRadius: AppMetrics.tileRadius, style: .continuous))
    }
}

private struct EmptyListsView: View {
    let onCreate: () -> Void

    var body: some View {
        MascotEmptyState(look: PebbleLook(),
                         title: String(localized: .shoppingListEmptyTitle),
                         message: String(localized: .shoppingListEmptySubtitle),
                         action: EmptyStateAction(title: String(localized: .shoppingListEmptyCta),
                                                  identifier: "lists.createFirst",
                                                  perform: onCreate))
    }
}

#Preview("Lists") {
    NavigationStack {
        ListsView(viewModel: ListsViewModel(lists: ShoppingListSummary.samples),
                  telemetryConsent: UserDefaultsTelemetryConsentStore())
    }
}

#Preview("Empty") {
    NavigationStack { ListsView(viewModel: ListsViewModel(), telemetryConsent: UserDefaultsTelemetryConsentStore()) }
}
