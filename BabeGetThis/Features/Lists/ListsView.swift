import SwiftUI

/// Lists overview (Android ShoppingListScreen): tab pills, then per tab the greeting
/// (Active only) and the lists grouped into date buckets.
struct ListsView: View {
    @Bindable var viewModel: ListsViewModel
    /// Handed to Settings: the container's `TelemetryConsent`, so a toggle applies at once (TEL-02).
    let telemetryConsent: any TelemetryConsentStore
    @Environment(\.openURL) private var openURL
    /// Builds the voice sheet's view model; nil where voice isn't wired (previews).
    var makeVoiceViewModel: (() -> VoiceCaptureViewModel)?
    /// Pushes a list's detail screen onto the navigation path (a tap on a card, or a new list).
    var onOpenList: (ShoppingListSummary) -> Void = { _ in }

    /// Android AnimatedContent: tab content slides in the direction of travel, 280 ms.
    private static let tabMotion = Animation.easeInOut(duration: 0.28)

    /// A list pushed while a sheet is up or still sliding away leaves the list's screen with an
    /// empty large-title bar, so the push waits until the sheet is gone. The sheet's own
    /// `onDismiss` says when; the timeout is for a sheet that never reports it.
    private static let sheetSlideTimeout = Duration.seconds(2)
    @State private var isAwaitingSheetDismissal = false
    @State private var listToOpenAfterSheet: ShoppingListSummary?

    private func open(_ list: ShoppingListSummary) {
        if viewModel.isSheetPresented || isAwaitingSheetDismissal {
            listToOpenAfterSheet = list
        } else {
            onOpenList(list)
        }
    }

    private func sheetDidClose() {
        isAwaitingSheetDismissal = false
        guard let list = listToOpenAfterSheet else { return }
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
                ScrollView {
                    EmptyListsView { viewModel.startCreating() }
                        .padding(.top, 48)
                        .padding(.horizontal, AppMetrics.screenPadding)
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
                        // Active sits left of Completed, so each pane enters and leaves on its own side.
                        .transition(.move(edge: viewModel.selectedTab == .active ? .leading : .trailing)
                            .combined(with: .opacity))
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
        .sheet(isPresented: $viewModel.isProfilePresented, onDismiss: sheetDidClose) {
            ProfileSheet(name: viewModel.profileName, email: viewModel.profileEmail)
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
        .overlay {
            if viewModel.isNamingList {
                CreateListDialog(isBusy: viewModel.isCreatingList,
                                 onDismiss: { viewModel.isNamingList = false }) { outcome in
                    // Closes only once the list exists; on failure the typed name stays.
                    if case .create(let name) = outcome {
                        Task { await viewModel.confirmCreate(named: name) }
                    }
                }
            } else if let list = viewModel.renamingList {
                CreateListDialog(currentName: list.name, onDismiss: { viewModel.cancelRenaming() }) { outcome in
                    if case .rename(let name) = outcome {
                        Task { await viewModel.renameList(id: list.id, to: name) }
                    }
                }
                .id(list.id)
            }
        }
        .overlay {
            if let prompt = viewModel.authPrompt {
                AuthPromptDialog(content: prompt,
                                 onLogin: { viewModel.promptSignIn() },
                                 onRegister: { viewModel.promptCreateAccount() },
                                 onDismiss: { viewModel.dismissAuthPrompt() })
            }
        }
        .overlay {
            // Joining a shared list (SHARE-04): the code dialog when signed in, else the prompt.
            if viewModel.isJoinDialogPresented {
                JoinListDialog(model: viewModel.joinField, error: viewModel.joinError, isJoining: viewModel.isJoining,
                               onDismiss: { viewModel.dismissJoinDialog() },
                               onJoin: { code in Task { await viewModel.joinList(code: code) } })
            } else if viewModel.isJoinAuthPromptPresented {
                AuthPromptDialog(content: .share,
                                 onLogin: { viewModel.promptSignIn() },
                                 onRegister: { viewModel.promptCreateAccount() },
                                 onDismiss: { viewModel.dismissJoinAuthPrompt() })
            }
        }
        .sheet(item: $viewModel.authRoute, onDismiss: sheetDidClose) { route in
            AuthSheet(initialRoute: route) { _ in viewModel.authRoute = nil }
        }
        .onChange(of: viewModel.openListRequest) { _, request in
            guard let request else { return }
            open(request)
            viewModel.didOpenRequestedList()
        }
        .onChange(of: viewModel.isSheetPresented) { _, isUp in
            if isUp { isAwaitingSheetDismissal = true }
        }
        .task(id: viewModel.isSheetPresented) {
            guard !viewModel.isSheetPresented, isAwaitingSheetDismissal,
                  (try? await Task.sleep(for: Self.sheetSlideTimeout)) != nil else { return }
            sheetDidClose()
        }
        .sheet(isPresented: Binding(
            get: { viewModel.isChooserPresented },
            set: { if !$0 { viewModel.dismissChooser() } }
        ), onDismiss: sheetDidClose) {
            CreateListChooserSheet(onPickType: { viewModel.pickType() },
                                   onPickVoice: { viewModel.pickVoice() })
        }
        .sheet(isPresented: $viewModel.isVoicePresented, onDismiss: sheetDidClose) {
            if let makeVoiceViewModel {
                VoiceCaptureSheet(
                    viewModel: makeVoiceViewModel(),
                    persist: { await viewModel.createListWithVoice($0) },
                    onDismiss: { viewModel.isVoicePresented = false },
                    onSwitchToType: {
                        viewModel.isVoicePresented = false
                        viewModel.isNamingList = true
                    })
            }
        }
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
        .alert(Text(.errorAlertTitle), isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button(String(localized: .ok), role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .navigationDestination(for: ShoppingListSummary.self) { list in
            ListDetailPlaceholderView(list: list)
        }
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
    let pane: ListsViewModel.Pane
    let greetingTitle: String
    let greetingSummary: String
    let onOpen: (ShoppingListSummary) -> Void
    let onDelete: (String) -> Void
    let onRename: (String) -> Void

    var body: some View {
        if pane.isEmpty {
            Text(pane.emptyMessage)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, AppMetrics.screenPadding)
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
                                    .onTapGesture { onOpen(list) }
                                    .onLongPressGesture(minimumDuration: 0.5) {
                                        SystemHapticPlayer().play(.medium)
                                        onRename(list.id)
                                    }
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityAction { onOpen(list) }
                                    .accessibilityAction(named: Text(.actionRename)) { onRename(list.id) }
                            }
                            .padding(.bottom, 8)
                        }
                        Spacer().frame(height: 4)
                    }
                }
                .padding(.horizontal, AppMetrics.screenPadding)
                .padding(.bottom, 96)
            }
        }
    }
}

