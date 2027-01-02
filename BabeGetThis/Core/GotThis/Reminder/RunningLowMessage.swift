import Foundation

/// The words of the running-low notification.
enum RunningLowMessage {
    private static let maxNameLength = 40

    static var title: String { String(localized: .gotThisNotificationTitle) }

    /// One to three names; `more` only comes with three.
    static func body(names: [String], more: Int) -> String {
        let names = names.map(cut)
        switch names.count {
        case 1: return String(localized: .gotThisNotificationOne(names[0]))
        case 2: return String(localized: .gotThisNotificationTwo(names[0], names[1]))
        case 3 where more > 0: return String(localized: .gotThisNotificationMore(names[0], names[1], names[2], more))
        case 3: return String(localized: .gotThisNotificationThree(names[0], names[1], names[2]))
        default: return ""
        }
    }

    private static func cut(_ name: String) -> String {
        name.count > maxNameLength ? name.prefix(maxNameLength - 1) + "…" : name
    }
}
