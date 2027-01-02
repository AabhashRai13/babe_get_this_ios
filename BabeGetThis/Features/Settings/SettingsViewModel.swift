import Foundation
import Observation

/// Android's `settings_*` strings (SET-01, SET-02), with "App Store" where Android says Google Play.
enum SettingsStrings {
    static var title: String { String(localized: .settingsTitle) }
    static var privacySection: String { String(localized: .settingsPrivacySection) }
    static var gotThisSection: String { String(localized: .settingsGotThisSection) }
    static var aboutSection: String { String(localized: .settingsAboutSection) }
    static var analyticsTitle: String { String(localized: .settingsAnalyticsTitle) }
    static var analyticsSubtitle: String { String(localized: .settingsAnalyticsSubtitle) }
    static var crashTitle: String { String(localized: .settingsCrashTitle) }
    static var crashSubtitle: String { String(localized: .settingsCrashSubtitle) }
    static var rateTitle: String { String(localized: .settingsRateTitle) }
    static var rateSubtitle: String { String(localized: .settingsRateSubtitle) }
    static var privacyPolicyTitle: String { String(localized: .settingsPrivacyPolicyTitle) }
    static var privacyPolicySubtitle: String { String(localized: .settingsPrivacyPolicySubtitle) }
}

/// Settings sections, in display order. iOS has no list lock or shopping reminders, so neither section.
enum SettingsSection: Equatable {
    case privacy
    case gotThis
    case about

    var title: String {
        switch self {
        case .privacy: SettingsStrings.privacySection
        case .gotThis: SettingsStrings.gotThisSection
        case .about: SettingsStrings.aboutSection
        }
    }
}

/// What Settings changes. `consent` is the container's `TelemetryConsent` in the app, so a toggle reaches
/// Analytics and Crashlytics at once, not at the next launch (TEL-02).
struct SettingsDependencies {
    let consent: any TelemetryConsentStore
    let gotThis: GotThisSwitches
    let purchaseHistory: any PurchaseHistoryClearing
    let notifications: any NotificationGate
}

@MainActor
@Observable
final class SettingsViewModel {
    let sections: [SettingsSection] = [.privacy, .gotThis, .about]
    let versionFooter: String
    let privacyPolicyURL = PrivacyPolicy.url
    /// The App Store review page, or nil while the app has no listing (empty `BGTAppStoreID`).
    let rateURL: URL?

    private(set) var analyticsEnabled: Bool
    private(set) var crashReportingEnabled: Bool

    /// How clearing the purchase history went, for the screen to show once.
    private(set) var clearHistoryMessage: String?
    private(set) var isClearingHistory = false

    private let consent: any TelemetryConsentStore
    private let gotThis: GotThisSwitches
    private let purchaseHistory: any PurchaseHistoryClearing
    private let notifications: any NotificationGate
    private var notificationsAreRefused = false

    var showsRateRow: Bool { rateURL != nil }

    /// `infoDictionary` is the app's Info.plist, injectable for tests.
    init(dependencies: SettingsDependencies,
         infoDictionary info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        func string(_ key: String) -> String { info[key] as? String ?? "" }
        consent = dependencies.consent
        gotThis = dependencies.gotThis
        purchaseHistory = dependencies.purchaseHistory
        notifications = dependencies.notifications
        analyticsEnabled = consent.analyticsEnabled
        crashReportingEnabled = consent.crashReportingEnabled
        versionFooter = Self.versionFooter(name: string("CFBundleShortVersionString"), build: string("CFBundleVersion"))
        rateURL = Self.rateURL(appStoreID: string("BGTAppStoreID"))
    }

    func clearPurchaseHistory() async {
        guard !isClearingHistory else { return }
        isClearingHistory = true
        defer { isClearingHistory = false }
        clearHistoryMessage = switch await purchaseHistory.clearPurchaseHistory() {
        case .success: String(localized: .settingsClearHistoryDone)
        case .failure(let error): error.message
        }
    }

    func dismissClearHistoryMessage() {
        clearHistoryMessage = nil
    }

    var hintsEnabled: Bool {
        get { gotThis.hintsEnabled }
        set { gotThis.hintsEnabled = newValue }
    }

    var runningLowEnabled: Bool {
        get { gotThis.runningLowEnabled }
        set { gotThis.runningLowEnabled = newValue }
    }

    /// The suggestions on a list work without notifications, so the switch stays on beside it.
    var showsNotificationsBlocked: Bool { runningLowEnabled && notificationsAreRefused }

    func refreshNotificationPermission() async {
        notificationsAreRefused = await notifications.permission() == .refused
    }

    func setAnalyticsEnabled(_ enabled: Bool) {
        consent.analyticsEnabled = enabled
        analyticsEnabled = enabled
    }

    func setCrashReportingEnabled(_ enabled: Bool) {
        consent.crashReportingEnabled = enabled
        crashReportingEnabled = enabled
    }

    nonisolated static func versionFooter(name: String, build: String) -> String {
        String(localized: .settingsVersion(name, build))
    }

    nonisolated static func rateURL(appStoreID: String) -> URL? {
        let id = appStoreID.trimmingCharacters(in: .whitespaces)
        // An unexpanded "$(BGT_APP_STORE_ID)" counts as empty.
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)?action=write-review")
    }
}
