import XCTest
@testable import BabeGetThis

/// Port of Android `SharedPrefsGotThisPrefsTest`.
final class GotThisPrefsTests: XCTestCase {
    private let suite = "got-this-prefs-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var prefs = UserDefaultsGotThisPrefs(defaults: defaults)
    private var nextLaunch: UserDefaultsGotThisPrefs { UserDefaultsGotThisPrefs(defaults: defaults) }

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testUntilTheFlagsLoadTheFeatureIsOffAndTheHoldoutApplies() {
        XCTAssertTrue(prefs.killed)
        XCTAssertTrue(prefs.holdoutOn)
    }

    func testBothSwitchesStartOn() {
        XCTAssertTrue(prefs.hintsEnabled)
        XCTAssertTrue(prefs.runningLowEnabled)
    }

    func testEverythingElseStartsEmpty() {
        XCTAssertEqual(prefs.keyVersion, 0)
        XCTAssertFalse(prefs.backfillDone)
        XCTAssertNil(prefs.lastAppliedReset("a"))
        XCTAssertNil(prefs.pendingClear("a"))
        XCTAssertEqual(prefs.usualsHiddenUntil, 0)
        XCTAssertEqual(prefs.lastUsualsShownDay, 0)
        XCTAssertEqual(prefs.runningLowWeeks("a"), [])
    }

    func testValuesAreThereOnTheNextLaunch() {
        prefs.keyVersion = 2
        prefs.backfillDone = true
        prefs.usualsHiddenUntil = 5
        prefs.lastUsualsShownDay = 20_000
        prefs.hintsEnabled = false
        prefs.runningLowEnabled = false
        prefs.killed = false
        prefs.holdoutOn = false
        let weeks = [RunningLowWeek(isoWeek: "2026-W45", isOurs: true, firesAt: 7), RunningLowWeek(isoWeek: "2026-W46", isOurs: false)]
        prefs.setRunningLowWeeks("a", weeks)

        XCTAssertEqual(nextLaunch.keyVersion, 2)
        XCTAssertTrue(nextLaunch.backfillDone)
        XCTAssertEqual(nextLaunch.usualsHiddenUntil, 5)
        XCTAssertEqual(nextLaunch.lastUsualsShownDay, 20_000)
        XCTAssertFalse(nextLaunch.hintsEnabled)
        XCTAssertFalse(nextLaunch.runningLowEnabled)
        XCTAssertFalse(nextLaunch.killed)
        XCTAssertFalse(nextLaunch.holdoutOn)
        XCTAssertEqual(nextLaunch.runningLowWeeks("a"), weeks)
        XCTAssertEqual(nextLaunch.runningLowWeeks("b"), [])
    }

    func testTheGuestsHoldoutNumberIsDrawnOnce() {
        let drawn = prefs.guestHoldoutNumber
        XCTAssertTrue((0...99).contains(drawn))
        for _ in 0..<20 { XCTAssertEqual(nextLaunch.guestHoldoutNumber, drawn) }
    }

    func testTheAppliedResetNeverMovesBack() {
        prefs.setLastAppliedReset("a", 100)
        prefs.setLastAppliedReset("a", 50)
        XCTAssertEqual(prefs.lastAppliedReset("a"), 100)
        prefs.setLastAppliedReset("a", 200)
        XCTAssertEqual(prefs.lastAppliedReset("a"), 200)
    }

    func testAccountsDoNotShareValues() {
        prefs.setLastAppliedReset("a", 1)
        prefs.setPendingClear("a", 2)
        prefs.setLastAppliedReset("b", 3)
        XCTAssertEqual(prefs.lastAppliedReset("a"), 1)
        XCTAssertEqual(prefs.pendingClear("a"), 2)
        XCTAssertNil(prefs.pendingClear("b"))
        prefs.setPendingClear("a", nil)
        XCTAssertNil(prefs.pendingClear("a"))
    }

    func testTheWatermarkIsTheLaterOfResetAndPendingClear() {
        XCTAssertNil(prefs.watermark("a"))
        prefs.setLastAppliedReset("a", 10)
        XCTAssertEqual(prefs.watermark("a"), 10)
        prefs.setPendingClear("a", 20)
        XCTAssertEqual(prefs.watermark("a"), 20)
        prefs.setPendingClear("a", 5)
        XCTAssertEqual(prefs.watermark("a"), 10)
    }
}