/// Pill-style tab row (Android TabPillRow): the selected pill is filled with the primary
/// colour and its icon filled; colour changes animate over 200 ms.
struct TabPillRow: View {
    let selected: ListsViewModel.Tab
    let onSelect: (ListsViewModel.Tab) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// At the accessibility sizes two half-width pills break "Completed" mid-word, so the pills
    /// stack, each the full width.
    static func stacksVertically(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    var body: some View {
        let stacked = Self.stacksVertically(at: typeSize)
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let track = stacked ? AnyShape(RoundedRectangle(cornerRadius: 28, style: .continuous)) : AnyShape(Capsule())
        layout {
            ForEach(ListsViewModel.Tab.allCases) { tab in
                let isSelected = tab == selected
                Button { onSelect(tab) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.systemImage(selected: isSelected))
                            .font(.subheadline)
                            .accessibilityHidden(true)
                        Text(tab.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? AppColors.onPrimary : AppColors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(isSelected ? AppColors.primary : Color.clear, in: Capsule())
                    .shadow(color: AppColors.shadow.opacity(isSelected ? 0.12 : 0), radius: 2, y: 1)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lists.tab.\(tab.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AppColors.surfaceContainer, in: track)
        .padding(.horizontal, AppMetrics.screenPadding)
        .padding(.vertical, 8)
        .animation(.easeInOut(duration: 0.2), value: selected)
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
    let title: String
    let summary: String

    var body: some View {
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
        .background(AppColors.primaryContainer.opacity(0.4),
                    in: RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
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
        .background(AppColors.surfaceContainerLow,
                    in: RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .strokeBorder(AppColors.outline.opacity(0.6), lineWidth: 0.5)
        }
        .shadow(color: AppColors.shadow.opacity(0.04), radius: 4, y: 2)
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
        VStack(spacing: 12) {
            BrandMark()
            Text(.shoppingListEmptyTitle)
                .font(.title2.bold())
                .foregroundStyle(AppColors.textPrimary)
                .padding(.top, 8)
            Text(.shoppingListEmptySubtitle)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .multilineTextAlignment(.center)
            Button(.shoppingListEmptyCta, action: onCreate)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 16)
                .accessibilityIdentifier("lists.createFirst")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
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
