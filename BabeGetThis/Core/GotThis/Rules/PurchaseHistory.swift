import Foundation

struct HistoryPurchase: Equatable, Sendable {
    let name: String
    let itemKey: String
    let categoryId: String?
    let boughtAt: Int64
}

/// "Bought 3 days ago", for one unticked item.
struct BoughtHint: Equatable, Sendable {
    let itemId: String
    let daysAgo: Int
    let source: HintSource
    let canonicalKey: String
}

/// Something bought regularly that is due again.
struct UsualItem: Equatable, Sendable, Identifiable {
    let canonicalKey: String
    let name: String
    let categoryId: String?
    let daysOverdue: Int

    var id: String { canonicalKey }
}

/// One person's live purchases, grouped once and then asked as often as needed.
struct PurchaseHistory: Sendable {
    private let purchasesByKey: [String: [HistoryPurchase]]
    private let groups: [ItemGroup]

    init(_ purchases: [HistoryPurchase]) {
        purchasesByKey = Dictionary(grouping: purchases, by: \.itemKey)
        groups = ItemGroups.build(purchasesByKey.map { key, purchases in
            KeyStat(key: key, purchases: purchases.count, lastBoughtAt: purchases.map(\.boughtAt).max()!)
        })
    }

    var boughtTimes: [Int64] { purchasesByKey.values.flatMap { $0.map(\.boughtAt) } }

    func hints(for unticked: [ListedItem], mutedKeys: Set<String>, now: Int64,
               in zone: TimeZone) -> [String: BoughtHint] {
        var hints: [String: BoughtHint] = [:]
        for item in unticked {
            guard let group = group(named: item.name), !isMuted(group, mutedKeys) else { continue }
            let profile = ItemJudge.profile(judged(group), now: now, in: zone)
            guard profile.showsHint, let daysAgo = profile.hintDaysAgo else { continue }
            hints[item.id] = BoughtHint(itemId: item.id, daysAgo: daysAgo, source: profile.hintSource,
                                        canonicalKey: group.canonicalKey)
        }
        return hints
    }

    /// Most overdue first, then by name. Nothing that is already waiting on a list.
    func due(untickedNames: [String], mutedKeys: Set<String>, at judgedAt: Int64, in zone: TimeZone) -> [UsualItem] {
        let onLists = Set(untickedNames.compactMap { group(named: $0)?.canonicalKey })
        return groups
            .filter { !onLists.contains($0.canonicalKey) && !isMuted($0, mutedKeys) }
            .compactMap { usual($0, at: judgedAt, in: zone) }
            .sorted(by: leads)
    }

    private func leads(_ a: UsualItem, _ b: UsualItem) -> Bool {
        if a.daysOverdue != b.daysOverdue { return a.daysOverdue > b.daysOverdue }
        return a.name < b.name
    }

    func predictionError(forKey key: String, now: Int64, in zone: TimeZone) -> Int? {
        guard let group = ItemGroups.group(for: key, in: groups) else { return nil }
        return ItemJudge.scoreLatestTrip(judged(group).filter { $0.boughtAt <= now }, in: zone)
    }

    // MARK: - Groups

    private func group(named name: String) -> ItemGroup? {
        ItemGroups.group(for: ItemKey.of(name), in: groups)
    }

    private func isMuted(_ group: ItemGroup, _ mutedKeys: Set<String>) -> Bool {
        group.keys.contains(where: mutedKeys.contains)
    }

    private func purchases(of group: ItemGroup) -> [HistoryPurchase] {
        group.keys.flatMap { purchasesByKey[$0] ?? [] }
    }

    private func judged(_ group: ItemGroup) -> [JudgedPurchase] {
        purchases(of: group).map { JudgedPurchase(boughtAt: $0.boughtAt, categoryId: $0.categoryId) }
    }

    /// Named after the latest purchase under the canonical key, so a recent typo doesn't rename it.
    private func usual(_ group: ItemGroup, at judgedAt: Int64, in zone: TimeZone) -> UsualItem? {
        let profile = ItemJudge.profile(judged(group), now: judgedAt, in: zone)
        guard profile.isDue, let latest = purchasesByKey[group.canonicalKey]?.max(by: { $0.boughtAt < $1.boughtAt })
        else { return nil }
        return UsualItem(canonicalKey: group.canonicalKey, name: latest.name, categoryId: latest.categoryId,
                         daysOverdue: profile.daysOverdue)
    }
}
