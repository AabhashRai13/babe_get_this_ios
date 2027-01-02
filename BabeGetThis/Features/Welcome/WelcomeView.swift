import SwiftUI

/// First launch, signed out: guest or account (Android WelcomeScreen, decision 008).
/// Guests keep lists on this phone only; an account syncs them, shares them and unlocks voice.
struct WelcomeView: View {
    @Environment(AppContainer.self) private var container
    @State private var showSignIn = false

    var body: some View {
        CenteredScrollView {
            VStack(spacing: 0) {
                BrandMark()
                Text(.appName)
                    .font(.largeTitle.bold())
                    .foregroundStyle(AppColors.primary)
                    .padding(.top, 16)

                VStack(spacing: 16) {
                    // The account route is primary: it is what sharing and voice need.
                    // A Button, not a NavigationLink with a tap gesture: VoiceOver, Switch Control
                    // and keyboard activations skip gesture recognisers, and would go unreported.
                    Button(.welcomeSignIn) {
                        container.welcomeViewModel.onSignIn()
                        showSignIn = true
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("welcome.signIn")

                    Button(.welcomeContinueAsGuest) {
                        container.welcomeViewModel.onContinueAsGuest()
                    }
                    .buttonStyle(OutlinedButtonStyle())
                    .accessibilityIdentifier("welcome.guest")
                }
                .padding(.top, 40)
            }
            .padding(.horizontal, AppMetrics.welcomePadding)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
        .background(AppColors.background)
        .toolbar(.hidden, for: .navigationBar)
        .reportsScreen(.welcome)
        // The same auth flow as the lists use, opened over Welcome (NAV-03): Close comes back
        // here with nothing persisted, and signing in lands on the lists, dropping Welcome.
        .sheet(isPresented: $showSignIn) {
            AuthSheet(flow: AuthFlow(start: .login, below: .welcome)) { exit in
                showSignIn = false
                container.session.leaveAuth(exit)
            }
        }
    }
}

/// The app icon's pebble pair, shared by Welcome and Sign in. It grows with Dynamic Type alongside
/// the large title under it, up to the first accessibility size, so it never crowds out the buttons.
struct BrandMark: View {
    var maxSide = CGFloat.infinity

    var body: some View {
        ScaledPebbleDuo(maxSide: maxSide)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Apart from `BrandMark` because a view's own `@ScaledMetric` ignores a cap set in its body.
private struct ScaledPebbleDuo: View {
    let maxSide: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 168

    var body: some View {
        PebbleDuo()
            .frame(width: min(size, maxSide), height: min(size, maxSide))
    }
}

#Preview {
    NavigationStack { WelcomeView() }
        .environment(AppContainer.preview)
}
