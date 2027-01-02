import Foundation
@testable import BabeGetThis

/// The server's Got This functions, accepting everything unless told otherwise.
final class FakeGotThisRemote: GotThisRemote, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [String] = []
    private var _recorded: [[TickEventRow]] = []
    private var _uploaded: [[OwnPurchaseRow]] = []
    private var _clearedAt: [String] = []
    private var _fetchedSince: [String?] = []
    private var _claimedWeeks: [String] = []

    var calls: [String] { lock.withLock { _calls } }
    var recordedBatches: [[TickEventRow]] { lock.withLock { _recorded } }
    var uploadedBatches: [[OwnPurchaseRow]] { lock.withLock { _uploaded } }
    var clearedAt: [String] { lock.withLock { _clearedAt } }
    var fetchedSince: [String?] { lock.withLock { _fetchedSince } }
    var claimedWeeks: [String] { lock.withLock { _claimedWeeks } }

    // Set by a test before the call it shapes.
    var reply: @Sendable ([TickEventRow]) -> TickReply = { TickReply(accepted: $0.map(\.id), retry: [], rejected: []) }
    var clearReply: @Sendable (String) throws -> String = { $0 }
    var claimReply: @Sendable (String) throws -> Bool = { _ in true }
    var onRecordTicks: @Sendable () async throws -> Void = {}
    var onClear: @Sendable () async throws -> Void = {}
    var onFetch: @Sendable () async throws -> Void = {}
    var onUpload: @Sendable () async throws -> Void = {}
    var resetAt: String?
    var purchaseRows: [PurchaseRow] = []

    func recordTicks(_ events: [TickEventRow]) async throws -> TickReply {
        lock.withLock { _calls.append("recordTicks") }
        try await onRecordTicks()
        lock.withLock { _recorded.append(events) }
        return reply(events)
    }

    func uploadOwnPurchases(_ rows: [OwnPurchaseRow]) async throws {
        lock.withLock { _calls.append("uploadOwnPurchases") }
        try await onUpload()
        lock.withLock { _uploaded.append(rows) }
    }

    func clearHistory(clearedAt: String) async throws -> String {
        lock.withLock {
            _calls.append("clearHistory")
            _clearedAt.append(clearedAt)
        }
        try await onClear()
        return try clearReply(clearedAt)
    }

    func fetchResetAt() async throws -> String? { resetAt }

    func fetchPurchases(since: String?) async throws -> [PurchaseRow] {
        lock.withLock {
            _calls.append("fetchPurchases")
            _fetchedSince.append(since)
        }
        try await onFetch()
        return purchaseRows
    }

    func claimRunningLowWeek(_ isoWeek: String) async throws -> Bool {
        lock.withLock { _claimedWeeks.append(isoWeek) }
        return try claimReply(isoWeek)
    }
}

/// In memory, and switched on: most tests are about what happens once the flag has arrived.
final class FakeGotThisPrefs: GotThisPrefs, @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var resets: [String: Int64] = [:]
    private var clears: [String: Int64] = [:]
    private var weeks: [String: [RunningLowWeek]] = [:]

    var keyVersion = ItemKey.version
    var backfillDone = false
    var guestHoldoutNumber = 50
    var usualsHiddenUntil: Int64 = 0
    var lastUsualsShownDay = 0
    var hintsEnabled = true
    var runningLowEnabled = true
    var killed = false
    var holdoutOn = false

    func lastAppliedReset(_ accountId: String) -> Int64? { lock.withLock { resets[accountId] } }
    func setLastAppliedReset(_ accountId: String, _ millis: Int64) {
        lock.withLock { resets[accountId] = max(millis, resets[accountId] ?? .min) }
    }

    func pendingClear(_ accountId: String) -> Int64? { lock.withLock { clears[accountId] } }
    func setPendingClear(_ accountId: String, _ millis: Int64?) { lock.withLock { clears[accountId] = millis } }

    func runningLowWeeks(_ accountId: String) -> [RunningLowWeek] { lock.withLock { weeks[accountId] ?? [] } }
    func setRunningLowWeeks(_ accountId: String, _ new: [RunningLowWeek]) { lock.withLock { weeks[accountId] = new } }
}

final class FakeNotificationGate: NotificationGate, @unchecked Sendable {
    private let lock = NSLock()
    private var _answer = NotificationPermission.allowed
    private var _scheduled: RunningLowPlan?
    private var _requests = 0
    private var _grants = true
    private var _withdrawals = 0
    private var _removalsOfShown = 0
    private var _shown: RunningLowPlan?
    private var _holdsNext = false
    private var _held: CheckedContinuation<Void, Never>?

    var answer: NotificationPermission {
        get { lock.withLock { _answer } }
        set { lock.withLock { _answer = newValue } }
    }
    /// What the person says when asked.
    var grants: Bool {
        get { lock.withLock { _grants } }
        set { lock.withLock { _grants = newValue } }
    }
    var scheduled: RunningLowPlan? { lock.withLock { _scheduled } }
    var requests: Int { lock.withLock { _requests } }
    var withdrawals: Int { lock.withLock { _withdrawals } }
    var shown: RunningLowPlan? { lock.withLock { _shown } }
    var removalsOfShown: Int { lock.withLock { _removalsOfShown } }

    func permission() async -> NotificationPermission {
        if lock.withLock({ _holdsNext }) {
            await withCheckedContinuation { held in
                lock.withLock {
                    _holdsNext = false
                    _held = held
                }
            }
        }
        return answer
    }

    var isHolding: Bool { lock.withLock { _held != nil } }
    /// The next question about the permission waits until `release`.
    func holdNextPermission() { lock.withLock { _holdsNext = true } }
    func release() {
        let held = lock.withLock {
            defer { _held = nil }
            return _held
        }
        held?.resume()
    }

    func requestPermission() async -> Bool {
        lock.withLock {
            _requests += 1
            _answer = _grants ? .allowed : .refused
            return _grants
        }
    }

    func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async throws { lock.withLock { _scheduled = plan } }
    func cancelScheduled() async {
        lock.withLock {
            _scheduled = nil
            _withdrawals += 1
        }
    }
    func removeShown() async {
        lock.withLock {
            _shown = nil
            _removalsOfShown += 1
        }
    }

    /// Its evening has come.
    func fire() {
        lock.withLock {
            guard let _scheduled else { return }
            _shown = _scheduled
            self._scheduled = nil
        }
    }
}

extension GotThisSync {
    static func forTests(
        database: AppDatabase, remote: any GotThisRemote, prefs: any GotThisPrefs, syncPoints: any SyncPointStore,
        now: @escaping @Sendable () -> Int64 = { GotThisTestTime.now }
    ) -> GotThisSync {
        GotThisSync(
            database: database, remote: remote, prefs: prefs, syncPoints: syncPoints,
            backfill: GotThisBackfill(database: database, prefs: prefs, now: now), now: now)
    }
}
