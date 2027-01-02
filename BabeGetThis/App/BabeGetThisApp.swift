import GoogleSignIn
import SwiftUI
import UserNotifications

@main
struct BabeGetThisApp: App {
    @State private var container: AppContainer
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container = AppContainer.live()
        _container = State(initialValue: container)
        // Before the app has finished launching, or the tap that started it is lost.
        UNUserNotificationCenter.current().delegate = container.notificationRouter
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(container)
                // The Google sheet returns through the app's reversed-client-id URL (AUTH-05).
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        }
        // Coming back to the foreground kicks a push + catch-up (TRIG-02).
        .onChange(of: scenePhase, initial: true) { _, phase in
            container.scenePhaseChanged(phase)
        }
    }
}
