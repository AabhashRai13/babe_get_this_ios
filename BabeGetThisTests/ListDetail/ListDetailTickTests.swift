import XCTest
@testable import BabeGetThis

/// A tick belongs to the view model: its row changes look at once, keeps its place until the
/// write settles, and is saved even when the screen goes away.
@MainActor
final class ListDetailTickTests: XCTestCase {
    private var source: FakeListDetailItemsSource!
    private var analytics: ToggleRecordingAnalytics!
    private var clock: ManualClock!
    private var model: ListDetailViewModel!
    private var observation: Task<Void, Never>!
    /// Weak, so a test can see the ticks outlive the view model without keeping them alive.
    private weak var ticks: TickWrites?

    override func setUp() async throws {
        source = FakeListDetailItemsSource()
        analytics = ToggleRecordingAnalytics()
        clock = ManualClock()
        model = ListDetailViewModel(listId: "L1", source: source, analytics: analytics,
                                    haptics: RecordingHapticPlayer(), clock: clock)
        ticks = model.ticks
        observation = Task { [model] in await model?.observeItems() }
    }

    override func tearDown() async throws {
        source.holdsToggles = false
        while source.heldToggleCount > 0 { source.releaseToggle() }
        await settle()
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        clock.advance(by: TickMoment.confirmationGrace)
        await settle()
        observation.cancel()
        observation = nil
        model = nil
    }

