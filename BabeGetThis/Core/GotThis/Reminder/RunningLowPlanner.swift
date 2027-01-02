import Foundation

/// A running-low notification for one evening.
struct RunningLowPlan: Equatable, Sendable {
    let firesAt: Int64
    let isoWeek: String
    /// The most overdue items, up to `GotThisRules.maxNotificationNames`.
    let names: [String]
    let more: Int
}

enum RunningLowPlanner {
    /// The first suitable evening of each week within the days worth planning, soonest first: the one
    /// before the usual shopping day, or any when there is no usual day, with something due by the next day.
    static func plans(from snapshot: HistorySnapshot, now: Int64, in zone: TimeZone) -> [RunningLowPlan] {
        let history = PurchaseHistory(snapshot.purchases)
        let usualWeekday = ShopDay.usualWeekday(history.boughtTimes, now: now, in: zone)
        var plans: [RunningLowPlan] = []
        for evening in eveningsAhead(of: now, in: zone) {
            let isBeforeTheUsualDay = usualWeekday.map { $0 == GotThisDays.weekday(evening.day + 1) } ?? true
            let isoWeek = GotThisDays.isoWeek(evening.firesAt, in: zone)
            guard isBeforeTheUsualDay, plans.last?.isoWeek != isoWeek else { continue }
            let due = history.due(
                untickedNames: snapshot.untickedNamesOnAllLists, mutedKeys: snapshot.mutedKeys(at: evening.firesAt),
                at: evening.firesAt + GotThisDays.dayMillis, in: zone)
            guard !due.isEmpty else { continue }
            let named = due.prefix(GotThisRules.maxNotificationNames).map(\.name)
            plans.append(RunningLowPlan(firesAt: evening.firesAt, isoWeek: isoWeek, names: named, more: due.count - named.count))
        }
        return plans
    }

    private static func eveningsAhead(of now: Int64, in zone: TimeZone) -> [(day: Int, firesAt: Int64)] {
        let today = GotThisDays.epochDay(now, in: zone)
        return (today...today + GotThisRules.planAheadDays)
            .map { (day: $0, firesAt: GotThisDays.millis(onDay: $0, atHour: GotThisRules.reminderHour, in: zone)) }
            .filter { $0.firesAt > now }
            .prefix(GotThisRules.planAheadDays)
            .map { $0 }
    }
}
