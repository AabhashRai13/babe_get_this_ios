import Foundation

/// The one-time "your lists are now in your account" dialog (Android `adoption_notice*` strings).
enum AdoptionNoticeCopy {
    static var ok: String { String(localized: .adoptionNoticeOk) }
    static var privacyPolicy: String { String(localized: .adoptionNoticePrivacy) }
    static let privacyPolicyURL = PrivacyPolicy.url

    /// Android plural `adoption_notice`: "one" for exactly 1, "other" for everything else.
    static func message(count: Int) -> String {
        String(localized: .adoptionNotice(count))
    }
}
