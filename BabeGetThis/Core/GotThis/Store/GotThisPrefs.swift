import Foundation

/// A week in which this phone may, or may not, post the running-low notification.
struct RunningLowWeek: Codable, Equatable, Sendable {
    let isoWeek: String
    /// False when another phone on the account got it first.
    let isOurs: Bool
    /// When the notification fires; nil while none is scheduled.
    var firesAt: Int64?
}

/// Small facts about Got This that must outlive the rows they describe.
protocol GotThisPrefs: AnyObject, Sendable {
    /// The `ItemKey.version` the stored purchases were keyed with; 0 before the first run.
    var keyVersion: Int { get set }
    var backfillDone: Bool { get set }
    /// 0...99, drawn once for a person without an account.
    var guestHoldoutNumber: Int { get }

    func lastAppliedReset(_ accountId: String) -> Int64?
    /// Keeps the later of this reset and the stored one.
    func setLastAppliedReset(_ accountId: String, _ millis: Int64)
    /// When the person pressed Clear, until the server has heard of it.
    func pendingClear(_ accountId: String) -> Int64?
    func setPendingClear(_ accountId: String, _ millis: Int64?)

    var usualsHiddenUntil: Int64 { get set }
    var lastUsualsShownDay: Int { get set }
    func runningLowWeeks(_ accountId: String) -> [RunningLowWeek]
    func setRunningLowWeeks(_ accountId: String, _ weeks: [RunningLowWeek])

    var hintsEnabled: Bool { get set }
    var runningLowEnabled: Bool { get set }
    /// The server's kill switch as last read. True until it has been read once.
    var killed: Bool { get set }
    var holdoutOn: Bool { get set }
}

extension GotThisPrefs {
    /// Nothing bought at or before this may come back: the person cleared it.
    func watermark(_ accountId: String) -> Int64? {
        [lastAppliedReset(accountId), pendingClear(accountId)].compactMap(\.self).max()
    }
}

final class UserDefaultsGotThisPrefs: GotThisPrefs, @unchecked Sendable {
    static let defaultSuiteName = "got_this"

    private enum Key {
        static let keyVersion = "key_version"
        static let backfillDone = "backfill_done"
        static let guestHoldoutNumber = "guest_holdout_number"
        static let usualsHiddenUntil = "usuals_hidden_until"
        static let lastUsualsShownDay = "last_usuals_shown_day"
        static let hintsEnabled = "hints_enabled"
        static let runningLowEnabled = "running_low_enabled"
        static let killed = "killed"
        static let holdoutOn = "holdout_on"

        static func reset(_ accountId: String) -> String { "reset:\(accountId)" }
        static func clear(_ accountId: String) -> String { "clear:\(accountId)" }
        static func weeks(_ accountId: String) -> String { "running_low_weeks:\(accountId)" }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    convenience init() {
        self.init(defaults: UserDefaults(suiteName: Self.defaultSuiteName) ?? .standard)
    }

    var keyVersion: Int {
        get { defaults.integer(forKey: Key.keyVersion) }
        set { defaults.set(newValue, forKey: Key.keyVersion) }
    }

    var backfillDone: Bool {
        get { defaults.bool(forKey: Key.backfillDone) }
        set { defaults.set(newValue, forKey: Key.backfillDone) }
    }

    var guestHoldoutNumber: Int {
        if let drawn = defaults.object(forKey: Key.guestHoldoutNumber) as? Int { return drawn }
        let drawn = Int.random(in: 0...99)
        defaults.set(drawn, forKey: Key.guestHoldoutNumber)
        return drawn
    }

    func lastAppliedReset(_ accountId: String) -> Int64? { millis(Key.reset(accountId)) }

    func setLastAppliedReset(_ accountId: String, _ millis: Int64) {
        defaults.set(max(millis, lastAppliedReset(accountId) ?? .min), forKey: Key.reset(accountId))
    }

    func pendingClear(_ accountId: String) -> Int64? { millis(Key.clear(accountId)) }

    func setPendingClear(_ accountId: String, _ millis: Int64?) {
        defaults.set(millis, forKey: Key.clear(accountId))
    }

    var usualsHiddenUntil: Int64 {
        get { millis(Key.usualsHiddenUntil) ?? 0 }
        set { defaults.set(newValue, forKey: Key.usualsHiddenUntil) }
    }

    var lastUsualsShownDay: Int {
        get { defaults.integer(forKey: Key.lastUsualsShownDay) }
        set { defaults.set(newValue, forKey: Key.lastUsualsShownDay) }
    }

    func runningLowWeeks(_ accountId: String) -> [RunningLowWeek] {
        guard let data = defaults.data(forKey: Key.weeks(accountId)) else { return [] }
        return (try? JSONDecoder().decode([RunningLowWeek].self, from: data)) ?? []
    }

    func setRunningLowWeeks(_ accountId: String, _ weeks: [RunningLowWeek]) {
        defaults.set(try? JSONEncoder().encode(weeks), forKey: Key.weeks(accountId))
    }

    var hintsEnabled: Bool {
        get { flag(Key.hintsEnabled) }
        set { defaults.set(newValue, forKey: Key.hintsEnabled) }
    }

    var runningLowEnabled: Bool {
        get { flag(Key.runningLowEnabled) }
        set { defaults.set(newValue, forKey: Key.runningLowEnabled) }
    }

    var killed: Bool {
        get { flag(Key.killed) }
        set { defaults.set(newValue, forKey: Key.killed) }
    }

    var holdoutOn: Bool {
        get { flag(Key.holdoutOn) }
        set { defaults.set(newValue, forKey: Key.holdoutOn) }
    }

    /// Every flag here is true until it is set.
    private func flag(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    private func millis(_ key: String) -> Int64? {
        (defaults.object(forKey: key) as? NSNumber)?.int64Value
    }
}
