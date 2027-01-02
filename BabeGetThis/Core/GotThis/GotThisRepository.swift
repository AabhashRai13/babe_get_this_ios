import GRDB

struct ListedItem: Equatable, Sendable {
    let id: String
    let name: String
}

/// What hints and suggestions are judged from, as it was at one moment.
struct HistorySnapshot: Equatable, Sendable {
    /// Nil for a guest.
    var ownerId: String?
    /// The open list's items still to be bought.
    var unticked: [ListedItem] = []
    /// The same for all of the owner's lists, names only.
    var uncheckedNames: [String] = []
    var purchases: [HistoryPurchase] = []
    var mutes: [ItemMuteRecord] = []

    func mutedKeys(at now: Int64) -> Set<String> {
        Set(mutes.filter { ($0.mutedUntil ?? 0) > now }.map(\.itemKey))
    }
}

/// Reads and clears the purchase history on the phone.
struct GotThisRepository: Sendable {
    private let writer: any DatabaseWriter
    private let prefs: any GotThisPrefs
    private let syncKicker: any SyncKicking
    private let safeCall: SafeCall
    private let now: @Sendable () -> Int64

    init(database: AppDatabase, prefs: any GotThisPrefs, syncKicker: any SyncKicking, safeCall: SafeCall,
         now: @escaping @Sendable () -> Int64) {
        writer = database.writer
        self.prefs = prefs
        self.syncKicker = syncKicker
        self.safeCall = safeCall
        self.now = now
    }

    /// The current snapshot for a list, then a new one after every change that matters to it. A list
    /// that is gone has an empty one.
    func snapshots(forList listId: String) -> AsyncThrowingStream<HistorySnapshot, any Error> {
        let values = ValueObservation
            .tracking { db in try Self.snapshot(db, listId: listId) }
            .removeDuplicates()
            .values(in: writer)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await snapshot in values { continuation.yield(snapshot) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func snapshot(ownerId: String?) async throws -> HistorySnapshot {
        try await writer.read { db in try Self.snapshot(db, ownerId: ownerId) }
    }

    private static func snapshot(_ db: Database, listId: String) throws -> HistorySnapshot {
        guard let list = try ShoppingListRecord.fetchOne(db, key: listId) else { return HistorySnapshot() }
        var snapshot = try snapshot(db, ownerId: list.accountId)
        snapshot.unticked = try ShoppingItemDao.untickedItems(db, listId: listId)
        return snapshot
    }

    private static func snapshot(_ db: Database, ownerId: String?) throws -> HistorySnapshot {
        HistorySnapshot(
            ownerId: ownerId,
            uncheckedNames: try ShoppingItemDao.uncheckedNames(db, accountId: ownerId),
            purchases: try PurchaseDao.live(db, accountId: ownerId).map(HistoryPurchase.init),
            mutes: try GotThisStateDao.mutes(db, accountId: ownerId ?? GotThisIds.guestStateId))
    }

    // MARK: - Clearing

    /// Gone from this phone at once; the server hears of an account's clear with the next push.
    func clearPurchaseHistory(ownerId: String?) async -> Result<Void, AppError> {
        let pressedAt = now()
        // First, so a pull running at the same time already leaves the old rows out.
        if let ownerId { prefs.setPendingClear(ownerId, pressedAt) }
        let result = try? await safeCall {
            try await writer.write { db in
                try PurchaseDao.delete(db, accountId: ownerId, boughtUpTo: pressedAt)
                try GotThisStateDao.clear(db, accountId: ownerId ?? GotThisIds.guestStateId)
            }
        }
        if ownerId != nil { syncKicker.pushSoon() }
        return result ?? .failure(.unknown())
    }
}

/// The Settings row's view of it: clears for whoever's data is on the phone.
protocol PurchaseHistoryClearing: Sendable {
    func clearPurchaseHistory() async -> Result<Void, AppError>
}

struct OwnPurchaseHistory: PurchaseHistoryClearing {
    let repository: GotThisRepository
    let ownerId: @Sendable () -> String?
    let onCleared: @Sendable () async -> Void

    func clearPurchaseHistory() async -> Result<Void, AppError> {
        let result = await repository.clearPurchaseHistory(ownerId: ownerId())
        await onCleared()
        return result
    }
}
