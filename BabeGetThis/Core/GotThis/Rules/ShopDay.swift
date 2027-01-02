import Foundation

enum ShopDay {
    /// The weekday (1 = Monday) most purchases fall on, or nil without a clear one.
    static func usualWeekday(_ boughtAt: [Int64], now: Int64, in zone: TimeZone) -> Int? {
        let today = GotThisDays.epochDay(now, in: zone)
        let recentDays = Set(boughtAt.map { GotThisDays.epochDay($0, in: zone) })
            .filter { (0..<GotThisRules.shopDayLookbackDays).contains(today - $0) }
        guard recentDays.count >= GotThisRules.shopDayMinDays else { return nil }

        let daysByWeekday = Dictionary(grouping: recentDays, by: GotThisDays.weekday).mapValues(\.count)
        let mostDays = daysByWeekday.values.max()!
        guard Double(mostDays) >= GotThisRules.shopDayMinShare * Double(recentDays.count) else { return nil }
        return daysByWeekday.filter { $0.value == mostDays }.keys.min()
    }
}
