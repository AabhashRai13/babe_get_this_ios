import Observation
import UserNotifications

enum RunningLowDestination: Equatable {
    /// The list edited last, where the suggestions are.
    case list(ShoppingListSummary)
    case newList
}

/// Receives taps on notifications and keeps one until there is a screen to act on it: a tap can start
/// the app, before it knows who is signed in.
@MainActor
@Observable
final class NotificationRouter: NSObject {
    private(set) var hasWaitingTap = false
    private let lists: ShoppingListDao
    private let ownerId: @Sendable () -> String?
    private let analytics: any AnalyticsRepository

    init(lists: ShoppingListDao, ownerId: @escaping @Sendable () -> String?, analytics: any AnalyticsRepository) {
        self.lists = lists
        self.ownerId = ownerId
        self.analytics = analytics
    }

    func runningLowTapped() {
        analytics.track(.gotThisReminderOpened)
        hasWaitingTap = true
    }

    /// Where a waiting tap leads, once. Nil without one, and while the app is still starting. Chosen
    /// now, not when the notification was planned: that may have been days ago.
    func takeDestination(on screen: StartScreen) async -> RunningLowDestination? {
        guard hasWaitingTap, screen != .launch else { return nil }
        hasWaitingTap = false
        guard screen == .lists else { return nil }
        guard let list = try? await lists.mostRecentlyEdited(accountId: ownerId()) else { return .newList }
        return .list(ShoppingListSummary(
            id: list.id, name: list.name, totalItems: 0, pickedUpItems: 0,
            createdAt: Date(timeIntervalSince1970: Double(list.createdAt) / 1000)))
    }
}

extension NotificationRouter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == SystemNotificationGate.runningLowIdentifier,
              response.actionIdentifier == UNNotificationDefaultActionIdentifier
        else { return }
        await runningLowTapped()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
