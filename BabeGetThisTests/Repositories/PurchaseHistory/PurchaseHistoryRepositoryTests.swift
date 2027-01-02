import XCTest
@testable import BabeGetThis

final class PurchaseHistoryRepositoryTests: XCTestCase {
    private let log = ProfileCallLog()

    private func repository(error: (any Error)? = nil) -> PurchaseHistoryRepository {
        PurchaseHistoryRepository(
            remote: LoggingPurchaseHistoryRemote(log: log, error: error),
            pushPendingTicks: { [log] in log.record("push") },
            safeCall: SafeCall(reporter: SilentAppErrorReporter()))
    }

    // A tick still queued here would become a purchase right after the clear.
    func testQueuedTicksGoUpBeforeTheHistoryIsCleared() async throws {
        try await repository().clearPurchaseHistory().get()

        XCTAssertEqual(log.calls, ["push", "clear"])
    }

    func testAFailureIsReported() async {
        let result = await repository(error: URLError(.notConnectedToInternet)).clearPurchaseHistory()

        XCTAssertEqual(result.failureForTest, .network())
    }
}

private struct LoggingPurchaseHistoryRemote: PurchaseHistoryRemote {
    let log: ProfileCallLog
    let error: (any Error)?

    func clearPurchaseHistory() async throws {
        log.record("clear")
        if let error { throw error }
    }
}
