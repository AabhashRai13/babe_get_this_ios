import GRDB
import SwiftUI
import XCTest
@testable import BabeGetThis

/// The hint and the suggestions as the list's screen shows them.
@MainActor
final class GotThisScreenTests: XCTestCase {
    private var app: AppHost!
    private let prefs = FakeGotThisPrefs()

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    private func open(_ records: [any GotThisSeed]) async throws -> AppDatabase {
        let database = try AppDatabase.inMemory()
        try await database.insert([TestData.listEntity(id: "L1")] + records)
        let container = AppContainer(config: .preview, authState: authStateFor(nil), database: database,
                                     ownership: FakeListOwnershipStore(), gotThisPrefs: prefs)
        let list = ShoppingListSummary(id: "L1", name: "Weekly", totalItems: 0, pickedUpItems: 0, createdAt: .now)
        app = try await AppHost(hosting: NavigationStack { ListDetailPlaceholderView(list: list) }.environment(container))
        return database
    }

    private func bought(_ name: String, daysAgo: Int...) -> [PurchaseRecord] {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        return daysAgo.map {
            TestData.purchase("\(name)-\($0)", accountId: nil, itemKey: ItemKey.of(name), name: name,
                              categoryId: "cat-dairy-eggs", boughtAt: now - Int64($0) * GotThisTestTime.day)
        }
    }

    private func itemNames(_ database: AppDatabase) async throws -> [String] {
        try await database.items.itemsByListId("L1").map(\.name)
    }

    func testAHintIsReadUnderItsItem() async throws {
        _ = try await open([TestData.itemEntity(id: "i1", listId: "L1", name: "Milk")] + bought("Milk", daysAgo: 3))
        await app.waitFor("Bought 3 days ago")
    }

    func testTheRowShowsOnAnEmptyListAndAChipAddsItsItem() async throws {
        let database = try await open(bought("Eggs", daysAgo: 21, 14, 7))
        await app.waitFor("Usually bought around now")
        await app.waitFor(String(localized: .shoppingItemsAddFirstButton))

        try await app.tap("Add Eggs")

        await app.waitUntil("the chip stayed") { app.element("Add Eggs") == nil }
        let items = try await database.items.itemsByListId("L1")
        XCTAssertEqual(items.map(\.name), ["Eggs"])
        XCTAssertEqual(items.map(\.quantity), ["1"])
        XCTAssertEqual(items.map(\.categoryId), ["cat-dairy-eggs"])
    }

    func testAddingAUsualToAFinishedListMakesItUnfinished() async throws {
        let database = try await open([TestData.itemEntity(id: "i1", listId: "L1", name: "Bread", isPickedUp: true)]
                                      + bought("Eggs", daysAgo: 21, 14, 7))
        try await app.tap("Add Eggs")
        await app.waitUntil("the chip stayed in \(visibleRowLabels)") { !visibleRowLabels.contains("Add Eggs") }
        await app.waitUntil("the item never appeared in \(visibleRowLabels)") { visibleRowLabels.contains("Eggs") }
        let lists = try await database.lists.listsWithItemCount(accountId: nil)
        XCTAssertEqual(lists.map(\.itemCount), [2])
        XCTAssertEqual(lists.map(\.completedItemCount), [1])
    }

    /// The list keeps rows it no longer shows for reuse, and those must not count.
    private var visibleRowLabels: [String] {
        func lists(in view: UIView) -> [UICollectionView] {
            ((view as? UICollectionView).map { [$0] } ?? []) + view.subviews.flatMap(lists)
        }
        return lists(in: app.window).flatMap(\.visibleCells).flatMap { HostedView.elements(under: $0) }.compactMap(\.accessibilityLabel)
    }

    func testNotNowTakesTheRowAway() async throws {
        _ = try await open(bought("Eggs", daysAgo: 21, 14, 7))
        try await app.tap("Not now")
        await app.waitUntil("the row stayed") { app.element("Usually bought around now") == nil }
    }

    /// The card's own action must not replace the hint's.
    func testVoiceOverReachesTheHintAndItDoesNotOpenTheEditor() throws {
        var edits = 0
        let hosted = HostedView(ItemCardView(
            item: ShoppingItem(id: "i1", name: "Milk", quantity: "1"), isPickedUp: false, onTick: {}, onEdit: { edits += 1 },
            boughtHint: BoughtHintMenu(daysAgo: 3, onRemove: {}, onMute: {})))
        let hint = try XCTUnwrap(hosted.element(labelled: "Bought 3 days ago"), "labels: \(hosted.labels)")
        XCTAssertTrue(hint.accessibilityTraits.contains(.button))
        _ = hint.accessibilityActivate()
        XCTAssertEqual(edits, 0)
        try hosted.activateLast("Milk")
        XCTAssertEqual(edits, 1, "the rest of the card still opens the editor")
    }

    func testAHintsWordsFollowItsAge() {
        XCTAssertEqual(BoughtHintMenu.text(daysAgo: 0), "Bought today")
        XCTAssertEqual(BoughtHintMenu.text(daysAgo: 1), "Bought yesterday")
        XCTAssertEqual(BoughtHintMenu.text(daysAgo: 3), "Bought 3 days ago")
    }

    /// Side by side while they fit; at the largest text size each needs a line of its own.
    func testChipsWrapRatherThanRunOffTheScreen() {
        let chips = ["Eggs", "Milk", "Bread", "Bananas"].map { UsualItem(canonicalKey: $0, name: $0, categoryId: nil, daysOverdue: 0) }
        func row(_ textSize: DynamicTypeSize) -> CGSize {
            let host = UIHostingController(rootView: UsualsRow(
                state: UsualsState(chips: chips, more: 2), onAdd: { _ in }, onExpand: {}, onNotNow: {}, onHeadsUp: nil)
                .dynamicTypeSize(textSize))
            return host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
        }
        XCTAssertLessThanOrEqual(row(.large).width, 320)
        XCTAssertLessThanOrEqual(row(.accessibility5).width, 320)
        XCTAssertGreaterThan(row(.accessibility5).height, row(.large).height * 2)
    }
}

typealias GotThisSeed = PersistableRecord & Sendable
