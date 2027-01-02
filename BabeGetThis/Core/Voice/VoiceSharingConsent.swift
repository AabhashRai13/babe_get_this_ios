import Foundation

/// The user's agreement that recordings go to Groq and their text to Anthropic (App Review guideline
/// 5.1.2(i): name the companies and ask first). Nothing is recorded without it.
protocol VoiceSharingConsenting: Sendable {
    var isGiven: Bool { get }
    func give()
}

/// Given by a person, not by a phone: another account that signs in here is asked again.
struct VoiceSharingConsent: VoiceSharingConsenting, @unchecked Sendable {
    private static let agreedByKey = "voice_sharing_agreed_by"

    private let defaults: UserDefaults
    private let currentUserId: @Sendable () -> String?

    init(defaults: UserDefaults = .standard, currentUserId: @escaping @Sendable () -> String?) {
        self.defaults = defaults
        self.currentUserId = currentUserId
    }

    var isGiven: Bool {
        guard let userId = currentUserId() else { return false }
        return defaults.string(forKey: Self.agreedByKey) == userId
    }

    func give() {
        guard let userId = currentUserId() else { return }
        defaults.set(userId, forKey: Self.agreedByKey)
    }
}
