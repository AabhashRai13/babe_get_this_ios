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
    private let database: AppDatabase
    private let ownerId: @Sendable () -> String?
    private let analytics: any AnalyticsRepository

    init(database: AppDatabase, ownerId: @escaping @Sendable () -> String?, analytics: any AnalyticsRepository) {
        self.database = database
        self.ownerId = ownerId
        self.analytics = analytics
    }

    func runningLowTapped() {
        analytics.track(.gotThisReminderOpened)
        hasWaitingTap = true
    }

    /// Where a waiting tap leads, once. Nil when the app should stay where it is, and while it is still
    /// starting. Chosen now, not when the notification was planned: that may have been days ago.
    func takeDestination(on screen: StartScreen, openListId: String? = nil) async -> RunningLowDestination? {
        guard hasWaitingTap, screen != .launch else { return nil }
        hasWaitingTap = false
        guard screen == .lists else { return nil }
        let (database, owner) = (database, ownerId())
        // In a task of its own: taking the tap changes what the calling view watches, which cancels its task.
        let choice = Task { () throws -> RunningLowDestination? in
            if let openListId, try await database.items.itemsByListIdOnce(openListId).isEmpty {
                // Leaving an empty list deletes it, and it shows the suggestions as well as any other.
                return nil
            }
            guard let list = try await database.lists.mostRecentlyEdited(accountId: owner) else { return .newList }
            return list.id == openListId ? nil : .list(ShoppingListSummary(list))
        }
        return try? await choice.value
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

private extension ShoppingListSummary {
    /// Enough to open the list's screen, which reads its items itself.
    init(_ list: ShoppingListRecord) {
        self.init(id: list.id, name: list.name, totalItems: 0, pickedUpItems: 0,
                  createdAt: Date(timeIntervalSince1970: Double(list.createdAt) / 1000))
    }
}
