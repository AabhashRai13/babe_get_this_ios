import SwiftUI

/// Settings, pushed from the lists in every auth state (NAV-05). SET-01: Privacy, Got This, About, then the
/// version footer.
struct SettingsView: View {
    static let title = SettingsStrings.title            // settings

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: SettingsViewModel
    @State private var isConfirmingClearHistory = false

    init(dependencies: SettingsDependencies) {
        _viewModel = State(initialValue: SettingsViewModel(dependencies: dependencies))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(viewModel.sections, id: \.title) { section in
                    header(section.title)
                    card(of: section)
                }
                Text(viewModel.versionFooter)
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            }
        }
        .background(AppColors.background)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .reportsScreen(.settings)
        // Again on each return: the answer may have changed in the system settings.
        .task(id: scenePhase) { await viewModel.refreshNotificationPermission() }
        .alert(Text(.settingsClearHistoryTitle), isPresented: $isConfirmingClearHistory) {
            Button(.settingsClearHistoryConfirm, role: .destructive) { Task { await viewModel.clearPurchaseHistory() } }
            Button(.cancel, role: .cancel) {}
        } message: {
            Text(.settingsClearHistoryMessage)
        }
        .overlay(alignment: .bottom) { clearHistorySnackbar }
        .animation(.easeInOut(duration: 0.2), value: viewModel.clearHistoryMessage)
    }

    @ViewBuilder private var clearHistorySnackbar: some View {
        if let message = viewModel.clearHistoryMessage {
            Snackbar(message: message)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: message) {
                    AccessibilityNotification.Announcement(message).post()
                    try? await Task.sleep(for: SnackbarDuration.short)
                    if !Task.isCancelled { viewModel.dismissClearHistoryMessage() }
                }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.bold())
            .foregroundStyle(AppColors.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, AppMetrics.screenPadding + AppMetrics.settingsRowPadding)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func card(of section: SettingsSection) -> some View {
        VStack(spacing: 0) {
            switch section {
            case .privacy: privacyRows
            case .gotThis: gotThisRows
            case .about: aboutRows
            }
        }
        .cardSurface()
        .padding(AppMetrics.screenPadding)
    }

    private var analyticsBinding: Binding<Bool> {
        Binding(get: { viewModel.analyticsEnabled }, set: { viewModel.setAnalyticsEnabled($0) })
    }

    private var crashReportingBinding: Binding<Bool> {
        Binding(get: { viewModel.crashReportingEnabled }, set: { viewModel.setCrashReportingEnabled($0) })
    }

    @ViewBuilder private var privacyRows: some View {
        toggleRow(title: SettingsStrings.analyticsTitle, subtitle: SettingsStrings.analyticsSubtitle,
                  icon: "chart.bar", isOn: analyticsBinding)
        toggleRow(title: SettingsStrings.crashTitle, subtitle: SettingsStrings.crashSubtitle,
                  icon: "ladybug", isOn: crashReportingBinding)
    }

    @ViewBuilder private var gotThisRows: some View {
        toggleRow(title: String(localized: .settingsGotThisHintsTitle),
                  subtitle: String(localized: .settingsGotThisHintsSubtitle),
                  icon: "clock.arrow.circlepath", isOn: $viewModel.hintsEnabled)
        toggleRow(title: String(localized: .settingsGotThisRunningLowTitle),
                  subtitle: String(localized: .settingsGotThisRunningLowSubtitle),
                  icon: "cart.badge.plus", isOn: $viewModel.runningLowEnabled)
        if viewModel.showsNotificationsBlocked {
            SettingsRow(title: String(localized: .settingsGotThisRunningLowBlocked), icon: "bell.slash",
                        onTap: openNotificationSettings)
        }
        SettingsRow(
            title: String(localized: .settingsClearHistoryTitle),
            subtitle: String(localized: .settingsClearHistorySubtitle),
            icon: "trash",
            onTap: { isConfirmingClearHistory = true }
        )
        .disabled(viewModel.isClearingHistory)
    }

    private func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    /// A row with a switch. Tapping the label flips it too. VoiceOver reads the row as one switch
    /// with the title as its label, the subtitle, and the on/off value, instead of a silent label
    /// button next to a switch that has no subtitle.
    private func toggleRow(title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        SettingsRow(title: title, subtitle: subtitle, icon: icon, onTap: { isOn.wrappedValue.toggle() }) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                // Android's M3 Switch tracks in colorScheme.primary; iOS would show system green.
                .tint(AppColors.primary)
        }
        .accessibilityRepresentation {
            Toggle(isOn: isOn) {
                Text(title)
                Text(subtitle)
            }
        }
    }

    @ViewBuilder private var aboutRows: some View {
        if let rateURL = viewModel.rateURL {
            SettingsRow(
                title: SettingsStrings.rateTitle,
                subtitle: SettingsStrings.rateSubtitle,
                icon: "star",
                onTap: { openURL(rateURL) }
            )
        }
        SettingsRow(
            title: SettingsStrings.privacyPolicyTitle,
            subtitle: SettingsStrings.privacyPolicySubtitle,
            icon: "hand.raised",
            onTap: { openURL(viewModel.privacyPolicyURL) }
        )
    }
}

#Preview {
    NavigationStack { SettingsView(dependencies: AppContainer.preview.settingsDependencies) }
}
