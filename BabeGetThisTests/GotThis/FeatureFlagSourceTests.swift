import XCTest
@testable import BabeGetThis

final class FeatureFlagSourceTests: XCTestCase {
    override func setUp() { SharedListURLStub.reset() }
    override func tearDown() { SharedListURLStub.reset() }

    private var flags: SupabaseFeatureFlags {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SharedListURLStub.self]
        return SupabaseFeatureFlags(supabaseURL: URL(string: "https://example.test")!, anonKey: "public-key",
                                    session: URLSession(configuration: configuration))
    }

    /// The table lets the public key read it; a signed-in person's token is not sent along.
    func testFlagsAreReadWithThePublicKey() async throws {
        SharedListURLStub.enqueue(.init(json: #"[{"key":"got_this","enabled":true},{"key":"other","enabled":false}]"#))
        let found = try await flags.fetch()
        XCTAssertEqual(found, ["got_this": true, "other": false])
        let request = try XCTUnwrap(SharedListURLStub.requests.first)
        XCTAssertEqual(request.path, "/rest/v1/feature_flags")
        XCTAssertEqual(request.query("select"), ["key,enabled"])
        XCTAssertEqual(request.header("apikey"), "public-key")
        XCTAssertEqual(request.header("Authorization"), "Bearer public-key")
    }

    func testAServerErrorIsNotReadAsEverythingOff() async {
        SharedListURLStub.enqueue(.init(status: 503, json: "[]"))
        do {
            _ = try await flags.fetch()
            XCTFail("expected a failure")
        } catch {}
    }
}
