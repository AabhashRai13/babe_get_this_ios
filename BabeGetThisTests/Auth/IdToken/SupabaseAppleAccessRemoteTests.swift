import Supabase
import XCTest
@testable import BabeGetThis

final class SupabaseAppleAccessRemoteTests: XCTestCase {
    private var client: SupabaseClient!
    private var remote: SupabaseAppleAccessRemote { SupabaseAppleAccessRemote(client: client) }

    override func setUp() async throws {
        SharedListURLStub.reset()
        client = SharedListURLStub.makeClient()
    }

    override func tearDown() async throws { SharedListURLStub.reset() }

    func testTheCodeGoesToTheFunctionWithTheUsersToken() async throws {
        try await SharedListURLStub.signIn(client)
        SharedListURLStub.enqueue(.init(status: 204, json: ""))

        try await remote.revoke(authorizationCode: "code-1")

        let request = try XCTUnwrap(SharedListURLStub.requests.first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/functions/v1/revoke-apple-access")
        XCTAssertEqual(request.header("Authorization"), "Bearer \(SharedListURLStub.userToken)")
        XCTAssertEqual(request.bodyString, #"{"authorization_code":"code-1"}"#)
    }

    func testAFunctionThatIsMissingOrNotSetUpIsNotReady() async throws {
        try await SharedListURLStub.signIn(client)
        for status in [404, 503] {
            SharedListURLStub.enqueue(.init(status: status, json: ""))
            let ready = await remote.isReady()
            XCTAssertFalse(ready, "\(status)")
        }

        SharedListURLStub.enqueue(.init(status: 204, json: ""))
        let ready = await remote.isReady()
        XCTAssertTrue(ready)
        XCTAssertEqual(SharedListURLStub.requests.last?.method, "GET")
    }

    func testOnlyAnAppleIdentityOfThisAccountCounts() async throws {
        XCTAssertFalse(remote.isSignedInWithApple(accountId: SharedListURLStub.userId))
        try await SharedListURLStub.signIn(client, provider: "google")
        XCTAssertFalse(remote.isSignedInWithApple(accountId: SharedListURLStub.userId))
        try await SharedListURLStub.signIn(client, provider: "apple")
        XCTAssertTrue(remote.isSignedInWithApple(accountId: SharedListURLStub.userId))
        XCTAssertFalse(remote.isSignedInWithApple(accountId: "someone-else"))
    }
}
