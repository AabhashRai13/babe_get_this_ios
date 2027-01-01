import SwiftUI
import XCTest
@testable import BabeGetThis

/// An invalid edit writes nothing. The Android `onEdit` ports are in `ShoppingItemsViewModelTests`.
@MainActor
final class ItemEditTests: XCTestCase {
    func testEditWithAnInvalidDraftWritesNothing() async {
        let source = FakeListDetailItemsSource()
        let vm = ListDetailViewModel(listId: "L1", source: source,
                                     analytics: NoopListDetailAnalytics(), haptics: RecordingHapticPlayer())
        let observation = Task { await vm.observeItems() }
        defer { observation.cancel() }
        source.send([TestData.storedItem("a")])
        await listDetailEventually { vm.items.count == 1 }

        var draft = ItemDraft(editing: vm.items[0])
        draft.quantity = "  "
        let saved = await vm.edit("a", with: draft)
        XCTAssertFalse(saved)
        XCTAssertTrue(source.updated.isEmpty)
    }
}

/// Swipe right ticks or unticks, swipe left deletes, a tap opens the editor.
@MainActor
final class ItemCardTests: XCTestCase {
    func testSwipeRightTogglesPickedUp() async {
        let source = FakeListDetailItemsSource()
        let haptics = RecordingHapticPlayer()
        let clock = ManualClock()
        let vm = ListDetailViewModel(listId: "L1", source: source,
                                     analytics: NoopListDetailAnalytics(), haptics: haptics, clock: clock)
        let observation = Task { await vm.observeItems() }
        defer { observation.cancel() }
        source.send([TestData.storedItem("a")])
        await listDetailEventually { vm.items.count == 1 }

        // The same construction the screen's itemRow uses.
        let item = vm.items[0]
        let controller = ItemCardActions.forItem(item, in: vm, onEdit: {}, onDelete: {})
            .card(isPickedUp: vm.isShownPickedUp(item), haptics: haptics) { EmptyView() }
            .controller
        XCTAssertTrue(controller.isAllowed(.towardTrailing))

        // A drag past the 56pt threshold, released slowly.
        controller.end(translation: 80, velocity: 0)
        clock.advance(by: TickMoment.settleDelay)
        await listDetailEventually { source.toggled.count == 1 }
        XCTAssertEqual(source.toggled.first?.itemId, "a")
        XCTAssertEqual(source.toggled.first?.isPickedUp, true)
    }

    func testShortSwipeRightDoesNothing() {
        var toggles = 0
        let actions = ItemCardActions(onToggle: { toggles += 1 }, onEdit: {}, onDelete: {})
        actions.card(isPickedUp: false, haptics: RecordingHapticPlayer()) { EmptyView() }
            .controller.end(translation: 30, velocity: 0)
        XCTAssertEqual(toggles, 0)
    }

    func testSwipeLeftDeletesWithoutToggling() {
        var toggles = 0
        var deletes = 0
        let actions = ItemCardActions(onToggle: { toggles += 1 }, onEdit: {}, onDelete: { deletes += 1 })
        actions.card(isPickedUp: false, haptics: RecordingHapticPlayer()) { EmptyView() }
            .controller.end(translation: -80, velocity: 0)
        XCTAssertEqual(deletes, 1)
        XCTAssertEqual(toggles, 0)
    }

    func testTogglingAPickedUpItemUnticksIt() async {
        let source = FakeListDetailItemsSource()
        let clock = ManualClock()
        let vm = ListDetailViewModel(listId: "L1", source: source,
                                     analytics: NoopListDetailAnalytics(), haptics: RecordingHapticPlayer(), clock: clock)
        let observation = Task { await vm.observeItems() }
        defer { observation.cancel() }
        source.send([TestData.storedItem("a", isPickedUp: true)])
        await listDetailEventually { vm.items.count == 1 }

        await vm.tickAndFinish("a", on: clock)
        XCTAssertEqual(source.toggled.first?.isPickedUp, false)
    }

    func testTheCardShowsTheLookItIsGivenNotTheStoredValue() throws {
        let milk = ShoppingItem(id: "a", name: "Milk", quantity: "1")
        let hosted = HostedView(ItemCardView(item: milk, isPickedUp: true, onTick: {}))
        XCTAssertNotNil(hosted.element(labelled: String(localized: .itemMarkNamedNotPickedUp("Milk"))))
    }

    func testTheTickCircleCallsOnTickOnce() throws {
        var ticks = 0
        let milk = ShoppingItem(id: "a", name: "Milk", quantity: "1")
        let hosted = HostedView(ItemCardView(item: milk, isPickedUp: false, onTick: { ticks += 1 }))
        let circle = try XCTUnwrap(hosted.element(labelled: String(localized: .itemMarkNamedPickedUp("Milk"))))
        XCTAssertTrue(circle.accessibilityActivate())
        XCTAssertEqual(ticks, 1)
    }

    func testTheSwipeRightActionIsNamedForTheLookItIsGiven() throws {
        let actions = ItemCardActions(onToggle: {}, onEdit: {}, onDelete: {})
        let hosted = HostedView(actions.card(isPickedUp: true, haptics: RecordingHapticPlayer()) { Text("Milk") })
        let names = try XCTUnwrap(hosted.element(labelled: "Milk")).accessibilityCustomActions?.map(\.name)
        XCTAssertEqual(names, [String(localized: .actionDelete), String(localized: .itemMarkNotPickedUp)])
    }
}

/// Port of the counter cases of Android's `AddItemDialog`: `n/limit` shows once the field is at its limit.
final class ItemDraftTests: XCTestCase {
    func testCounterShowsAtTheLimit() {
        var draft = ItemDraft()
        draft.name = String(repeating: "a", count: ItemDraft.nameLimit - 1)
        draft.note = String(repeating: "b", count: ItemDraft.noteLimit)
        draft.shop = String(repeating: "c", count: ItemDraft.shopLimit)
        XCTAssertNil(draft.nameCounter)
        XCTAssertEqual(draft.noteCounter, "80/80")
        XCTAssertEqual(draft.shopCounter, "40/40")

        draft.name += "a"
        XCTAssertEqual(draft.nameCounter, "60/60")
    }

    func testCounterIsHiddenBelowTheLimit() {
        var draft = ItemDraft()
        XCTAssertNil(draft.nameCounter)
        XCTAssertNil(draft.noteCounter)
        XCTAssertNil(draft.shopCounter)
        draft.note = "short"
        XCTAssertNil(draft.noteCounter)
    }
}
