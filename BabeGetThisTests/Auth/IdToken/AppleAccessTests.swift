import XCTest
@testable import BabeGetThis

@MainActor
final class AppleAccessTests: XCTestCase {
    private let remote = FakeAppleAccessRemote()
    private let sheet = FakeAppleSheet()

    private var access: AppleAccess { AppleAccess(accountId: "user-1", remote: remote, reauthorizer: sheet) }

    func testAFreshCodeFromAppleIsSentToTheServer() async {
        let goOn = await access.disconnect()

        XCTAssertTrue(goOn)
        XCTAssertEqual(remote.revokedCodes, ["code-1"])
    }

    func testClosingApplesSheetStopsTheDeletion() async {
        sheet.result = .cancelled

        let goOn = await access.disconnect()

        XCTAssertFalse(goOn)
        XCTAssertEqual(remote.revokedCodes, [])
    }

    func testNothingElseStopsTheDeletion() async {
        sheet.result = .failed
        let afterAFailure = await access.disconnect()
        sheet.result = .authorized(code: "code-1")
        remote.fails = true
        let afterARefusal = await access.disconnect()

        XCTAssertTrue(afterAFailure)
        XCTAssertTrue(afterARefusal)
    }

    func testAppleIsNotAskedWithoutTheServerFunctionOrAnAppleSignIn() async {
        remote.ready = false
        let withoutTheFunction = await access.disconnect()
        remote.ready = true
        remote.usesApple = false
        let withoutApple = await access.disconnect()

        XCTAssertTrue(withoutTheFunction)
        XCTAssertTrue(withoutApple)
        XCTAssertEqual(sheet.asked, 0)
    }
}

private final class FakeAppleAccessRemote: AppleAccessRemote, @unchecked Sendable {
    var usesApple = true
    var ready = true
    var fails = false
    private(set) var revokedCodes: [String] = []

    func isSignedInWithApple(accountId: String) -> Bool { usesApple && accountId == "user-1" }
    func isReady() async -> Bool { ready }

    func revoke(authorizationCode: String) async throws {
        revokedCodes.append(authorizationCode)
        if fails { throw URLError(.badServerResponse) }
    }
}

@MainActor
private final class FakeAppleSheet: AppleReauthorizing {
    var result = AppleReauthorization.authorized(code: "code-1")
    private(set) var asked = 0

    func reauthorize() async -> AppleReauthorization {
        asked += 1
        return result
    }
}
