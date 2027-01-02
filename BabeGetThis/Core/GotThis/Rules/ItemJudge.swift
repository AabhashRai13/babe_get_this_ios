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
    /// The first day of each of the last shops, oldest first.
    let shopDays: [Int]
    let usualGapDays: Double?
    let isRegular: Bool
    /// Was regular, but not bought for so long that the person has probably stopped.
    let isLapsed: Bool
    let daysSinceLastShop: Int?
    let isDue: Bool
    let daysOverdue: Int
    let hintWindowDays: Int
    let hintSource: HintSource
    let showsHint: Bool
    let hintDaysAgo: Int?
}

enum ItemJudge {
    static func profile(_ purchases: [JudgedPurchase], now: Int64, in zone: TimeZone) -> ItemProfile {
        let today = GotThisDays.epochDay(now, in: zone)
        let past = purchases.sorted { $0.boughtAt < $1.boughtAt }
            .map { (day: GotThisDays.epochDay($0.boughtAt, in: zone), categoryId: $0.categoryId) }
            .filter { $0.day <= today }
        let shops = RecentShops(purchaseDays: past.map(\.day))
        let daysSinceLastShop = shops.days.last.map { today - $0 }
        let hintDaysAgo = past.last.map { today - $0.day }

        let isLapsed = shops.haveARhythm && Double(daysSinceLastShop!) > GotThisRules.lapseFactor * shops.usualGap!
        let isRegular = shops.haveARhythm && !isLapsed
        let daysPastDue = isRegular ? daysSinceLastShop! - Int((GotThisRules.dueFactor * shops.usualGap!).rounded(.up)) : -1
        let hintWindowDays = isRegular
            ? max(1, Int(shops.usualGap! / 2))
            : GotThisRules.categoryWindowDays(past.last { $0.categoryId != nil }?.categoryId)

        return ItemProfile(
            shopDays: shops.days,
            usualGapDays: shops.usualGap,
            isRegular: isRegular,
            isLapsed: isLapsed,
            daysSinceLastShop: daysSinceLastShop,
            isDue: daysPastDue >= 0,
            daysOverdue: max(0, daysPastDue),
            hintWindowDays: hintWindowDays,
            hintSource: isRegular ? .regular : .category,
            showsHint: hintDaysAgo.map { $0 < hintWindowDays } ?? false,
            hintDaysAgo: hintDaysAgo)
    }

    /// How many days after the day predicted from the earlier purchases the newest one came. Nil
    /// when there was no prediction, or the newest purchase only joins the shop before it.
    static func scoreLatestShop(_ purchases: [JudgedPurchase], in zone: TimeZone) -> Int? {
        let days = purchases.map { GotThisDays.epochDay($0.boughtAt, in: zone) }.sorted()
        let earlier = RecentShops(purchaseDays: days.dropLast())
        guard let newest = days.last, earlier.haveARhythm, let lastShop = earlier.days.last,
              newest - lastShop >= GotThisRules.shopJoinDays
        else { return nil }
        let predicted = lastShop + Int((earlier.usualGap! + 0.5).rounded(.down))
        return newest - predicted
    }
}

/// An item's last few shops: purchases a day apart are one shop.
private struct RecentShops {
    let days: [Int]

    init(purchaseDays: [Int]) {
        var shops: [Int] = []
        for day in purchaseDays where shops.last.map({ day - $0 >= GotThisRules.shopJoinDays }) ?? true {
            shops.append(day)
        }
        days = shops.suffix(GotThisRules.windowShops)
    }

    private var gaps: [Int] { zip(days, days.dropFirst()).map { $1 - $0 } }

    /// The median gap, which one odd gap can't move.
    var usualGap: Double? {
        let sorted = gaps.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? Double(sorted[middle - 1] + sorted[middle]) / 2 : Double(sorted[middle])
    }

    /// Enough shops, over enough time, with enough gaps close to the usual one.
    var haveARhythm: Bool {
        guard days.count >= GotThisRules.minShops, days.last! - days.first! >= GotThisRules.minSpanDays,
              let usualGap
        else { return false }
        let steadyGaps = gaps.filter { GotThisRules.steadyGapFactors.contains(Double($0) / usualGap) }
        return steadyGaps.count >= Int((GotThisRules.steadyShare * Double(gaps.count)).rounded(.up))
    }
}
