import Supabase

extension SupabaseClient {
    /// This client with a session that is good right now, refreshed if its token had expired. Throws
    /// when there is none or the refresh fails.
    ///
    /// Every call that is only right for the signed-in user starts here: supabase-swift (2.55.6) ignores a
    /// failed refresh and sends the public key instead, and the server then answers a stranger with
    /// "nothing here" or, for a deletion, with success.
    var withLiveSession: SupabaseClient {
        get async throws {
            _ = try await auth.session
            return self
        }
    }
}
