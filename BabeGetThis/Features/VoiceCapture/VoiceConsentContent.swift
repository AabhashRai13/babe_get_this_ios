import SwiftUI

/// Shown in the voice sheet before the first recording.
struct VoiceConsentContent: View {
    let onAgree: () -> Void
    let onTypeInstead: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: AppMetrics.sheetSpacing) {
            Text(.voiceConsentTitle)
                .font(.title2.bold())
                .foregroundStyle(AppColors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(.voiceConsentBody)
            recipient(.voiceConsentGroq, systemImage: "waveform")
            recipient(.voiceConsentAnthropic, systemImage: "text.magnifyingglass")
            Text(.voiceConsentChoice)
            buttons
        }
        .font(.subheadline)
        .foregroundStyle(AppColors.textSecondary)
        .padding(.top, AppMetrics.sheetSpacing)
    }

    private func recipient(_ text: LocalizedStringResource, systemImage: String) -> some View {
        Label {
            Text(text).foregroundStyle(AppColors.textPrimary)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(AppColors.primary)
                .accessibilityHidden(true)
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button(.voiceConsentAgree, action: onAgree)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("voice.consent.agree")
            Button(.voiceTypeInstead, action: onTypeInstead)
                .buttonStyle(OutlinedButtonStyle())
            Button(.settingsPrivacyPolicyTitle) { openURL(PrivacyPolicy.url) }
                .foregroundStyle(AppColors.primary)
                .frame(maxWidth: .infinity, minHeight: AppMetrics.minTapTarget)
        }
    }
}
