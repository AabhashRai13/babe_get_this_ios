import Foundation
import UserNotifications

enum NotificationPermission: Sendable {
    case notAsked
    case allowed
    case refused
}

/// The system's notifications, as far as the running-low one needs them.
protocol NotificationGate: Sendable {
    func permission() async -> NotificationPermission
    /// Shows the system's question. iOS asks only once; later calls return the answer given then.
    func requestPermission() async -> Bool
    /// Replaces the notification scheduled before, if it has not fired.
    func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async throws
    func cancelScheduled() async
    /// Takes one that has already fired off the lock screen and out of Notification Center.
    func removeShown() async
}

struct SystemNotificationGate: NotificationGate {
    static let runningLowIdentifier = "running_low"

    private var center: UNUserNotificationCenter { .current() }

    func permission() async -> NotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .refused
        default: .allowed
        }
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async throws {
        let content = UNMutableNotificationContent()
        content.title = RunningLowMessage.title
        content.body = RunningLowMessage.body(names: plan.names, more: plan.more)
        content.sound = .default
        try await center.add(UNNotificationRequest(
            identifier: Self.runningLowIdentifier, content: content, trigger: Self.trigger(for: plan, in: zone)))
    }

    func cancelScheduled() async {
        center.removePendingNotificationRequests(withIdentifiers: [Self.runningLowIdentifier])
    }

    func removeShown() async {
        center.removeDeliveredNotifications(withIdentifiers: [Self.runningLowIdentifier])
    }

    /// The components carry no time zone, so it is 18:00 wherever the phone is by then.
    static func trigger(for plan: RunningLowPlan, in zone: TimeZone) -> UNCalendarNotificationTrigger {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = Date(timeIntervalSince1970: Double(plan.firesAt) / 1000)
        let evening = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return UNCalendarNotificationTrigger(dateMatching: evening, repeats: false)
    }
}
