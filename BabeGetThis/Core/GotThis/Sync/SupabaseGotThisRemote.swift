import Supabase

struct SupabaseGotThisRemote: GotThisRemote {
    let client: SupabaseClient

    func recordTicks(_ events: [TickEventRow]) async throws -> TickReply {
        try await client.withLiveSession.rpc("record_ticks", params: ["p_events": events]).execute().value
    }

    func uploadOwnPurchases(_ rows: [OwnPurchaseRow]) async throws {
        try await client.withLiveSession.rpc("upload_own_purchases", params: ["p_rows": rows]).execute()
    }

    func clearHistory(clearedAt: String) async throws -> String {
        try await client.withLiveSession.rpc("clear_purchase_history", params: ["p_cleared_at": clearedAt])
            .execute().value
    }

    func fetchResetAt() async throws -> String? {
        let resets: [ResetRow] = try await client.withLiveSession.from("purchase_history_resets").select().execute().value
        return resets.first?.resetAt
    }

    func fetchPurchases(since: String?) async throws -> [PurchaseRow] {
        try await client.fetchAllPaged(
            "purchases", cursorOf: { SharedListPageCursor(updatedAt: $0.updatedAt, id: $0.id) },
            where: { query in
                guard let since else { return query }
                return query.gte("updated_at", value: since)
            })
    }

    func claimRunningLowWeek(_ isoWeek: String) async throws -> Bool {
        try await client.withLiveSession.rpc("claim_running_low_week", params: ["p_week": isoWeek]).execute().value
    }

    private struct ResetRow: Decodable {
        let resetAt: String

        enum CodingKeys: String, CodingKey { case resetAt = "reset_at" }
    }
}
