import XCTest
@testable import BabeGetThis

/// Asking for the notification permission, and what Settings says once it was refused.
@MainActor
final class WeeklyHeadsUpTests: XCTestCase {
    private let gate = FakeNotificationGate()
    private let prefs = FakeGotThisPrefs()
    private var replans = 0

    private func makeModel() throws -> GotThisViewModel {
        let database = try AppDatabase.inMemory()
        let safeCall = SafeCall(reporter: SilentAppErrorReporter())
        let switches = GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags())
        let analytics = RecordingAnalytics()
        let now: @Sendable () -> Int64 = { GotThisTestTime.now }
        return GotThisViewModel(
            listId: "L1",
            repository: GotThisRepository(database: database, prefs: prefs, syncKicker: CountingSyncKicker(),
                                          safeCall: safeCall, now: now),
            switches: switches,
            tracker: HintTracker(writer: database.writer, analytics: analytics, switches: switches, prefs: prefs,
                                 safeCall: safeCall, now: now, zone: { GotThisTestTime.utc }),
            prefs: prefs, analytics: analytics, notifications: gate,
            onHeadsUpAllowed: { [weak self] in self?.replans += 1 }, addItem: { _ in true }, now: now,
            zone: { GotThisTestTime.utc })
    }

    func testTheOfferIsThereOnlyUntilItIsAnswered() async throws {
        for grants in [true, false] {
            gate.answer = .notAsked
            gate.grants = grants
            replans = 0
            let model = try makeModel()
            await model.resumed()
            XCTAssertTrue(model.offersWeeklyHeadsUp)
            await model.askForWeeklyHeadsUp()
            XCTAssertFalse(model.offersWeeklyHeadsUp)
            XCTAssertEqual(replans, grants ? 1 : 0)
        }
        XCTAssertEqual(gate.requests, 2)
    }

    func testAnAnswerGivenInSystemSettingsIsNoticedOnReturn() async throws {
        gate.answer = .notAsked
        let model = try makeModel()
        await model.resumed()
        XCTAssertTrue(model.offersWeeklyHeadsUp)
        gate.answer = .refused
        await model.resumed()
        XCTAssertFalse(model.offersWeeklyHeadsUp)
    }

    // MARK: - Settings

    private func settings() -> SettingsViewModel {
        SettingsViewModel(dependencies: .forTests(prefs: prefs, notifications: gate), infoDictionary: [:])
    }

    func testSettingsSaysNotificationsAreOffAndLeavesTheSwitchOn() async {
        gate.answer = .refused
        let viewModel = settings()
        await viewModel.refreshNotificationPermission()
        XCTAssertTrue(viewModel.showsNotificationsBlocked)
        XCTAssertTrue(viewModel.runningLowEnabled, "the suggestions work without notifications")
        viewModel.runningLowEnabled = false
        XCTAssertFalse(viewModel.showsNotificationsBlocked)
    }

    func testSettingsSaysNothingWhileNotificationsAreAllowedOrNotAskedFor() async {
        for permission in [NotificationPermission.allowed, .notAsked] {
            gate.answer = permission
            let viewModel = settings()
            await viewModel.refreshNotificationPermission()
            XCTAssertFalse(viewModel.showsNotificationsBlocked)
        }
    }
}
