import SwiftUI
import XCTest
@testable import BabeGetThis

@MainActor
final class ClearPurchaseHistoryTests: XCTestCase {
    private var app: AppHost!
    private let consent = InMemoryTelemetryConsentStore()

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    /// Offline too: the phone forgets at once, and the server hears of it with the next sync.
    func testClearingDeletesWhatThisPersonBoughtWhoeverTheyAre() async throws {
        for (signedInAs, left) in [(nil, ["p1"]), ("u1", ["g"])] as [(String?, [String])] {
            let database = try AppDatabase.inMemory()
            let prefs = FakeGotThisPrefs()
            let container = AppContainer(config: .preview, authState: authStateFor(signedInAs), database: database,
                                         ownership: FakeListOwnershipStore(), gotThisPrefs: prefs)
            try await database.insert([TestData.purchase("p1"), TestData.purchase("g", accountId: nil)])

            let result = await container.gotThis.purchaseHistory.clearPurchaseHistory()

            if case .failure(let error) = result { XCTFail("\(error)") }
            let purchases = try await database.all(PurchaseRecord.self)
            XCTAssertEqual(purchases.map(\.id), left)
            XCTAssertEqual(prefs.pendingClear("u1") != nil, signedInAs != nil)
        }
    }

    func testTheResultIsShown() async {
        let history = FakePurchaseHistory()
        let viewModel = SettingsViewModel(dependencies: .forTests(consent: consent, purchaseHistory: history), infoDictionary: [:])

        await viewModel.clearPurchaseHistory()
        XCTAssertEqual(viewModel.clearHistoryMessage, "Purchase history cleared")

        history.result = .failure(.network())
        await viewModel.clearPurchaseHistory()
        XCTAssertEqual(viewModel.clearHistoryMessage, AppError.network().message)
        XCTAssertEqual(history.clears, 2)
    }

    func testTheRowAsksFirst() async throws {
        let history = FakePurchaseHistory()
        app = try await AppHost(hosting: NavigationStack { SettingsView(dependencies: .forTests(consent: consent, purchaseHistory: history)) })

        let row = "\(String(localized: .settingsClearHistoryTitle)), \(String(localized: .settingsClearHistorySubtitle))"
        try await app.tap(row)
        await app.waitUntil("never asked") { app.presentedSheet is UIAlertController }

        XCTAssertEqual(history.clears, 0)
        XCTAssertEqual((app.presentedSheet as? UIAlertController)?.actions.map(\.title), ["Clear", "Cancel"])
    }

    func testThePrivacyManifestDeclaresIt() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try XCTUnwrap(NSDictionary(contentsOf: url))
        let types = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertTrue(types.contains { $0["NSPrivacyCollectedDataType"] as? String == "NSPrivacyCollectedDataTypePurchaseHistory" })
    }
}

final class FakePurchaseHistory: PurchaseHistoryClearing, @unchecked Sendable {
    var result: Result<Void, AppError> = .success(())
    private(set) var clears = 0

    func clearPurchaseHistory() async -> Result<Void, AppError> {
        clears += 1
        return result
    }
}
