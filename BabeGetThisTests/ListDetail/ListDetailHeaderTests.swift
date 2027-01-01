import SwiftUI
import XCTest
@testable import BabeGetThis

@MainActor
final class ListDetailHeaderTests: XCTestCase {
    private let accent = ListAccent(listId: "a")
    private let longName = "Groceries for the long weekend away!!!!!"      // 40 characters, the name limit

    func testTheNameIsAHeader() throws {
        let hosted = HostedView(ListDetailHeaderView(name: "Sunday Roast", accent: accent))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: "Sunday Roast")).accessibilityTraits.contains(.header))
    }

    func testVisibilityFollowsTheTitlesBottomEdge() {
        XCTAssertTrue(HeaderVisibility.isVisible(titleMaxY: 140, barMaxY: 100))
        XCTAssertFalse(HeaderVisibility.isVisible(titleMaxY: 100, barMaxY: 100))
        XCTAssertFalse(HeaderVisibility.isVisible(titleMaxY: 60, barMaxY: 100))
    }

    func testNamesAreCappedAtThreeLinesOnlyAtStandardSizes() {
        XCTAssertEqual(DynamicTypeSize.xxxLarge.titleLineLimit, 3)
        XCTAssertNil(DynamicTypeSize.accessibility1.titleLineLimit)
    }

    /// The header grows by exactly what the unlimited title text grows by, so no line is cut.
    func testALongNameIsLaidOutInFullAtTheLargestSize() {
        func header(_ name: String) -> CGFloat {
            size(of: ListDetailHeaderView(name: name, accent: accent), at: .accessibility5).height
        }
        func title(_ name: String) -> CGFloat {
            size(of: Text(name).font(.title.bold()), at: .accessibility5).height
        }
        XCTAssertGreaterThan(title(longName), 3 * title("Food"), "the long name needs more than three lines here")
        XCTAssertEqual(header(longName) - header("Food"), title(longName) - title("Food"), accuracy: 1)
    }

    // MARK: - On the screen

    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTheBarTitleShowsOnlyWhileTheLargeOneIsUnderTheBar() async throws {
        let list = try await hostALongList()
        let bar = try XCTUnwrap(Self.first(UINavigationBar.self, in: app.window))
        let top = list.contentOffset.y
        let distanceToTheBar = try titleBottom(in: list) - bar.convert(bar.bounds, to: nil).maxY
        XCTAssertNil(app.element(listName, in: bar))

        for distance in [distanceToTheBar - 2, distanceToTheBar + 2, distanceToTheBar - 2] {
            list.contentOffset.y = top + distance
            let shows = distance > distanceToTheBar
            await app.waitUntil("scrolled \(distance), only the \(shows ? "bar" : "large") title should be there") {
                (app.element(listName, in: bar) != nil) == shows && (app.element(listName, in: list) == nil) == shows
            }
        }
    }

    func testTheBarTitleHidesAgainAfterTheHeaderRowWasRecycled() async throws {
        let list = try await hostALongList()
        let bar = try XCTUnwrap(Self.first(UINavigationBar.self, in: app.window))
        let top = list.contentOffset.y

        list.contentOffset.y = list.contentSize.height - list.bounds.height
        await app.waitUntil("the bar title never showed") { app.element(listName, in: bar) != nil }
        await app.waitUntil("the header row was never recycled") {
            !list.indexPathsForVisibleItems.contains(IndexPath(item: 0, section: 0))
        }

        list.contentOffset.y = top
        await app.waitUntil("the large title never took over again") {
            app.element(listName, in: bar) == nil && app.element(listName, in: list) != nil
        }
    }

    func testTheBarTitleStaysHiddenWhenTheLastItemGoes() async throws {
        let container = AppContainer.preview
        let list = try await hostAList(of: 1, named: listName, in: container)
        let bar = try XCTUnwrap(Self.first(UINavigationBar.self, in: app.window))

        _ = try await container.itemRepository.deleteItem(itemId: "seeded-item-0")
        await app.waitFor(String(localized: .shoppingItemsAddFirstButton))
        await app.waitUntil("the list never left") { list.window == nil }

        XCTAssertNil(app.element(listName, in: bar))
        XCTAssertNotNil(app.element(listName))
    }

    func testAnEmptyListScrollsUnderALongNameAtTheLargestSize() async throws {
        let empty = ShoppingListSummary(id: "empty", name: longName, totalItems: 0, pickedUpItems: 0, createdAt: .now)
        app = try await AppHost(hosting: NavigationStack { ListDetailPlaceholderView(list: empty) }
            .environment(AppContainer.preview).environment(\.dynamicTypeSize, .accessibility5))
        await app.waitUntil("the empty list never scrolled") {
            guard let screen = Self.first(UIScrollView.self, in: app.window) else { return false }
            return app.element(longName) != nil && screen.contentSize.height > screen.bounds.height
        }

        let bar = try XCTUnwrap(Self.first(UINavigationBar.self, in: app.window))
        XCTAssertNil(app.element(longName, in: bar))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(app.element(longName)).accessibilityFrame.minY,
                                    bar.convert(bar.bounds, to: nil).maxY)
    }

    func testAScrolledEmptyListNamesItselfOnce() async throws {
        let empty = ShoppingListSummary(id: "empty", name: longName, totalItems: 0, pickedUpItems: 0, createdAt: .now)
        // Short enough for the whole title to scroll under the bar.
        app = try await AppHost(hosting: NavigationStack { ListDetailPlaceholderView(list: empty) }
            .frame(height: 400).frame(maxHeight: .infinity, alignment: .top)
            .environment(AppContainer.preview).environment(\.dynamicTypeSize, .accessibility5))
        await app.waitFor(String(localized: .shoppingItemsAddFirstButton))
        let screen = try XCTUnwrap(Self.first(UIScrollView.self, in: app.window))
        let bar = try XCTUnwrap(Self.first(UINavigationBar.self, in: app.window))
        XCTAssertEqual(HostedView.elements(under: screen).first?.accessibilityLabel, longName, "in \(app.labels)")

        screen.contentOffset.y = screen.contentSize.height - screen.bounds.height

        await app.waitUntil("the bar title never showed") { app.element(longName, in: bar) != nil }
        await app.waitUntil("expected one title in \(app.labels)") {
            app.labels.filter { $0 == longName }.count == 1
        }
    }

    func testTheHeadersTileIsNotAnnounced() async throws {
        let list = try await hostALongList()
        let header = try XCTUnwrap(HostedView.elements(under: list).first)
        XCTAssertEqual(header.accessibilityLabel, listName, "in \(app.labels)")
        XCTAssertTrue(header.accessibilityTraits.contains(.header))
    }

    func testTheNameShowsOnceWhenTheItemsCannotBeRead() async throws {
        let container = AppContainer.preview
        let source = FakeListDetailItemsSource()
        source.readError = .database()
        let items = ListDetailViewModel(listId: "unread", source: source, analytics: NoopListDetailAnalytics())
        let summary = ShoppingListSummary(id: "unread", name: listName, totalItems: 0, pickedUpItems: 0, createdAt: .now)
        let screen = ListDetailScreen(
            list: summary,
            models: ListDetailModels(items: items, shareLive: container.makeListDetailModels(forList: "unread").shareLive),
            authState: { .loading }, makeVoiceViewModel: { container.makeVoiceCaptureViewModel() },
            leaveCleaner: container.listRepository)
        app = try await AppHost(hosting: NavigationStack { screen }.environment(container))

        await app.waitUntil("the read never failed") { items.errorMessage != nil }
        await app.waitUntil("expected one title in \(app.labels)") { app.labels.filter { $0 == listName }.count == 1 }
        XCTAssertFalse(items.hasLoaded)
        XCTAssertNil(app.element(String(localized: .shoppingItemsAddFirstButton)))
    }

    /// Worked out from the row: the title's accessibility frame is its whole cell. The title is
    /// centred beside the taller tile.
    private func titleBottom(in list: UICollectionView) throws -> CGFloat {
        let row = try XCTUnwrap(list.cellForItem(at: IndexPath(item: 0, section: 0)))
        let header = size(of: ListDetailHeaderView(name: listName, accent: accent), at: .large).height
        let title = size(of: Text(listName).font(.title.bold()), at: .large).height
        return row.convert(row.bounds, to: nil).minY + (header + title) / 2
    }

    private let listName = "Weekly"

    private func hostALongList() async throws -> UICollectionView {
        try await hostAList(of: 40, named: listName, in: AppContainer.preview)
    }

    private func hostAList(of itemCount: Int, named name: String,
                           in container: AppContainer) async throws -> UICollectionView {
        let summary = ShoppingListSummary(id: "seeded", name: name, totalItems: itemCount, pickedUpItems: 0,
                                          createdAt: .now)
        try SampleListSeeder.seed(container.database, lists: [summary])
        app = try await AppHost(hosting: NavigationStack { ListDetailPlaceholderView(list: summary) }
            .environment(container))
        await app.waitUntil("the list never appeared") {
            guard let list = Self.first(UICollectionView.self, in: app.window) else { return false }
            return app.element(name, in: list) != nil && Self.restsUnderTheBar(list)
        }
        return try XCTUnwrap(Self.first(UICollectionView.self, in: app.window))
    }

    private static func restsUnderTheBar(_ list: UICollectionView) -> Bool {
        list.adjustedContentInset.top > 0 && list.contentOffset.y == -list.adjustedContentInset.top
    }

    private static func first<Found: UIView>(_ type: Found.Type, in view: UIView) -> Found? {
        if let found = view as? Found { return found }
        return view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }
}
