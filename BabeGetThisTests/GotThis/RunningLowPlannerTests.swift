import XCTest
@testable import BabeGetThis

final class RunningLowPlannerTests: XCTestCase {
    private let utc = GotThisTestTime.utc

    private func at(_ day: Int, _ hour: Int = 12, month: Int = 11, in zone: TimeZone = GotThisTestTime.utc) -> Int64 {
        GotThisTestTime.millis(2026, month, day, hour, in: zone)
    }

    private func bought(_ name: String, on times: [Int64]) -> [HistoryPurchase] {
        times.map { HistoryPurchase(name: name, itemKey: ItemKey.of(name), categoryId: nil, boughtAt: $0) }
    }

    /// Saturdays in 2026: 7, 14, 21 and 28 November.
    private func everySaturday(_ name: String, in zone: TimeZone = GotThisTestTime.utc) -> [HistoryPurchase] {
        bought(name, on: [GotThisTestTime.millis(2026, 10, 31, 12, in: zone)] + [7, 14, 21].map { at($0, in: zone) })
    }

    private func plans(_ purchases: [HistoryPurchase], now: Int64, in zone: TimeZone = GotThisTestTime.utc,
                       unticked: [String] = [], mutes: [ItemMuteRecord] = []) -> [RunningLowPlan] {
        RunningLowPlanner.plans(
            from: HistorySnapshot(untickedNamesOnAllLists: unticked, purchases: purchases, mutes: mutes), now: now, in: zone)
    }

    func testASaturdayShopperIsRemindedOnFridayAtSix() {
        let plans = plans(everySaturday("Eggs"), now: at(23))
        XCTAssertEqual(plans.map(\.firesAt), [at(27, 18)])
        XCTAssertEqual(plans.map(\.isoWeek), ["2026-W48"])
        XCTAssertEqual(plans.map(\.names), [["Eggs"]])
    }

    func testWithNoUsualDayItIsTheFirstEveningSomethingIsDue() {
        // Every ten days: due from day 9, the 29th, and named the evening before.
        let plans = plans(bought("Coffee", on: [at(1), at(10), at(20)]), now: at(22))
        XCTAssertEqual(plans.first?.firesAt, at(28, 18))
    }

    func testAfterSixTodayIsNoLongerAnOption() {
        let purchases = everySaturday("Eggs")
        XCTAssertEqual(plans(purchases, now: at(27, 17)).first?.firesAt, at(27, 18))
        XCTAssertNotEqual(plans(purchases, now: at(27, 18)).first?.firesAt, at(27, 18))
    }

    func testNothingIsPlannedMoreThanSevenEveningsAhead() {
        // Every 30 days, last on the 21st: due on 18 December.
        let monthly = bought("Filters", on: [at(22, month: 9), at(22, month: 10), at(21)])
        XCTAssertEqual(plans(monthly, now: at(23)), [])
        XCTAssertEqual(plans(monthly, now: at(14, month: 12)).count, 1)
    }

    func testAnItemThatLapsesBeforeThatEveningIsNotNamed() {
        // Weekly, last on the 21st: lapsed after 17 days, on 9 December.
        XCTAssertEqual(plans(everySaturday("Eggs"), now: at(9, month: 12)), [])
    }

    func testThreeNamesThenACount() {
        let purchases = ["Eggs", "Milk", "Bread", "Rice", "Tea"].flatMap { everySaturday($0) }
        let plan = plans(purchases, now: at(23)).first
        XCTAssertEqual(plan?.names.count, 3)
        XCTAssertEqual(plan?.more, 2)
    }

    func testWhatIsOnAListOrMutedIsNotNamed() {
        let purchases = everySaturday("Eggs") + everySaturday("Milk") + everySaturday("Bread")
        let mute = ItemMuteRecord(accountId: "", itemKey: "milk", ignoredInARow: 0, mutedUntil: at(30))
        XCTAssertEqual(plans(purchases, now: at(23), unticked: ["eggs"], mutes: [mute]).first?.names, ["Bread"])
    }

    func testSixInTheEveningHoldsAcrossAClockChange() {
        // London leaves summer time on Sunday 25 October 2026.
        let london = GotThisTestTime.london
        let sundays = [27].map { GotThisTestTime.millis(2026, 9, $0, 12, in: london) }
            + [4, 11, 18].map { GotThisTestTime.millis(2026, 10, $0, 12, in: london) }
        let mondays = sundays.map { $0 + GotThisTestTime.day }
        let plan = plans(bought("Eggs", on: mondays), now: GotThisTestTime.millis(2026, 10, 22, 12, in: london), in: london).first
        XCTAssertEqual(plan.map { GotThisTestTime.localHour(of: $0.firesAt, in: london) }, 18)
        XCTAssertEqual(plan?.firesAt, GotThisTestTime.millis(2026, 10, 25, 18, in: london))
    }

    func testSundayEveningBelongsToTheWeekThatIsEnding() {
        let mondays = [2, 9, 16].map { at($0) } + [at(26, month: 10)]
        let plan = plans(bought("Eggs", on: mondays), now: at(20)).first
        XCTAssertEqual(plan?.firesAt, at(22, 18))
        XCTAssertEqual(plan?.isoWeek, "2026-W47")
    }

    func testEachWeekOffersOneEvening() {
        // Always due, no usual day: this week's first evening and next week's.
        let purchases = bought("Coffee", on: [at(1), at(8), at(16)])
        let plans = plans(purchases, now: at(25))
        XCTAssertEqual(plans.map(\.firesAt), [at(25, 18), at(30, 18)])
    }
}
