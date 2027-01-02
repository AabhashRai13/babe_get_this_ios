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

    func testAGuestHasNoHistoryToClear() {
        XCTAssertFalse(SettingsViewModel(consent: consent, purchaseHistory: nil, infoDictionary: [:]).showsClearHistoryRow)
    }

    func testTheContainerOffersItOnlyToASignedInAccount() throws {
        func container(_ authState: AuthStateManager) throws -> AppContainer {
            AppContainer(config: .preview, authState: authState, database: try AppDatabase.inMemory(),
                         ownership: FakeListOwnershipStore())
        }
        XCTAssertNil(try container(authStateFor(nil)).purchaseHistory)
        XCTAssertNil(try container(authStateFor("u1", expired: true)).purchaseHistory)
        XCTAssertNotNil(try container(authStateFor("u1")).purchaseHistory)
    }

    func testTheResultIsShown() async {
        let history = FakePurchaseHistory()
        let viewModel = SettingsViewModel(consent: consent, purchaseHistory: history, infoDictionary: [:])

        await viewModel.clearPurchaseHistory()
        XCTAssertEqual(viewModel.clearHistoryMessage, "Purchase history cleared")

        history.result = .failure(.network())
        await viewModel.clearPurchaseHistory()
        XCTAssertEqual(viewModel.clearHistoryMessage, AppError.network().message)
        XCTAssertEqual(history.clears, 2)
    }

    func testTheRowAsksFirst() async throws {
        let history = FakePurchaseHistory()
        app = try await AppHost(hosting: NavigationStack { SettingsView(consent: consent, purchaseHistory: history) })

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

private final class FakePurchaseHistory: PurchaseHistoryClearing, @unchecked Sendable {
    var result: Result<Void, AppError> = .success(())
    private(set) var clears = 0

    func clearPurchaseHistory() async -> Result<Void, AppError> {
        clears += 1
        return result
    }
}