    func testATickLooksDoneAtOnceAndIsWrittenAfterTheDelay() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        XCTAssertTrue(model.isShownPickedUp(model.items[0]))
        XCTAssertTrue(source.toggled.isEmpty)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true])
    }

    func testAPendingRowStaysInItsSection() async {
        await show([TestData.storedItem("a"), TestData.storedItem("b")])
        model.tick("a")
        XCTAssertEqual(model.activeItems.map(\.id), ["a", "b"])
        XCTAssertEqual(model.pickedUpCount, 0)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        await show([TestData.storedItem("a", isPickedUp: true), TestData.storedItem("b")])
        XCTAssertEqual(model.completedItems.map(\.id), ["a"])
        XCTAssertFalse(model.hasPendingTicks)
    }

    func testTwoQuickTicksLeaveTheRowWhereItWasAndWriteBoth() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        await show([TestData.storedItem("a", isPickedUp: true)])    // the first write shows up late
        XCTAssertEqual(model.activeItems.map(\.id), ["a"], "the row never visits Completed")
        XCTAssertFalse(model.isShownPickedUp(model.items[0]))
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true, false])
    }

    func testOverlappingTicksAreWrittenOneAtATime() async {
        source.holdsToggles = true
        await show([TestData.storedItem("a")])
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        model.tick("a")
        await settle()
        XCTAssertEqual(source.toggled.count, 1, "the second write waits for the first")
        source.releaseToggle()
        await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true, false])
        source.releaseToggle()
    }

    func testAFailedTickShowsTheErrorAndTheStoredValue() async {
        await show([TestData.storedItem("a")])
        source.toggleResult = .failure(.unknown())
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertFalse(model.isShownPickedUp(model.items[0]))
        XCTAssertFalse(model.hasPendingTicks)
    }

    func testASavedTickIsReportedOnceWithItsNewValue() async {
        source.holdsToggles = true
        await show([TestData.storedItem("a")])
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(source.toggled.count, 1)
        XCTAssertEqual(analytics.toggles, [], "nothing is saved yet")
        source.releaseToggle()
        await settle()
        XCTAssertEqual(analytics.toggles, [.init(listId: "L1", isPickedUp: true)])
    }

    func testAFailedTickIsNotReported() async {
        await show([TestData.storedItem("a")])
        source.toggleResult = .failure(.unknown())
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(source.toggled.count, 1)
        XCTAssertEqual(analytics.toggles, [])
    }

    func testLeavingTheScreenStillSavesTheTick() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        observation.cancel()
        model = nil                     // the screen is popped
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true])
    }

    func testARowStillHoldingTheItemFromBeforeItsTickKeepsTheTickedLook() async {
        await show([TestData.storedItem("a")])
        let stale = model.items[0]
        await tickAndConfirm("a", isPickedUp: true)
        XCTAssertFalse(model.hasPendingTicks)
        XCTAssertTrue(model.isShownPickedUp(stale))
    }

    func testARowStillHoldingTheItemFromBeforeItsUntickKeepsTheUntickedLook() async {
        await show([TestData.storedItem("a", isPickedUp: true)])
        let stale = model.items[0]
        await tickAndConfirm("a", isPickedUp: false)
        XCTAssertFalse(model.hasPendingTicks)
        XCTAssertFalse(model.isShownPickedUp(stale))
    }

    func testAnItemTheListDoesNotHoldShowsItsOwnValue() async {
        await show([TestData.storedItem("a")])
        XCTAssertTrue(model.isShownPickedUp(ShoppingItem(TestData.storedItem("gone", isPickedUp: true))))
        XCTAssertFalse(model.isShownPickedUp(ShoppingItem(TestData.storedItem("gone"))))
    }

    func testFinishingAListCelebratesWhenTheTickSettlesNotBefore() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        XCTAssertEqual(model.completionCount, 0)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        await show([TestData.storedItem("a", isPickedUp: true)])
        XCTAssertEqual(model.completionCount, 1)
    }

    func testDeletingAnItemDropsItsPendingTick() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        await model.delete("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        XCTAssertTrue(source.toggled.isEmpty)
        XCTAssertEqual(source.deleted, ["a"])
    }

    func testAFailedDeleteLeavesTheRowShowingTheStoredValue() async {
        source.deleteResult = .failure(.unknown())
        await show([TestData.storedItem("a")])
        model.tick("a")
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        await show([TestData.storedItem("a", isPickedUp: true)])
        XCTAssertEqual(model.activeItems.map(\.id), ["a"])
        await model.delete("a")
        XCTAssertEqual(model.completedItems.map(\.id), ["a"])
        XCTAssertTrue(model.isShownPickedUp(model.items[0]))
        XCTAssertFalse(model.hasPendingTicks)
    }

    func testAPendingTickDoesNotKeepTheViewModelAlive() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        weak let popped = model
        observation.cancel()
        await observation.value
        model = nil
        XCTAssertNil(popped)
        XCTAssertNotNil(ticks, "the tick itself is still pending")
    }

    private func tickAndConfirm(_ id: String, isPickedUp: Bool) async {
        model.tick(id)
        clock.advance(by: TickMoment.settleDelay)
        await settle()
        await show([TestData.storedItem(id, isPickedUp: isPickedUp)])
    }

    /// The database emits `items`; returns once the view model has them.
    private func show(_ items: [StoredShoppingItem], file: StaticString = #filePath, line: UInt = #line) async {
        source.send(items)
        await listDetailEventually("items never reached the view model", file: file, line: line) {
            model.storedItems == items
        }
    }

    private func settle(file: StaticString = #filePath, line: UInt = #line) async {
        await settleTicks({ [ticks].compactMap { $0 } }, on: clock, heldWrites: { source.heldToggleCount },
                          file: file, line: line)
    }
}

/// Records the ticks reported; the other events don't matter here.
private final class ToggleRecordingAnalytics: ListDetailAnalytics {
    struct Toggle: Equatable {
        let listId: String
        let isPickedUp: Bool
    }

    private(set) var toggles: [Toggle] = []

    func itemToggled(inList listId: String, isPickedUp: Bool) {
        toggles.append(Toggle(listId: listId, isPickedUp: isPickedUp))
    }

    func itemAdded(toList listId: String, categoryId: String?) {}
    func voiceItemsAdded(toList listId: String, categoryIds: [String?]) {}
    func itemEdited(inList listId: String, fromCategoryId: String?, toCategoryId: String?) {}
    func listCompleted(itemCount: Int) {}
    func shareCodeShown(forList listId: String) {}
    func shareCodeCopied() {}
}
