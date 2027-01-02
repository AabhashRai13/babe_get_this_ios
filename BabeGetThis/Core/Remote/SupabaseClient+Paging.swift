import Supabase

extension SupabaseClient {
    /// Every row the filter leaves, oldest change first, a page at a time.
    func fetchAllPaged<Row: Decodable & Sendable>(
        _ table: String,
        cursorOf: (Row) -> SharedListPageCursor,
        where filter: (PostgrestFilterBuilder) -> PostgrestFilterBuilder
    ) async throws -> [Row] {
        try await SharedListPaging.fetchAll(cursorOf: cursorOf) { cursor in
            var query = filter(try await withLiveSession.from(table).select())
            if let cursor { query = query.or(SharedListPaging.afterFilter(cursor)) }
            return try await query
                .order("updated_at", ascending: true)
                .order("id", ascending: true)
                .limit(SharedListPaging.pageSize)
                .execute()
                .value
        }
    }
}
