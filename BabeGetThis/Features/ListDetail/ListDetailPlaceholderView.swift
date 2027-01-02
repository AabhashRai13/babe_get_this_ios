import SwiftUI

/// Entry point for the list detail screen. Keeps the placeholder's type name and initialiser
/// so `ListsView` is unchanged; the item repository comes from the `AppContainer` in the environment.
struct ListDetailPlaceholderView: View {
    let list: ShoppingListSummary
    @Environment(AppContainer.self) private var container

    var body: some View {
        ListDetailScreen(list: list, models: container.makeListDetailModels(forList: list.id),
                         authState: { [authState = container.authState] in authState.authState },
                         makeVoiceViewModel: { container.makeVoiceCaptureViewModel() },
                         leaveCleaner: container.listRepository)
            .reportsScreen(.shoppingItems)
    }
}

/// UIKit share sheet for "Share as text".
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let text: String
    /// Runs when the controller finishes (an activity completed or the sheet was closed).
    /// UIKit dismisses it itself, so SwiftUI's binding has to be cleared here.
    let onFinish: @MainActor () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            Task { @MainActor in onFinish() }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// List detail screen: progress, active items grouped by shop then category, completed items,
/// all live from the database. An empty list shows the first-item prompt instead
/// (Android `ShoppingItemsScreen`).
struct ListDetailScreen: View {
    let list: ShoppingListSummary
    @State private var model: ListDetailViewModel
    @State private var gotThis: GotThisViewModel
    @Environment(AppContainer.self) private var container
    @State private var undoTask: Task<Void, Never>?
    @State private var errorTask: Task<Void, Never>?
    @State private var chrome: ListDetailChromeModel
    @State private var leaveGuard: ListLeaveGuard
    @State private var isHeaderVisible = true
    @State private var titleMaxY: CGFloat?
    @State private var barMaxY: CGFloat = 0
    @Environment(\.leaveAuthFromList) private var leaveAuthFromList
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private let makeVoiceViewModel: () -> VoiceCaptureViewModel

    private static let snackbarMotion = Animation.easeOut(duration: 0.25)

    /// `models` come from `AppContainer.makeListDetailModels(forList:)`, which wires their analytics.
    init(list: ShoppingListSummary, models: ListDetailModels,
         authState: @escaping () -> AuthState,
         makeVoiceViewModel: @escaping () -> VoiceCaptureViewModel,
         leaveCleaner: any ListLeaveCleaning) {
        self.list = list
        self.makeVoiceViewModel = makeVoiceViewModel
        let viewModel = models.items
        _model = State(initialValue: viewModel)
        _gotThis = State(initialValue: models.gotThis)
        _chrome = State(initialValue: ListDetailChromeModel(
            listName: list.name, authState: authState, items: { viewModel.items },
            shareLive: models.shareLive))
        _leaveGuard = State(initialValue: ListLeaveGuard(listId: list.id, cleaner: leaveCleaner))
    }

