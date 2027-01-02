/// The server's side of the purchase history. Every call is for the signed-in person.
protocol GotThisRemote: Sendable {
    /// At most `GotThisRules.pushBatchSize` events.
    func recordTicks(_ events: [TickEventRow]) async throws -> TickReply
    /// At most `GotThisRules.pushBatchSize` rows.
    func uploadOwnPurchases(_ rows: [OwnPurchaseRow]) async throws
    /// The reset the server now holds: a later one from another phone, or an earlier one when this
    /// phone's clock is ahead.
    func clearHistory(clearedAt: String) async throws -> String
    func fetchResetAt() async throws -> String?
    func fetchPurchases(since: String?) async throws -> [PurchaseRow]
    /// True for the first of the person's phones to ask for that week.
    func claimRunningLowWeek(_ isoWeek: String) async throws -> Bool
}
