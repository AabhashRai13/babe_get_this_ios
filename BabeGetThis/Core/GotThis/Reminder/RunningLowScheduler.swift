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
    /// Nil until the first plan since launch.
    private var lastAccountId: String?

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

    /// What a notification names came from the history, so one still on screen goes with it. Last,
    /// because the planned one can fire while the refresh waits its turn.
    func historyCleared() async {
        await refresh(.allowed)
        await notifications.removeShown()
    }

    private func plan(_ claiming: Claiming) async {
        let (owner, now, zone) = (ownerId(), now(), zone())
        let accountId = owner ?? GotThisIds.guestStateId
        await withdrawWhatNamesAnotherAccountsItems(accountId)

        var weeks = RunningLowWeeks(prefs: prefs, accountId: accountId, now: now, zone: zone)
        let plans = await plans(for: owner, now: now, in: zone)
        if let plan = await firstInAWeekOfOurs(plans, owner: owner, weeks: &weeks, claiming),
           await schedule(plan, in: zone) {
            weeks.rememberScheduled(plan)
        } else {
            await notifications.cancelScheduled()
            weeks.rememberScheduled(nil)
        }
    }

    /// Before planning, which can wait on the network while the other account's notification fires.
    private func withdrawWhatNamesAnotherAccountsItems(_ accountId: String) async {
        if let lastAccountId, lastAccountId != accountId {
            await notifications.cancelScheduled()
            await notifications.removeShown()
        }
        lastAccountId = accountId
    }

    /// None when the person is not to be notified.
    private func plans(for owner: String?, now: Int64, in zone: TimeZone) async -> [RunningLowPlan] {
        guard await switches.showsRunningLow(for: owner), await notifications.permission() == .allowed,
              let snapshot = try? await repository.snapshot(ownerId: owner)
        else { return [] }
        return RunningLowPlanner.plans(from: snapshot, now: now, in: zone)
    }

    /// Stops at a week nobody can answer for: a later one must not be claimed in its place.
    private func firstInAWeekOfOurs(_ plans: [RunningLowPlan], owner: String?, weeks: inout RunningLowWeeks,
                                    _ claiming: Claiming) async -> RunningLowPlan? {
        for plan in plans {
            switch await answer(for: plan.isoWeek, owner: owner, weeks: &weeks, claiming) {
            case .ours: return plan
            case .taken: continue
            case .unknown: return nil
            }
        }
        return nil
    }

    /// A week belongs to the first of the person's phones to claim it, so they are told once. In doubt
    /// this phone stays silent.
    private func answer(for isoWeek: String, owner: String?, weeks: inout RunningLowWeeks,
                        _ claiming: Claiming) async -> WeekAnswer {
        if let known = weeks.answer(for: isoWeek) { return known }
        guard let owner else {
            weeks.remember(isoWeek, isOurs: true)
            return .ours
        }
        guard claiming == .allowed, liveSessionUserId() == owner,
              let isOurs = try? await remote()?.claimRunningLowWeek(isoWeek)
        else { return .unknown }
        weeks.remember(isoWeek, isOurs: isOurs)
        return isOurs ? .ours : .taken
    }

    private func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async -> Bool {
        do {
            try await notifications.schedule(plan, in: zone)
            return true
        } catch {
            return false
        }
    }
}

/// Whether this phone may notify in a week.
private enum WeekAnswer {
    case ours
    /// By another phone, or by a notification that has already fired.
    case taken
    case unknown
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

    /// Nil when nobody has asked for that week yet.
    func answer(for isoWeek: String) -> WeekAnswer? {
        weeks.first { $0.isoWeek == isoWeek }.map { $0.isOurs && !hasFired($0) ? .ours : .taken }
    }

    mutating func remember(_ isoWeek: String, isOurs: Bool) {
        weeks.append(RunningLowWeek(isoWeek: isoWeek, isOurs: isOurs))
    }

    /// There is only ever one notification ahead, or none, so this also frees the week of the one before.
    mutating func rememberScheduled(_ plan: RunningLowPlan?) {
        weeks = weeks.map { week in
            guard !hasFired(week) else { return week }
            var week = week
            week.firesAt = week.isoWeek == plan?.isoWeek ? plan?.firesAt : nil
            return week
        }
    }

    private func hasFired(_ week: RunningLowWeek) -> Bool {
        week.firesAt.map { $0 <= now } ?? false
    }
}
