import Foundation

/// Why a hint shows for as long as it does: the item's own rhythm, or its category.
enum HintSource: String, Sendable {
    case regular
    case category
}

struct JudgedPurchase: Equatable, Sendable {
    let boughtAt: Int64
    let categoryId: String?
}

/// What one item's purchases say about it on a given day.
struct ItemProfile: Equatable, Sendable {
    let isDue: Bool
    let daysOverdue: Int
    let showsHint: Bool
    let hintDaysAgo: Int?
    let hintSource: HintSource

    // MARK: How that was decided, which only the tests read

    /// The first day of each of the last trips, oldest first.
    let tripDays: [Int]
    let daysSinceLastTrip: Int?
    let usualGapDays: Double?
    let isRegular: Bool
    /// Was regular, but not bought for so long that the person has probably stopped.
    let isLapsed: Bool
    let hintWindowDays: Int
}

enum ItemJudge {
    static func profile(_ purchases: [JudgedPurchase], now: Int64, in zone: TimeZone) -> ItemProfile {
        let today = GotThisDays.epochDay(now, in: zone)
        let past = purchases.sorted { $0.boughtAt < $1.boughtAt }
            .map { (day: GotThisDays.epochDay($0.boughtAt, in: zone), categoryId: $0.categoryId) }
            .filter { $0.day <= today }
        let trips = RecentTrips(purchaseDays: past.map(\.day))

        let rhythm = trips.rhythm
        let isLapsed = rhythm?.isLapsed(on: today) ?? false
        let currentRhythm = isLapsed ? nil : rhythm
        let daysPastDue = currentRhythm.map { today - $0.dueDay }

        let hintDaysAgo = past.last.map { today - $0.day }
        let hintWindowDays = currentRhythm?.hintWindowDays
            ?? GotThisRules.categoryWindowDays(past.last { $0.categoryId != nil }?.categoryId)

        return ItemProfile(
            isDue: daysPastDue.map { $0 >= 0 } ?? false,
            daysOverdue: max(0, daysPastDue ?? 0),
            showsHint: hintDaysAgo.map { $0 < hintWindowDays } ?? false,
            hintDaysAgo: hintDaysAgo,
            hintSource: currentRhythm == nil ? .category : .regular,
            tripDays: trips.days,
            daysSinceLastTrip: trips.days.last.map { today - $0 },
            usualGapDays: trips.usualGap,
            isRegular: currentRhythm != nil,
            isLapsed: isLapsed,
            hintWindowDays: hintWindowDays)
    }

    /// How many days after the day predicted from the earlier purchases the newest one came. Nil
    /// when there was no prediction, or the newest purchase only joins the trip before it.
    static func scoreLatestTrip(_ purchases: [JudgedPurchase], in zone: TimeZone) -> Int? {
        let days = purchases.map { GotThisDays.epochDay($0.boughtAt, in: zone) }.sorted()
        guard let newest = days.last, let rhythm = RecentTrips(purchaseDays: days.dropLast()).rhythm,
              newest - rhythm.lastTripDay >= GotThisRules.tripJoinDays
        else { return nil }
        return newest - rhythm.predictedDay
    }
}

/// An item's last few shopping trips: purchases a day apart are one trip.
private struct RecentTrips {
    let days: [Int]

    init(purchaseDays: [Int]) {
        var trips: [Int] = []
        for day in purchaseDays where trips.last.map({ day - $0 >= GotThisRules.tripJoinDays }) ?? true {
            trips.append(day)
        }
        days = trips.suffix(GotThisRules.windowTrips)
    }

    private var gaps: [Int] { zip(days, days.dropFirst()).map { $1 - $0 } }

    /// The median gap, which one odd gap can't move.
    var usualGap: Double? {
        let sorted = gaps.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? Double(sorted[middle - 1] + sorted[middle]) / 2 : Double(sorted[middle])
    }

    /// Nil without enough trips, over enough time, with enough gaps close to the usual one.
    var rhythm: Rhythm? {
        guard let usualGap, let first = days.first, let last = days.last,
              days.count >= GotThisRules.minTrips, last - first >= GotThisRules.minSpanDays
        else { return nil }
        let steadyGaps = gaps.filter { GotThisRules.steadyGapFactors.contains(Double($0) / usualGap) }
        let isSteady = steadyGaps.count >= Int((GotThisRules.steadyShare * Double(gaps.count)).rounded(.up))
        return isSteady ? Rhythm(gap: usualGap, lastTripDay: last) : nil
    }
}

/// A gap steady enough to predict from.
private struct Rhythm {
    let gap: Double
    let lastTripDay: Int

    var predictedDay: Int { lastTripDay + Int((gap + 0.5).rounded(.down)) }

    /// A little before the predicted day, so the suggestion comes in time.
    var dueDay: Int { lastTripDay + Int((GotThisRules.dueFactor * gap).rounded(.up)) }

    var hintWindowDays: Int { max(1, Int(gap / 2)) }

    func isLapsed(on day: Int) -> Bool {
        Double(day - lastTripDay) > GotThisRules.lapseFactor * gap
    }
}
