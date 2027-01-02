import XCTest
@testable import BabeGetThis

final class VoiceSharingConsentTests: XCTestCase {
    private let suiteName = "voice-consent-\(UUID().uuidString)"
    private var defaults: UserDefaults!

    override func setUp() { defaults = UserDefaults(suiteName: suiteName) }
    override func tearDown() { defaults.removePersistentDomain(forName: suiteName) }

    private func consent(of userId: String?) -> VoiceSharingConsent {
        VoiceSharingConsent(defaults: defaults, currentUserId: { userId })
    }

    func testItIsNotGivenUntilTheUserAgrees() {
        XCTAssertFalse(consent(of: "u1").isGiven)

        consent(of: "u1").give()

        XCTAssertTrue(consent(of: "u1").isGiven, "and is remembered by a new instance, as after a relaunch")
    }

    func testAnotherAccountIsAskedAgain() {
        consent(of: "u1").give()

        XCTAssertFalse(consent(of: "u2").isGiven)
        XCTAssertFalse(consent(of: nil).isGiven)
    }

    func testNobodyCanAgreeWithoutAnAccount() {
        consent(of: nil).give()

        XCTAssertFalse(consent(of: nil).isGiven)
    }
}
