import Observation
import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisAccessTest`, with the flags fetched here too.
@MainActor
final class GotThisSwitchesTests: XCTestCase {
    /// Holdout number 12.
    private let regular = "22222222-2222-2222-2222-222222222222"
    /// Holdout number 2.
    private let heldOut = "11111111-1111-1111-1111-111111111111"

    private func switches(_ change: (FakeGotThisPrefs) -> Void = { _ in }, flags: FakeFeatureFlags = FakeFeatureFlags()) -> GotThisSwitches {
        let prefs = FakeGotThisPrefs()
        prefs.holdoutOn = true
        change(prefs)
        return GotThisSwitches(prefs: prefs, flags: flags)
    }

    func testOutsideTheHoldoutBothPartsShow() {
        let switches = switches()
        XCTAssertFalse(switches.isHoldout(regular))
        XCTAssertTrue(switches.showsHints(for: regular))
        XCTAssertTrue(switches.showsRunningLow(for: regular))
    }

    func testInTheHoldoutBothPartsAreOnlyMeasured() {
        let switches = switches()
        XCTAssertTrue(switches.isHoldout(heldOut))
        XCTAssertFalse(switches.showsHints(for: heldOut))
        XCTAssertFalse(switches.showsRunningLow(for: heldOut))
        XCTAssertTrue(switches.hintsAreOn)
        XCTAssertTrue(switches.runningLowIsOn)
    }

    func testAGuestUsesTheNumberDrawnOnThePhone() {
        XCTAssertTrue(switches { $0.guestHoldoutNumber = 9 }.isHoldout(nil))
        XCTAssertFalse(switches { $0.guestHoldoutNumber = 10 }.isHoldout(nil))
    }

    func testWithoutTheHoldoutFlagEveryoneSeesIt() {
        let switches = switches { $0.holdoutOn = false }
        XCTAssertTrue(switches.showsHints(for: heldOut))
    }

    func testSwitchedOffByTheServerNothingShowsOrIsMeasured() {
        let switches = switches { $0.killed = true }
        XCTAssertFalse(switches.showsHints(for: regular))
        XCTAssertFalse(switches.showsRunningLow(for: regular))
        XCTAssertFalse(switches.hintsAreOn)
        XCTAssertFalse(switches.runningLowIsOn)
    }

    func testEachOfThePersonsSwitchesHidesOnlyItsPart() {
        let noHints = switches { $0.hintsEnabled = false }
        XCTAssertFalse(noHints.showsHints(for: regular))
        XCTAssertFalse(noHints.hintsAreOn)
        XCTAssertTrue(noHints.showsRunningLow(for: regular))
        let noRunningLow = switches { $0.runningLowEnabled = false }
        XCTAssertTrue(noRunningLow.showsHints(for: regular))
        XCTAssertFalse(noRunningLow.showsRunningLow(for: regular))
        XCTAssertFalse(noRunningLow.runningLowIsOn)
    }

    func testThePersonsSwitchesAreRemembered() {
        let prefs = FakeGotThisPrefs()
        let switches = GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags())
        switches.hintsEnabled = false
        switches.runningLowEnabled = false
        XCTAssertFalse(prefs.hintsEnabled)
        XCTAssertFalse(prefs.runningLowEnabled)
    }

    // MARK: - Flags

    func testTheFlagTurnsTheFeatureOnAndIsRemembered() async {
        let prefs = FakeGotThisPrefs()
        prefs.killed = true
        prefs.holdoutOn = true
        let switches = GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags(["got_this": true]))
        let cameOn = await switches.loadFlagsIfNeeded()
        XCTAssertTrue(cameOn)
        XCTAssertTrue(switches.showsHints(for: heldOut), "no holdout row means no holdout")
        XCTAssertFalse(prefs.killed)
        XCTAssertFalse(prefs.holdoutOn)
    }

    func testAMissingFlagTurnsTheFeatureOff() async {
        let switches = switches(flags: FakeFeatureFlags(["got_this_holdout": true]))
        let cameOn = await switches.loadFlagsIfNeeded()
        XCTAssertFalse(cameOn)
        XCTAssertFalse(switches.showsHints(for: regular))
    }

    func testAFailedFetchKeepsWhatWasKnownAndIsTriedAgain() async {
        let flags = FakeFeatureFlags(nil)
        let switches = switches({ $0.killed = true }, flags: flags)
        let offline = await switches.loadFlagsIfNeeded()
        XCTAssertFalse(offline)
        XCTAssertFalse(switches.showsHints(for: regular))
        flags.answer = ["got_this": true]
        let online = await switches.loadFlagsIfNeeded()
        XCTAssertTrue(online)
        XCTAssertTrue(switches.showsHints(for: regular))
    }

    func testASuccessfulFetchIsNotRepeated() async {
        let flags = FakeFeatureFlags(["got_this": true])
        let switches = switches(flags: flags)
        _ = await switches.loadFlagsIfNeeded()
        _ = await switches.loadFlagsIfNeeded()
        XCTAssertEqual(flags.fetches, 1)
    }

    func testAScreenReadingASwitchIsToldWhenTheFlagArrives() async {
        let switches = switches({ $0.killed = true }, flags: FakeFeatureFlags(["got_this": true]))
        let changed = expectation(description: "the screen redraws")
        withObservationTracking { _ = switches.showsHints(for: regular) } onChange: { changed.fulfill() }
        _ = await switches.loadFlagsIfNeeded()
        await fulfillment(of: [changed], timeout: 1)
    }
}

/// Answers with `answer`, or fails while it is nil.
final class FakeFeatureFlags: FeatureFlagSource, @unchecked Sendable {
    private let lock = NSLock()
    private var _answer: [String: Bool]?
    private var _fetches = 0

    init(_ answer: [String: Bool]? = [:]) { _answer = answer }

    var answer: [String: Bool]? {
        get { lock.withLock { _answer } }
        set { lock.withLock { _answer = newValue } }
    }
    var fetches: Int { lock.withLock { _fetches } }

    func fetch() async throws -> [String: Bool] {
        try lock.withLock {
            _fetches += 1
            guard let _answer else { throw URLError(.notConnectedToInternet) }
            return _answer
        }
    }
}
