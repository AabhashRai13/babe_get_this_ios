import Foundation
import Supabase

/// What the server keeps of the items this account ticked off (migration 006). iOS v1 shows none of it,
/// but everyone may delete theirs.
protocol PurchaseHistoryClearing: Sendable {
    func clearPurchaseHistory() async -> Result<Void, AppError>
}

protocol PurchaseHistoryRemote: Sendable {
    func clearPurchaseHistory() async throws
}

struct SupabasePurchaseHistoryRemote: PurchaseHistoryRemote {
    let client: SupabaseClient

    /// The server takes the earlier of this time and its own, so "infinity" means "until now" whatever
    /// this phone's clock says.
    func clearPurchaseHistory() async throws {
        try await client.withLiveSession
            .rpc("clear_purchase_history", params: ["p_cleared_at": "infinity"])
            .execute()
    }
}

struct PurchaseHistoryRepository: PurchaseHistoryClearing {
    let remote: any PurchaseHistoryRemote
    /// Ticks still waiting here would otherwise become purchases right after the clear.
    let pushPendingTicks: @Sendable () async -> Void
    let safeCall: SafeCall

    func clearPurchaseHistory() async -> Result<Void, AppError> {
        await pushPendingTicks()
        do {
            return try await safeCall(onClientError: { _ in .unknown() }) {
                try await remote.clearPurchaseHistory()
            }
        } catch {
            return .failure(.unknown())
        }
    }
}
