import XCTest
@testable import BabeGetThis

final class RunningLowMessageTests: XCTestCase {
    func testTheWordsFollowTheNumberOfItems() {
        XCTAssertEqual(RunningLowMessage.title, "Running low?")
        XCTAssertEqual(RunningLowMessage.body(names: ["Eggs"], more: 0), "Eggs is usually bought around now.")
        XCTAssertEqual(RunningLowMessage.body(names: ["Eggs", "milk"], more: 0), "Eggs and milk are usually bought around now.")
        XCTAssertEqual(RunningLowMessage.body(names: ["Eggs", "milk", "bread"], more: 0),
                       "Eggs, milk and bread are usually bought around now.")
        XCTAssertEqual(RunningLowMessage.body(names: ["Eggs", "milk", "bread"], more: 2),
                       "Eggs, milk, bread and 2 more are usually bought around now.")
    }

    func testALongNameIsCut() {
        XCTAssertEqual(RunningLowMessage.body(names: [String(repeating: "x", count: 60)], more: 0),
                       "\(String(repeating: "x", count: 39))… is usually bought around now.")
    }

    func testItFiresAtSixWhereverThePhoneIsByThen() {
        let plan = RunningLowPlan(firesAt: GotThisTestTime.millis(2026, 7, 3, 18, in: GotThisTestTime.london),
                                  isoWeek: "2026-W27", names: ["Eggs"], more: 0)
        let trigger = SystemNotificationGate.trigger(for: plan, in: GotThisTestTime.london)
        XCTAssertEqual(trigger.dateComponents, DateComponents(year: 2026, month: 7, day: 3, hour: 18))
        XCTAssertFalse(trigger.repeats)
    }
}