    var body: some View {
        Group {
            if model.isEmpty {
                screenWithoutItems
            } else {
                itemList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { barEdgeReader }
        .background(AppColors.background)
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: AppMetrics.fabSpacing) {
                Button {
                    chrome.voiceFabTapped()
                } label: {
                    VoiceFABIcon()
                }
                .accessibilityLabel(Text(.voiceAdd))
                .accessibilityShowsLargeContentViewer {
                    Label { Text(.voiceAdd) } icon: { Image(systemName: "mic.fill") }
                }
                .accessibilityIdentifier("voice-fab")
                // The empty state has its own "Add first item" button (Android hides the FAB too).
                if model.hasLoaded && !model.isEmpty {
                    Button {
                        chrome.addItemTapped()
                    } label: {
                        Label(.add, systemImage: "plus")
                    }
                    .buttonStyle(TonalFABStyle())
                    .accessibilityIdentifier("add-item-button")
                }
            }
            .padding(AppMetrics.screenPadding)
        }
        .toolbar {
            // The bar drops its own inline title when this screen is pushed just after a sheet
            // closed on the lists, so the name is drawn here.
            ToolbarItem(placement: .principal) {
                Text(list.name)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHidden(isHeaderVisible)
                    .opacity(isHeaderVisible ? 0 : 1)
                    .animation(ListDetailMotion.barTitleFade, value: isHeaderVisible)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                ForEach(ListDetailChromeModel.topBarActions) { action in
                    Button(action.title, systemImage: action.systemImage) { chrome.perform(action) }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("detail.\(action.rawValue)")
                }
            }
        }
        .sheet(item: presentedSheet, onDismiss: { chrome.sheetDidDismiss() }) { sheet in
            content(of: sheet)
                // The screen's own snackbar can't show over a sheet.
                .overlayPreferenceValue(PinnedActionsHeightKey.self, alignment: .bottom) { actionsHeight in
                    if chrome.sheets.presented == sheet {
                        errorSnackbar.padding(.bottom, actionsHeight + AppMetrics.screenPadding)
                    }
                }
                .animation(Self.snackbarMotion, value: model.errorMessage)
        }
        .sheetDismissalWatchdog(isDismissing: chrome.sheets.isDismissing) { chrome.sheetDidDismiss() }
        .sheet(isPresented: $chrome.isShareLivePresented) {
            if let shareLive = chrome.shareLive {
                ShareLiveSheet(viewModel: shareLive, onDone: { chrome.isShareLivePresented = false })
                    .presentationDetents([.medium])
            }
        }
        .sheet(isPresented: Binding(
            get: { chrome.sharedText != nil },
            set: { if !$0 { chrome.sharedText = nil } }
        )) {
            ActivityShareSheet(text: chrome.sharedText ?? "", onFinish: { chrome.shareSheetFinished() })
                .presentationDetents([.medium, .large])
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if !chrome.sheets.isBusy { errorSnackbar }
                if let message = model.undoMessage {
                    UndoSnackbar(message: message) {
                        undoTask?.cancel()
                        SystemHapticPlayer().play(.light)
                        // Not tied to the screen: an undo tapped just before leaving still runs,
                        // and the leave teardown waits for it.
                        leaveGuard.trackUndo { await model.undoDelete() }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, AppMetrics.buttonHeight + AppMetrics.screenPadding * 2)
        }
        .animation(ListDetailMotion.rowMove(reduceMotion: reduceMotion), value: model.items)
        .animation(ListDetailMotion.rowMove(reduceMotion: reduceMotion), value: gotThis.usuals)
        .animation(Self.snackbarMotion, value: model.undoMessage)
        .animation(Self.snackbarMotion, value: model.errorMessage)
        .navigationTitle(list.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.observeItems() }
        .task { await gotThis.observe() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await gotThis.resumed() } }
        }
        // Live sync while open (RT-03); SwiftUI cancels it, closing any channel, when the screen goes.
        .task(id: list.id) {
            await ListRealtimeLifecycle(
                listId: list.id, shareState: container.listRepository,
                catchUp: { [container] in container.syncEngine },
                changes: { [container] in SharedListRemoteChanges(remote: container.sharedListRemote) }
            ).run()
        }
        .edgeOnlySwipeBack()
        .leaveEmptyListGuard(leaveGuard, model: model)
        .leavesWhenListIsGone(listId: list.id, repository: container.listRepository,
                              chrome: chrome, leaveGuard: leaveGuard)
        .onChange(of: model.errorMessage) { _, message in
            guard message != nil else { return }
            errorTask?.cancel()
            errorTask = Task {
                try? await Task.sleep(for: SnackbarDuration.short)
                if !Task.isCancelled { model.errorMessage = nil }
            }
        }
    }

    private var presentedSheet: Binding<ListDetailSheet?> {
        Binding(get: { chrome.sheets.presented },
                set: { if $0 == nil { chrome.sheetSwipedAway() } })
    }

    @ViewBuilder
    private func content(of sheet: ListDetailSheet) -> some View {
        switch sheet {
        case .authPrompt(let prompt): authPromptSheet(prompt)
        case .auth(let route): authSheet(route)
        case .voice: voiceSheet
        case .addItem:
            AddItemSheet(categorySource: container.categoryPickerSource) { await model.add($0, picker: $1) }
        case .editItem(let item):
            AddItemSheet(editing: item, categorySource: container.categoryPickerSource) {
                await model.edit(item.id, with: $0, picker: $1)
            }
        }
    }

    private func authPromptSheet(_ prompt: AuthPromptContent) -> some View {
        AuthPromptDialog(content: prompt,
                         onLogin: { chrome.promptSignIn() },
                         onRegister: { chrome.promptCreateAccount() })
    }

    /// NAV-03: Close and success both pop this screen to the lists, like Android.
    private func authSheet(_ route: ListDetailChromeModel.AuthRoute) -> some View {
        AuthSheet(initialRoute: route, below: .list) { exit in
            chrome.authRoute = nil
            leaveAuthFromList(exit)
        }
    }

    private var voiceSheet: some View {
        VoiceCaptureSheet(
            viewModel: makeVoiceViewModel(),
            persist: { [model, repository = container.listRepository] in
                await model.addItemsWithVoice($0, using: repository)
            },
            onDismiss: { chrome.isVoicePresented = false },
            onSwitchToType: { chrome.typeInsteadOfVoice() })
    }

    @ViewBuilder
    private var errorSnackbar: some View {
        if let message = model.errorMessage {
            Snackbar(message: message)
                .transition(ListDetailMotion.snackbarTransition(reduceMotion: reduceMotion))
        }
    }

    private var header: some View {
        ListDetailHeaderView(name: list.name, accent: ListAccent(listId: list.id)) { frame in
            titleMaxY = frame.maxY
            updateHeaderVisibility()
        }
        // One element first: `accessibilityHidden(false)` would bring the hidden tile back.
        .accessibilityElement(children: .combine)
        .accessibilityHidden(!isHeaderVisible)
    }

    /// The screen's content starts at the navigation bar's bottom edge.
    private var barEdgeReader: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.frame(in: .global).minY, initial: true) { _, minY in
                barMaxY = minY
                updateHeaderVisibility()
            }
        }
    }

    private func updateHeaderVisibility() {
        guard let titleMaxY else { return }
        isHeaderVisible = HeaderVisibility.isVisible(titleMaxY: titleMaxY, barMaxY: barMaxY)
    }

    /// The list also drops its header row when its last item goes, and the empty screen then
    /// shows a header of its own.
    private func headerRowDisappeared() {
        guard !model.isEmpty else { return }
        titleMaxY = nil
        isHeaderVisible = false
    }

    /// Only the title until the items have been read, so an unread list is not taken for an empty one.
    /// Fills the screen, and scrolls when the largest text sizes make it taller than that.
    private var screenWithoutItems: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 0) {
                    header.padding(.horizontal, AppMetrics.screenPadding)
                    usualsRow.padding(.horizontal, AppMetrics.screenPadding)
                    if model.hasLoaded {
                        FirstItemPromptView { chrome.addItemTapped() }
                    }
                }
                .frame(minHeight: screen.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var itemList: some View {
        List {
            header
                .plainRow(bottom: AppMetrics.headerSpacing)
                .onDisappear { headerRowDisappeared() }

            ProgressCardView(total: model.totalCount, pickedUp: model.pickedUpCount)
                .plainRow(top: 8, bottom: 16)

            if gotThis.usuals != nil {
                usualsRow.plainRow(bottom: 16)
            }

            if !model.activeItems.isEmpty {
                SectionHeaderView(title: String(localized: .shoppingItemsActive), count: model.activeItems.count)
                    .plainRow(bottom: 8)
                ForEach(model.activeGroups) { shopGroup in
                    if model.showsShopHeader(shopGroup) {
                        GroupHeaderView(title: shopGroup.title, systemImage: "storefront")
                            .plainRow(top: 8, bottom: 4)
                    }
                    ForEach(shopGroup.categories) { category in
                        if !shopGroup.hidesCategoryHeaders {
                            GroupHeaderView(title: category.title)
                                .plainRow(bottom: 4)
                        }
                        ForEach(category.items) { itemRow($0) }
                    }
                }
            }

            if !model.completedItems.isEmpty {
                SectionHeaderView(title: String(localized: .shoppingItemsCompleted))
                    .plainRow(top: 16, bottom: 8)
                ForEach(model.completedItems) { itemRow($0) }
            }

            Color.clear.frame(height: 80).plainRow()
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var usualsRow: some View {
        if let usuals = gotThis.usuals {
            UsualsRow(
                state: usuals,
                onAdd: { item in
                    SystemHapticPlayer().play(.light)
                    Task { await gotThis.addUsual(item) }
                },
                onExpand: { gotThis.expandUsuals() },
                onNotNow: { gotThis.hideUsualsForNow() },
                onHeadsUp: gotThis.offersWeeklyHeadsUp ? { Task { await gotThis.askForWeeklyHeadsUp() } } : nil)
        }
    }

    private func boughtHint(for item: ShoppingItem, onRemove: @escaping () -> Void) -> BoughtHintMenu? {
        gotThis.hintsByItemId[item.id].map { hint in
            BoughtHintMenu(daysAgo: hint.daysAgo, onRemove: onRemove,
                           onMute: { Task { await gotThis.muteHint(itemId: item.id) } })
        }
    }

    private func itemRow(_ item: ShoppingItem) -> some View {
        let actions = ItemCardActions.forItem(
            item, in: model,
            onEdit: { chrome.edit(item) },
            onDelete: {
                Task {
                    await model.delete(item.id)
                    if model.undoMessage != nil { scheduleUndoDismissal() }
                }
            })
        let isPickedUp = model.isShownPickedUp(item)
        return actions.card(isPickedUp: isPickedUp) {
            ItemCardView(item: item, isPickedUp: isPickedUp, onTick: {
                SystemHapticPlayer().play(.light)
                model.tick(item.id)
            }, onEdit: actions.onEdit, boughtHint: boughtHint(for: item, onRemove: actions.onDelete))
        }
        .plainRow(bottom: 8)
    }

    private func scheduleUndoDismissal() {
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: ListDetailViewModel.undoSnackbarDuration)
            if !Task.isCancelled { model.dismissUndo() }
        }
    }
}

private extension View {
    /// A borderless, transparent list row with the screen's horizontal padding.
    func plainRow(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: AppMetrics.screenPadding,
                                      bottom: bottom, trailing: AppMetrics.screenPadding))
    }
}

/// The voice FAB's face. Android: a filled primary circle with an on-primary icon, the headline quick-add.
/// It stops growing at the first accessibility size (all the way it reached ~130 pt and covered
/// the items); the button shows the large content viewer instead.
struct VoiceFABIcon: View {
    var body: some View {
        VoiceFABFace().dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct VoiceFABFace: View {
    /// 48 pt at the default text size; grows with the title3 glyph inside it.
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = AppMetrics.smallFABSize

    var body: some View {
        Image(systemName: "mic.fill")
            .font(.title3)
            .foregroundStyle(AppColors.onPrimary)
            .frame(width: side, height: side)
            .background(AppColors.primary, in: Circle())
            .shadow(color: AppColors.shadow.opacity(0.12),
                    radius: AppMetrics.fabShadowRadius, y: AppMetrics.fabShadowY)
    }
}
