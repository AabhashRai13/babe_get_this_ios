@testable import BabeGetThis

final class FakeVoiceConsent: VoiceSharingConsenting, @unchecked Sendable {
    private(set) var isGiven: Bool

    init(isGiven: Bool = true) { self.isGiven = isGiven }

    func give() { isGiven = true }
}
