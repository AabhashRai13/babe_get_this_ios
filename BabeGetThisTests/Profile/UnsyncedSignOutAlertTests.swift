import XCTest
@testable import BabeGetThis

/// Signing out first tries to save. The user can close the profile sheet meanwhile, and the question whether
/// to lose the unsaved changes must still reach them (PROF-02).
@MainActor
final class UnsyncedSignOutAlertTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTheQuestionShowsWithoutTheProfileSheet() async throws {
        let container = AppContainer(config: .preview, authState: authStateFor("u1"),
                                     database: try AppDatabase.inMemory(), forcedScreen: .lists,
                                     ownership: FakeListOwnershipStore())
        try await container.database.lists.insertList(TestData.listEntity(id: "l1").with {
            $0.accountId = "u1"
            $0.pendingSync = true
        })
        app = try await AppHost(container)

        container.profile.logout()

        await app.waitUntil("never asked") { app.presentedSheet is UIAlertController }
        XCTAssertEqual((app.presentedSheet as? UIAlertController)?.title, ProfileCopy.unsyncedTitle)
    }
}
