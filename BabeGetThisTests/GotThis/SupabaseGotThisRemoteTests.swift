import XCTest
@testable import BabeGetThis

final class SupabaseGotThisRemoteTests: XCTestCase {
    private var remote: SupabaseGotThisRemote!

    override func setUp() async throws {
        SharedListURLStub.reset()
        remote = try await makeRemote()
    }

    override func tearDown() async throws { SharedListURLStub.reset() }

    private func makeRemote(expiredToken: Bool = false) async throws -> SupabaseGotThisRemote {
        let client = SharedListURLStub.makeClient()
        try await SharedListURLStub.signIn(client, expired: expiredToken)
        return SupabaseGotThisRemote(client: client)
    }

    private func onlyRequest() throws -> SharedListURLStub.Captured {
        XCTAssertEqual(SharedListURLStub.requests.count, 1)
        return try XCTUnwrap(SharedListURLStub.requests.first)
    }

    private func body(_ request: SharedListURLStub.Captured) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    /// The server rejects an event with a key missing, so nulls are sent too.
    func testRecordTicksSendsAllSevenKeysAndReadsTheVerdicts() async throws {
        SharedListURLStub.enqueue(.init(json: #"{"accepted":["a"],"retry":["b"],"rejected":["c"]}"#))
        let reply = try await remote.recordTicks([TickEventRow(
            id: "a", itemId: "i", listId: "l", tickedAt: "2026-11-01T12:00:00Z", name: "Milk", categoryId: nil, undoneAt: nil)])
        XCTAssertEqual(reply, TickReply(accepted: ["a"], retry: ["b"], rejected: ["c"]))
        let request = try onlyRequest()
        XCTAssertEqual(request.path, "/rest/v1/rpc/record_ticks")
        let event = try XCTUnwrap((body(request)["p_events"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(event.keys), ["id", "item_id", "list_id", "ticked_at", "name", "category_id", "undone_at"])
        XCTAssertTrue(event["undone_at"] is NSNull)
        XCTAssertTrue(event["category_id"] is NSNull)
    }

    func testUploadOwnPurchases() async throws {
        SharedListURLStub.enqueue(.init(status: 204, json: ""))
        try await remote.uploadOwnPurchases([OwnPurchaseRow(
            tickId: "t", sourceItemId: "i", name: "Milk", categoryId: nil, boughtAt: "2026-11-01T12:00:00Z")])
        let request = try onlyRequest()
        XCTAssertEqual(request.path, "/rest/v1/rpc/upload_own_purchases")
        let row = try XCTUnwrap((body(request)["p_rows"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(row.keys), ["tick_id", "source_item_id", "name", "category_id", "bought_at"])
    }

    func testClearHistoryReturnsTheResetTheServerKept() async throws {
        SharedListURLStub.enqueue(.init(json: #""2026-11-01T12:00:00+00:00""#))
        let reset = try await remote.clearHistory(clearedAt: "2026-11-01T12:00:00Z")
        XCTAssertEqual(reset, "2026-11-01T12:00:00+00:00")
        let request = try onlyRequest()
        XCTAssertEqual(request.path, "/rest/v1/rpc/clear_purchase_history")
        XCTAssertEqual(try body(request)["p_cleared_at"] as? String, "2026-11-01T12:00:00Z")
    }

    func testClaimRunningLowWeek() async throws {
        SharedListURLStub.enqueue(.init(json: "false"))
        let won = try await remote.claimRunningLowWeek("2026-W46")
        XCTAssertFalse(won)
        let request = try onlyRequest()
        XCTAssertEqual(request.path, "/rest/v1/rpc/claim_running_low_week")
        XCTAssertEqual(try body(request)["p_week"] as? String, "2026-W46")
    }

    func testTheResetIsNilUntilThePersonHasCleared() async throws {
        SharedListURLStub.enqueue(.init(json: "[]"))
        SharedListURLStub.enqueue(.init(json: #"[{"user_id":"u","reset_at":"2026-11-01T12:00:00+00:00"}]"#))
        let before = try await remote.fetchResetAt()
        let after = try await remote.fetchResetAt()
        XCTAssertNil(before)
        XCTAssertEqual(after, "2026-11-01T12:00:00+00:00")
        XCTAssertEqual(SharedListURLStub.requests.first?.path, "/rest/v1/purchase_history_resets")
    }

    func testPurchasesAreReadFromThePointOnOldestFirst() async throws {
        SharedListURLStub.enqueue(.init(json: """
        [{"id":"p","user_id":"u","tick_id":"t","source_item_id":"i","name":"Milk","category_id":null,\
        "bought_at":"2026-11-01T12:00:00+00:00","updated_at":"2026-11-01T12:00:01+00:00","deleted_at":null}]
        """))
        let rows = try await remote.fetchPurchases(since: "2026-11-01T09:00:00Z")
        XCTAssertEqual(rows, [PurchaseRow(
            id: "p", tickId: "t", sourceItemId: "i", name: "Milk", categoryId: nil,
            boughtAt: "2026-11-01T12:00:00+00:00", updatedAt: "2026-11-01T12:00:01+00:00", deletedAt: nil)])
        let request = try onlyRequest()
        XCTAssertEqual(request.path, "/rest/v1/purchases")
        XCTAssertEqual(request.query("updated_at"), ["gte.2026-11-01T09:00:00Z"])
        XCTAssertEqual(request.query("order"), ["updated_at.asc.nullslast,id.asc.nullslast"])
    }

    func testWithoutALiveSessionNothingReachesTheServer() async throws {
        let remote = try await makeRemote(expiredToken: true)
        for _ in 0..<10 { SharedListURLStub.enqueue(.init(status: 429, json: #"{"message":"rate limited"}"#)) }
        do {
            _ = try await remote.claimRunningLowWeek("2026-W46")
            XCTFail("expected a failure")
        } catch {}
        XCTAssertFalse(SharedListURLStub.requests.contains { $0.path.hasPrefix("/rest/") })
    }
}
