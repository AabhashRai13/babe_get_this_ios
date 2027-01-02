import Foundation
import Observation

/// What the "Usually bought around now" row shows; `more` are folded away behind a "+2" chip.
struct UsualsState: Equatable {
    let chips: [UsualItem]
    let more: Int
}

/// What Got This adds to one list's screen: a hint under items bought recently, and a row of things
/// that are usually bought around now. The list works the same without it.
@MainActor
@Observable
final class GotThisViewModel {
    /// Adds a suggestion to the list. Returns whether it was saved.
    typealias AddItem = @MainActor (UsualItem) async -> Bool

    private let listId: String
    private let repository: GotThisRepository
    private let switches: GotThisSwitches
    private let tracker: HintTracker
    private let prefs: any GotThisPrefs
    private let analytics: any AnalyticsRepository
    private let notifications: any NotificationGate
    private let onHeadsUpAllowed: @MainActor () async -> Void
    private let addItem: AddItem
    private let now: @Sendable () -> Int64
    private let zone: @Sendable () -> TimeZone

    @ObservationIgnored private var snapshot = HistorySnapshot()
    private var ownerId: String?
    private var foundHints: [String: BoughtHint] = [:]
    private var due: [UsualItem] = []
    private var judgedAt: Int64
    private var hiddenUntil: Int64
    private var isExpanded = false
    /// Tapped chips, until the list shows their items: a second tap must not add another.
    private var takenKeys: Set<String> = []
    private var permission: NotificationPermission?

    init(listId: String, repository: GotThisRepository, switches: GotThisSwitches, tracker: HintTracker,
         prefs: any GotThisPrefs, analytics: any AnalyticsRepository, notifications: any NotificationGate,
         onHeadsUpAllowed: @escaping @MainActor () async -> Void, addItem: @escaping AddItem,
         now: @escaping @Sendable () -> Int64, zone: @escaping @Sendable () -> TimeZone) {
        self.listId = listId
        self.repository = repository
        self.switches = switches
        self.tracker = tracker
        self.prefs = prefs
        self.analytics = analytics
        self.notifications = notifications
        self.onHeadsUpAllowed = onHeadsUpAllowed
        self.addItem = addItem
        self.now = now
        self.zone = zone
        judgedAt = now()
        hiddenUntil = prefs.usualsHiddenUntil
    }

    // MARK: - Shown

    /// By item id.
    var hints: [String: BoughtHint] {
        switches.showsHints(for: ownerId) ? foundHints : [:]
    }

    /// Nil when there is no row to show.
    var usuals: UsualsState? {
        let offered = due.filter { !takenKeys.contains($0.canonicalKey) }
        guard !offered.isEmpty, !isHidden, switches.showsRunningLow(for: ownerId) else { return nil }
        let chips = isExpanded ? offered : Array(offered.prefix(GotThisRules.maxChips))
        return UsualsState(chips: chips, more: offered.count - chips.count)
    }

    private var isHidden: Bool { judgedAt < hiddenUntil }

    /// Only until the person has been asked: iOS asks once, and Settings covers a refusal.
    var offersWeeklyHeadsUp: Bool { permission == .notAsked && switches.runningLowIsOn }

    // MARK: - Following the history

    /// Runs until the calling task is cancelled (the screen's `.task`).
    func observe() async {
        permission = await notifications.permission()
        do {
            for try await snapshot in repository.snapshots(forList: listId) {
                self.snapshot = snapshot
                await judge()
            }
        } catch {
            // The list's own observation reports a broken database; without hints it is still a list.
        }
    }

    /// The day, the time zone or "Not now" may have moved on while the app was away.
    func resumed() async {
        permission = await notifications.permission()
        hiddenUntil = prefs.usualsHiddenUntil
        await judge()
    }

    private func judge() async {
        let (now, zone) = (now(), zone())
        let history = PurchaseHistory(snapshot.purchases)
        let mutedKeys = snapshot.mutedKeys(at: now)
        judgedAt = now
        ownerId = snapshot.ownerId
        foundHints = history.hints(for: snapshot.unticked.map { ($0.id, $0.name) }, mutedKeys: mutedKeys, now: now, in: zone)
        due = history.due(uncheckedNames: snapshot.uncheckedNames, mutedKeys: mutedKeys, at: now, in: zone)
        takenKeys.formIntersection(due.map(\.canonicalKey))

        if !foundHints.isEmpty { await tracker.hintsPresent(Array(foundHints.values), ownerId: ownerId) }
        if !due.isEmpty && !isHidden { await tracker.usualsPresent(count: due.count, ownerId: ownerId) }
    }

    // MARK: - Actions

    func muteHint(itemId: String) async {
        guard let hint = foundHints[itemId] else { return }
        await tracker.hintMuted(hint, ownerId: ownerId)
    }

    func expandUsuals() {
        isExpanded = true
    }

    func hideUsualsForNow() {
        hiddenUntil = now() + GotThisRules.notNowMillis
        prefs.usualsHiddenUntil = hiddenUntil
    }

    func askForWeeklyHeadsUp() async {
        let isAllowed = await notifications.requestPermission()
        permission = isAllowed ? .allowed : .refused
        if isAllowed { await onHeadsUpAllowed() }
    }

    func addUsual(_ item: UsualItem) async {
        guard takenKeys.insert(item.canonicalKey).inserted else { return }
        if await addItem(item) {
            analytics.track(.gotThisUsualAdded)
        } else {
            takenKeys.remove(item.canonicalKey)
        }
    }
}
