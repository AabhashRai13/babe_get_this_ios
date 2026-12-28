import SwiftUI

/// Copy for a "sign in to continue" gate. Title and body are required so each gate names
/// itself (Android AuthPromptDialog; strings voice_auth_* and share_auth_*).
struct AuthPromptContent: Equatable {
    let title: String
    let body: String

    static let voice = AuthPromptContent(
        title: String(localized: .voiceAuthTitle),
        body: String(localized: .voiceAuthBody))
    static let share = AuthPromptContent(
        title: String(localized: .shareAuthTitle),
        body: String(localized: .shareAuthBody))

    static var confirmTitle: String { String(localized: .authSignIn) }
    static var dismissTitle: String { String(localized: .authRegister) }
}

/// The prompt's sheet: "Sign in" (primary) and "Create account". Neither button closes it: the
/// screen's sheet route does, on the way to the auth sheet.
struct AuthPromptDialog: View {
    let content: AuthPromptContent
    let onLogin: () -> Void
    let onRegister: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        FittedSheet(title: content.title) {
            Text(content.body)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } actions: {
            SheetActionRow {
                Button(AuthPromptContent.dismissTitle, action: onRegister)
                    .buttonStyle(OutlinedButtonStyle())
                    .accessibilityIdentifier("authPrompt.register")
            } confirm: {
                Button(AuthPromptContent.confirmTitle, action: onLogin)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("authPrompt.login")
            }
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        AuthPromptDialog(content: .voice, onLogin: {}, onRegister: {}, onDismiss: {})
    }
}
