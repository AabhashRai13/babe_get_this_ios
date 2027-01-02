import Foundation

/// Keeps the one running-low notification in step with the history. iOS gives an app no dependable
/// time to decide at 18:00, so the decision is made ahead and made again whenever it may have changed.
actor RunningLowScheduler {
    enum Claiming: Sendable {
        /// May ask the server for a week.
        case allowed
        /// For when the app is about to be suspended.
        case onlyWeeksAlreadyWon
    }

    private enum WeekAnswer {
        case ours, taken, unknown
    }

    private let repository: GotThisRepository
    private let prefs: any GotThisPrefs
    private let switches: GotThisSwitches
    private let notifications: any NotificationGate
    private let remote: @Sendable () async -> (any GotThisRemote)?
    private let ownerId: @Sendable () -> String?
    private let liveSessionUserId: @Sendable () -> String?
    private let now: @Sendable () -> Int64
    private let zone: @Sendable () -> TimeZone
    private var lastRefresh: Task<Void, Never>?

    init(repository: GotThisRepository, prefs: any GotThisPrefs, switches: GotThisSwitches,
         notifications: any NotificationGate, remote: @escaping @Sendable () async -> (any GotThisRemote)?,
         ownerId: @escaping @Sendable () -> String?, liveSessionUserId: @escaping @Sendable () -> String?,
         now: @escaping @Sendable () -> Int64, zone: @escaping @Sendable () -> TimeZone) {
        self.repository = repository
        self.prefs = prefs
        self.switches = switches
        self.notifications = notifications
        self.remote = remote
        self.ownerId = ownerId
        self.liveSessionUserId = liveSessionUserId
        self.now = now
        self.zone = zone
    }

    /// One after another: two at once could each claim a week and leave the older plan scheduled.
    func refresh(_ claiming: Claiming) async {
        let previous = lastRefresh
        let refresh = Task {
            await previous?.value
            await plan(claiming)
        }
        lastRefresh = refresh
        await refresh.value
    }

    private func plan(_ claiming: Claiming) async {
        let (owner, now, zone) = (ownerId(), now(), zone())
        var weeks = RunningLowWeeks(prefs: prefs, accountId: owner ?? GotThisIds.guestStateId, now: now, zone: zone)
        weeks.forgetPlannedNotification()

        if await switches.showsRunningLow(for: owner), await notifications.permission() == .allowed,
           let snapshot = try? await repository.snapshot(ownerId: owner) {
            for plan in RunningLowPlanner.plans(from: snapshot, now: now, in: zone) {
                switch await answer(for: plan.isoWeek, owner: owner, in: &weeks, claiming) {
                case .ours:
                    guard (try? await notifications.schedule(plan, in: zone)) != nil else { break }
                    return weeks.planned(plan)
                case .taken: continue
                case .unknown: break
                }
                break
            }
        }
        await notifications.cancelScheduled()
    }

    /// A week belongs to the first of the person's phones to claim it, so they are told once. In doubt
    /// this phone stays silent.
    private func answer(for isoWeek: String, owner: String?, in weeks: inout RunningLowWeeks,
                        _ claiming: Claiming) async -> WeekAnswer {
        if let isFree = weeks.isFree(isoWeek) { return isFree ? .ours : .taken }
        guard let owner else {
            weeks.settle(isoWeek, isOurs: true)
            return .ours
        }
        guard claiming == .allowed, liveSessionUserId() == owner,
              let isOurs = try? await remote()?.claimRunningLowWeek(isoWeek)
        else { return .unknown }
        weeks.settle(isoWeek, isOurs: isOurs)
        return isOurs ? .ours : .taken
    }
}

/// The weeks this phone won or lost, saved after every change.
private struct RunningLowWeeks {
    private let prefs: any GotThisPrefs
    private let accountId: String
    private let now: Int64
    private var weeks: [RunningLowWeek] {
        didSet { prefs.setRunningLowWeeks(accountId, weeks) }
    }

    init(prefs: any GotThisPrefs, accountId: String, now: Int64, zone: TimeZone) {
        self.prefs = prefs
        self.accountId = accountId
        self.now = now
        let thisWeek = GotThisDays.isoWeek(now, in: zone)
        weeks = prefs.runningLowWeeks(accountId).filter { $0.isoWeek >= thisWeek }
    }

    /// Whether this phone may still notify in that week; nil when nobody has asked yet.
    func isFree(_ isoWeek: String) -> Bool? {
        weeks.first { $0.isoWeek == isoWeek }.map { $0.isOurs && $0.firesAt == nil }
    }

    mutating func settle(_ isoWeek: String, isOurs: Bool) {
        weeks.append(RunningLowWeek(isoWeek: isoWeek, isOurs: isOurs))
    }

    /// A notification that has not fired yet leaves its week free again.
    mutating func forgetPlannedNotification() {
        weeks = weeks.map { week in
            var week = week
            if let firesAt = week.firesAt, firesAt > now { week.firesAt = nil }
            return week
        }
    }

    mutating func planned(_ plan: RunningLowPlan) {
        weeks = weeks.map { week in
            var week = week
            if week.isoWeek == plan.isoWeek { week.firesAt = plan.firesAt }
            return week
        }
    }
}
