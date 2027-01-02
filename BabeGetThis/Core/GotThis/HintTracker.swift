import Foundation
import GRDB

/// What a list tells Got This about its items.
protocol HintOutcomeRecording: Sendable {
    func itemTicked(_ itemId: String, _ tick: TickResult?) async
    func itemDeleted(_ itemId: String) async
}

struct NoHintOutcomes: HintOutcomeRecording {
    func itemTicked(_ itemId: String, _ tick: TickResult?) async {}
    func itemDeleted(_ itemId: String) async {}
}

/// Remembers which hints were shown and learns from what people then do: a hint ignored twice in a
/// row stays away for a while. Events never carry an item's name or key. A failure is reported and
/// goes no further, so it can't break a tick or a delete.
struct HintTracker: HintOutcomeRecording {
    let writer: any DatabaseWriter
    let analytics: any AnalyticsRepository
    let switches: GotThisSwitches
    let prefs: any GotThisPrefs
    let safeCall: SafeCall
    let now: @Sendable () -> Int64
    let zone: @Sendable () -> TimeZone

    // MARK: - Shown

    /// Counts each item's hint once, however often the list redraws.
    func hintsPresent(_ hints: [BoughtHint], ownerId: String?) async {
        guard await switches.hintsAreOn else { return }
        let holdout = await switches.isHoldout(ownerId)
        let shownAt = now()
        await withoutFailing {
            let firstShown = try await writer.write { db in
                try hints.filter { hint in
                    try GotThisStateDao.insertIfAbsent(db, HintImpressionRecord(
                        itemId: hint.itemId, accountId: ownerId ?? GotThisIds.guestStateId,
                        canonicalKey: hint.canonicalKey, shownAt: shownAt, holdout: holdout))
                }
            }
            for hint in firstShown {
                analytics.track(.gotThisHintShown(source: hint.source, daysAgo: hint.daysAgo, holdout: holdout))
            }
        }
    }

    /// At most once a day.
    func usualsPresent(count: Int, ownerId: String?) async {
        guard await switches.runningLowIsOn else { return }
        let today = GotThisDays.epochDay(now(), in: zone())
        guard prefs.lastUsualsShownDay != today else { return }
        prefs.lastUsualsShownDay = today
        analytics.track(.gotThisUsualsShown(count: count, holdout: await switches.isHoldout(ownerId)))
    }

    // MARK: - Outcomes

    func itemTicked(_ itemId: String, _ tick: TickResult?) async {
        await withoutFailing {
            try await finish(itemId, .ticked) { mute in
                mute.keptInARow += 1
                if mute.keptInARow >= GotThisRules.muteAfterKept { keepAway(&mute) }
            }
            if let tick, tick.recorded { try await gradePrediction(tick) }
        }
    }

    /// The hint was worth showing, so the count of ignored ones starts over.
    func itemDeleted(_ itemId: String) async {
        await withoutFailing {
            try await finish(itemId, .removed) { $0.keptInARow = 0 }
        }
    }

    /// Works from the hint on screen, not from its impression: there is none when the feature came on
    /// with the list already open.
    func hintMuted(_ hint: BoughtHint, ownerId: String?) async {
        await withoutFailing {
            let holdout = await switches.isHoldout(ownerId)
            try await writer.write { db in
                _ = try HintImpressionRecord.deleteOne(db, key: hint.itemId)
                var mute = ItemMuteRecord(accountId: ownerId ?? GotThisIds.guestStateId, itemKey: hint.canonicalKey,
                                          keptInARow: 0)
                keepAway(&mute)
                try mute.upsert(db)
            }
            analytics.track(.gotThisHintOutcome(.muted, holdout: holdout))
        }
    }

    private func keepAway(_ mute: inout ItemMuteRecord) {
        mute.keptInARow = 0
        mute.mutedUntil = now() + Int64(GotThisRules.muteDays) * GotThisDays.dayMillis
    }

    /// Ends the item's impression, if it has one, and applies what was learned to the item's mute.
    private func finish(_ itemId: String, _ outcome: HintOutcome,
                        _ learn: @escaping @Sendable (inout ItemMuteRecord) -> Void) async throws {
        let impression = try await writer.write { db -> HintImpressionRecord? in
            guard let impression = try HintImpressionRecord.fetchOne(db, key: itemId) else { return nil }
            try impression.delete(db)
            let (accountId, key) = (impression.accountId, impression.canonicalKey)
            let known = try ItemMuteRecord.fetchOne(db, key: ["accountId": accountId, "itemKey": key])
            let before = known ?? ItemMuteRecord(accountId: accountId, itemKey: key, keptInARow: 0)
            var mute = before
            learn(&mute)
            if mute != before { try mute.upsert(db) }
            return impression
        }
        guard let impression else { return }
        analytics.track(.gotThisHintOutcome(outcome, holdout: impression.holdout))
    }

    /// How far off was the day this item was expected to be bought again? Graded on the phone that
    /// ticked it, whether or not anything was shown.
    private func gradePrediction(_ tick: TickResult) async throws {
        let purchases = try await writer.read { db in try PurchaseDao.live(db, accountId: tick.ownerId) }
        let history = PurchaseHistory(purchases.map(HistoryPurchase.init))
        guard let error = history.predictionError(forKey: tick.itemKey, now: now(), in: zone()) else { return }
        analytics.track(.gotThisPredictionScored(errorDays: error))
    }

    private func withoutFailing(_ work: () async throws -> Void) async {
        _ = try? await safeCall { try await work() }
    }
}
