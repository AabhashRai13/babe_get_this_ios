/// Every threshold of Got This, with Android's values (`GotThisRules.kt`). Tuned from telemetry.
enum GotThisRules {
    private static let hourMillis: Int64 = 3_600_000

    // MARK: Ticks
    static let undoWindowMillis = 2 * hourMillis
    private static let maxNameLength = 500

    /// The server turns down longer names, counted in code points.
    static func storedName(_ name: String) -> String {
        String(name.unicodeScalars.prefix(maxNameLength))
    }

    // MARK: Regulars
    static let shopJoinDays = 2
    static let windowShops = 7
    static let minShops = 3
    static let minSpanDays = 14
    static let steadyShare = 2.0 / 3.0
    static let steadyGapFactors = 0.5...2.0
    static let lapseFactor = 2.5
    static let dueFactor = 0.9

    // MARK: Usual shopping day
    static let shopDayLookbackDays = 56
    static let shopDayMinDays = 4
    static let shopDayMinShare = 0.4

    // MARK: Hints and suggestions
    static let muteDays = 60
    static let muteAfterKept = 2
    static let maxChips = 6
    static let notNowMillis = 24 * hourMillis
    static let impressionLifetimeMillis = 30 * GotThisDays.dayMillis
    static let holdoutPercent = 10

    // MARK: Weekly notification
    static let maxNotificationNames = 3
    static let reminderHour = 18
    /// A plan can go stale while the app is closed, so it never reaches further than this.
    static let planAheadDays = 7

    // MARK: Sync
    static let pushBatchSize = 500
    static let sqlInChunk = 900
    /// The server turns down ticks further than this from its own clock, either way.
    static let acceptedTickAgeMillis = 30 * GotThisDays.dayMillis
    /// A slow transaction can commit a row older than one a pull has already seen, so the next
    /// pull looks back this far.
    static let pullLagMillis: Int64 = 5 * 60 * 1000

    // MARK: How long a hint shows, by category
    private static let unknownCategoryWindowDays = 7

    struct CategoryGroup {
        let windowDays: Int
        let categoryIds: [String]

        init(_ windowDays: Int, _ names: String...) {
            self.windowDays = windowDays
            categoryIds = names.map { "cat-\($0)" }
        }
    }

    static let categoryGroups = [
        CategoryGroup(3, "fruits-vegetables", "meat-seafood", "bakery-bread"),
        CategoryGroup(5, "dairy-eggs", "ready-meals"),
        CategoryGroup(14, "snacks", "sweets-chocolate", "beverages", "breakfast-cereal", "alcohol"),
        CategoryGroup(30, "frozen-foods", "pantry-dry-goods", "canned-jarred", "baking-supplies",
                      "spices-seasonings", "sauces-condiments", "oils-vinegars", "spreads", "coffee-tea",
                      "household-cleaning", "paper-disposables", "toiletries-personal-care", "health-pharmacy",
                      "baby-kids", "pet-supplies", "tobacco-vaping", "office-stationery", "automotive"),
        CategoryGroup(90, "kitchen-dining", "appliances", "furniture-storage", "home-decor", "bedding-bath",
                      "lighting-electrical", "hardware-diy", "garden-outdoor", "clothing", "underwear-sleepwear",
                      "shoes", "accessories-jewelry", "bags-luggage", "electronics", "toys-games", "books-media",
                      "sports-outdoors", "arts-crafts", "party-gifts"),
    ]

    private static let windowDaysByCategory = Dictionary(
        uniqueKeysWithValues: categoryGroups.flatMap { group in group.categoryIds.map { ($0, group.windowDays) } })

    static func categoryWindowDays(_ categoryId: String?) -> Int {
        categoryId.flatMap { windowDaysByCategory[$0] } ?? unknownCategoryWindowDays
    }
}
