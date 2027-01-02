import SwiftUI

/// Switches between the signed-out flow and the app proper.
struct RootView: View {
    @Environment(AppContainer.self) private var container
    @State private var navigation = ListsNavigation()
    @State private var appliedInitialPath = false
    @State private var fittedSheetMaxHeight = CGFloat.infinity

    init() {
        BackChevron.install()
        NavigationBarTypography.apply()
    }

    var body: some View {
        Group {
            switch container.session.screen {
            case .launch:
                launchFrame
            case .welcome:
                NavigationStack { WelcomeView() }
            case .lists:
                NavigationStack(path: $navigation.path) {
                    ListsView(viewModel: container.lists, settings: container.settingsDependencies,
                              makeVoiceViewModel: { container.makeVoiceCaptureViewModel() },
                              onOpenList: { navigation.open($0) })
                }
                    .tint(AppColors.primary)
                    .environment(\.leaveAuthFromList) { exit in navigation.leaveAuth(exit) }
                    .onAppear {
                        guard !appliedInitialPath else { return }
                        appliedInitialPath = true
                        navigation.path = container.initialPath
                    }
            }
        }
        .environment(\.profileViewModel, container.profile)
        // Every screen below, sheets included, reports itself through it (TEL-03).
        .environment(\.screenTracker, container.screenTracker)
        .environment(\.fittedSheetMaxHeight, fittedSheetMaxHeight)
        .background { sheetHeightReader }
        // The profile's messages outlive its sheet: "Your account has been deleted" shows on
        // Welcome. While the sheet is up, it shows them itself.
        .overlay(alignment: .bottom) {
            if !container.lists.isProfilePresented {
                ProfileToastView(viewModel: container.profile)
            }
        }
        .unsyncedSignOutAlert(container.profile, isEnabled: !container.lists.isSheetPresented)
        .appleStillConnectedAlert(container.profile, isEnabled: !container.lists.isSheetPresented)
        .animation(.easeInOut(duration: 0.2), value: container.profile.toast)
        .animation(.default, value: container.session.screen)
        .task(id: WaitingTap(isWaiting: container.notificationRouter.hasWaitingTap, screen: container.session.screen)) {
            await followNotification()
        }
        // Signing out shows Welcome; the list screens it left behind must not come back.
        .onChange(of: container.session.screen) { _, screen in
            if screen == .welcome { navigation.signedOut() }
        }
        .bgtTypography()
    }

    /// A tap on a notification, and the screen it found.
    private struct WaitingTap: Equatable {
        let isWaiting: Bool
        let screen: StartScreen
    }

    private func followNotification() async {
        let screen = container.session.screen
        guard let destination = await container.notificationRouter
            .takeDestination(on: screen, openListId: navigation.path.last?.id)
        else { return }
        navigation.returnToLists()
        container.lists.go(to: destination)
    }

    /// Ignores the safe area as the launch screen does, so the icon does not move at hand-over.
    private var launchFrame: some View {
        ZStack {
            AppColors.background
            Image(.launchIcon).accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }

    private var sheetHeightReader: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: Self.fittedSheetMaxHeight(in: proxy), initial: true) { _, height in
                fittedSheetMaxHeight = height
            }
        }
    }

    /// The window's height less its top inset. The keyboard moves height from `size` into the
    /// bottom inset, so adding the two back together keeps it from shrinking open sheets.
    private static func fittedSheetMaxHeight(in proxy: GeometryProxy) -> CGFloat {
        proxy.size.height + proxy.safeAreaInsets.bottom - AppMetrics.sheetTopGap
    }
}

#Preview {
    RootView().environment(AppContainer.preview)
}
