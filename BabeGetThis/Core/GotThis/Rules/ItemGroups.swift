/// How often and how recently one key was bought.
struct KeyStat: Equatable, Sendable {
    let key: String
    let purchases: Int
    let lastBoughtAt: Int64
}

/// Keys that are one item spelled differently, led by the spelling bought most.
struct ItemGroup: Equatable, Sendable {
    let canonicalKey: String
    var keys: [String]
}

enum ItemGroups {
    /// Most bought first, so each group's first key to arrive is its canonical one. A key is only
    /// ever compared with canonical keys, so typos of typos can't chain groups together.
    static func build(_ stats: [KeyStat]) -> [ItemGroup] {
        var groups: [ItemGroup] = []
        for stat in stats.sorted(by: leads) {
            if let index = groups.firstIndex(where: { ItemKey.matches($0.canonicalKey, stat.key) }) {
                groups[index].keys.append(stat.key)
            } else {
                groups.append(ItemGroup(canonicalKey: stat.key, keys: [stat.key]))
            }
        }
        return groups
    }

    static func group(for key: String, in groups: [ItemGroup]) -> ItemGroup? {
        groups.first { ItemKey.matches($0.canonicalKey, key) }
    }

    private static func leads(_ a: KeyStat, _ b: KeyStat) -> Bool {
        if a.purchases != b.purchases { return a.purchases > b.purchases }
        if a.lastBoughtAt != b.lastBoughtAt { return a.lastBoughtAt > b.lastBoughtAt }
        return a.key < b.key
    }
}
