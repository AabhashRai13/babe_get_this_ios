import XCTest
@testable import BabeGetThis

@MainActor
final class GotThisSettingsTests: XCTestCase {
    func testTheSwitchesShowAndChangeWhatMayShow() {
        let prefs = FakeGotThisPrefs()
        prefs.runningLowEnabled = false
        let dependencies = SettingsDependencies.forTests(prefs: prefs)
        let viewModel = SettingsViewModel(dependencies: dependencies, infoDictionary: [:])
        XCTAssertTrue(viewModel.hintsEnabled)
        XCTAssertFalse(viewModel.runningLowEnabled)

        viewModel.hintsEnabled = false
        viewModel.runningLowEnabled = true

        XCTAssertFalse(dependencies.gotThis.showsHints(for: nil))
        XCTAssertTrue(dependencies.gotThis.showsRunningLow(for: nil))
        XCTAssertFalse(prefs.hintsEnabled)
        XCTAssertTrue(prefs.runningLowEnabled)
    }

    func testTheSectionHoldsBothSwitchesAndClear() {
        let hosted = HostedView(SettingsView(dependencies: .forTests()).frame(height: 1_200))
        let labels = hosted.labels
        for text in ["Got This", "Bought-recently hints", "Running-low reminders", "Clear purchase history"] {
            XCTAssertTrue(labels.contains { $0.contains(text) }, "no \(text) in \(labels)")
        }
    }
}

extension SettingsDependencies {
    @MainActor
    static func forTests(consent: any TelemetryConsentStore = InMemoryTelemetryConsentStore(),
                         prefs: any GotThisPrefs = FakeGotThisPrefs(),
                         purchaseHistory: any PurchaseHistoryClearing = FakePurchaseHistory(),
                         notifications: any NotificationGate = FakeNotificationGate()) -> SettingsDependencies {
        SettingsDependencies(consent: consent, gotThis: GotThisSwitches(prefs: prefs, flags: FakeFeatureFlags()),
                             purchaseHistory: purchaseHistory, notifications: notifications)
    }
}
