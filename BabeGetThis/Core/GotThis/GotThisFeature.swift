import Foundation

/// Got This put together: the app's container hands it the app's own parts and passes on what it offers.
@MainActor
final class GotThisFeature {
    let switches: GotThisSwitches
    let notifications: any NotificationGate
    let purchaseHistory: any PurchaseHistoryClearing
    let hintTracker: HintTracker
    let runningLow: RunningLowScheduler
    let backfill: GotThisBackfill

    private let database: AppDatabase
    private let prefs: any GotThisPrefs
    private let analytics: any AnalyticsRepository
    private let repository: GotThisRepository

    /// `remote` is asked for only when a week has to be claimed, so building this opens no connection.
    init(database: AppDatabase, prefs: any GotThisPrefs, flags: any FeatureFlagSource,
         notifications: any NotificationGate, authState: AuthStateManager, analytics: any AnalyticsRepository,
         syncKicker: any SyncKicking, safeCall: SafeCall,
         remote: @escaping @Sendable () async -> (any GotThisRemote)?) {
        self.database = database
        self.prefs = prefs
        self.notifications = notifications
        self.analytics = analytics

        let switches = GotThisSwitches(prefs: prefs, flags: flags)
        let repository = GotThisRepository(
            database: database, prefs: prefs, syncKicker: syncKicker, safeCall: safeCall, now: Date.nowMillis)
        let runningLow = RunningLowScheduler(
            repository: repository, prefs: prefs, switches: switches, notifications: notifications, remote: remote,
            ownerId: { authState.dataOwnerId }, liveSessionUserId: { authState.liveSessionUserId },
            now: Date.nowMillis, zone: { .current })
        switches.onRunningLowChanged = { [weak runningLow] in
            Task { await runningLow?.refresh(.allowed) }
        }

        self.switches = switches
        self.repository = repository
        self.runningLow = runningLow
        purchaseHistory = OwnPurchaseHistory(
            repository: repository, ownerId: { authState.dataOwnerId }, onCleared: { await runningLow.historyCleared() })
        hintTracker = HintTracker(
            writer: database.writer, analytics: analytics, switches: switches, prefs: prefs, safeCall: safeCall,
            now: Date.nowMillis, zone: { .current })
        backfill = GotThisBackfill(database: database, prefs: prefs, now: Date.nowMillis)
    }

    func makeSync(remote: any GotThisRemote, syncPoints: any SyncPointStore) -> GotThisSync {
        GotThisSync(database: database, remote: remote, prefs: prefs, syncPoints: syncPoints, backfill: backfill,
                    now: Date.nowMillis)
    }

    func makeViewModel(forList listId: String, addItem: @escaping GotThisViewModel.AddItem) -> GotThisViewModel {
        GotThisViewModel(
            listId: listId, repository: repository, switches: switches, tracker: hintTracker, prefs: prefs,
            analytics: analytics, notifications: notifications,
            onHeadsUpAllowed: { [runningLow] in await runningLow.refresh(.allowed) },
            addItem: addItem, now: Date.nowMillis, zone: { .current })
    }
}
