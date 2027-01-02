import Foundation
import Observation

/// What the list detail screen needs from `ShoppingItemRepository`. A seam so tests can
/// make a write fail; the app passes the repository itself.
protocol ListDetailItemsSource: Sendable {
    func itemsByListId(_ listId: String) -> AsyncThrowingStream<[StoredShoppingItem], any Error>
    func addItem(listId: String, name: String, quantity: String, categoryId: String?, shop: String?,
                 note: String?) async throws -> Result<String, AppError>
    func togglePickedUp(itemId: String, isPickedUp: Bool) async throws -> Result<TickResult?, AppError>
    func updateItem(_ item: StoredShoppingItem) async throws -> Result<Void, AppError>
    func deleteItem(itemId: String) async throws -> Result<Void, AppError>
    func restoreItem(_ item: StoredShoppingItem) async throws -> Result<Void, AppError>
}

extension ShoppingItemRepository: ListDetailItemsSource {}

/// State of the list detail screen (Android `ShoppingItemsViewModel`): the list's items,
/// observed live from the database, and the writes that go through the item repository.
/// iOS leaves out Android's lock and reminder parts; sharing lives in `ShareLiveViewModel`, and what Got This
/// shows in `GotThisViewModel`.
@MainActor
@Observable
final class ListDetailViewModel {
    /// How long the "<name> deleted" / Undo snackbar stays up: Android's
    /// `SnackbarDuration.Short`, which is 4 s in Material 3.
    static let undoSnackbarDuration: Duration = .seconds(4)

    let listId: String
    private let source: any ListDetailItemsSource
    private let haptics: any HapticPlaying
    private let analytics: any ListDetailAnalytics
    private let clock: any Clock<Duration>
    private let hintOutcomes: any HintOutcomeRecording
    @ObservationIgnored private(set) lazy var ticks = makeTicks()

    /// The latest rows from the database, and the screen state derived from them once per emission.
    private(set) var storedItems: [StoredShoppingItem] = []
    private(set) var content = ListDetailContent(items: [])
    /// False until the database has answered, so an unloaded list doesn't flash the empty state.
    private(set) var hasLoaded = false
    /// The most recent delete, kept until a restore succeeds so a failed undo can be retried.
    private(set) var pendingUndo: StoredShoppingItem?
    /// Whether the "<name> deleted" / Undo snackbar is up.
    private(set) var isOfferingUndo = false
    /// A failed write or read, shown as a snackbar (Android `errorMessage`).
    var errorMessage: String?
    /// How many times the list went from not finished to finished (Android `ListJustCompleted`).
    private(set) var completionCount = 0
    /// nil until the first emission: opening an already-finished list must not celebrate.
    @ObservationIgnored private var wasAllDone: Bool?

    init(listId: String, source: any ListDetailItemsSource, analytics: any ListDetailAnalytics,
         haptics: any HapticPlaying = SystemHapticPlayer(), clock: any Clock<Duration> = ContinuousClock(),
         hintOutcomes: any HintOutcomeRecording = NoHintOutcomes()) {
        self.listId = listId
        self.source = source
        self.analytics = analytics
        self.haptics = haptics
        self.clock = clock
        self.hintOutcomes = hintOutcomes
    }

    // MARK: Derived state

    var items: [ShoppingItem] { content.items }
    var sortedItems: [ShoppingItem] { content.sortedItems }
    var activeItems: [ShoppingItem] { content.activeItems }
    var completedItems: [ShoppingItem] { content.completedItems }
    var activeGroups: [ShopGroup] { content.activeGroups }
    var isEmpty: Bool { content.items.isEmpty }
    var totalCount: Int { content.items.count }
    var pickedUpCount: Int { content.completedItems.count }
    var progress: Double { totalCount == 0 ? 0 : Double(pickedUpCount) / Double(totalCount) }
    var percent: Int { Int(progress * 100) }
    var isAllDone: Bool { totalCount > 0 && pickedUpCount == totalCount }

    var hasPendingTicks: Bool { !ticks.moments.isEmpty }

    /// How the row looks. While its tick is pending, `item.isPickedUp` only says which section it is in.
    /// A row fading out of its section still holds the item from before the tick, so the stored row decides.
    func isShownPickedUp(_ item: ShoppingItem) -> Bool {
        let storedItem = storedItems.first { $0.id == item.id }
        return ticks.shown(item.id, stored: storedItem?.isPickedUp ?? item.isPickedUp)
    }

    /// Snackbar copy for the pending delete (Android `snackbar_deleted`, "%1$s deleted").
    var undoMessage: String? {
        guard isOfferingUndo, let pendingUndo else { return nil }
        return String(localized: .snackbarDeleted(pendingUndo.name))
    }

    /// The no-shop group gets a "General" header only when other shops exist.
    func showsShopHeader(_ group: ShopGroup) -> Bool {
        content.showsShopHeader(group)
    }

    // MARK: Observation

    /// Follows the list's items until the calling task is cancelled (the screen's `.task`).
    func observeItems() async {
        do {
            for try await rows in source.itemsByListId(listId) {
                apply(rows)
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private func apply(_ rows: [StoredShoppingItem]) {
        // Before the rows are in place, so ticks confirmed together also move together.
        ticks.storeChanged(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.isPickedUp) }))
        storedItems = rows
        rebuildContent()
        hasLoaded = true
    }

    private func rebuildContent() {
        content = ListDetailContent(items: storedItems.map(placedItem))
        celebrateIfJustFinished()
    }

    private func placedItem(_ stored: StoredShoppingItem) -> ShoppingItem {
        var item = ShoppingItem(stored)
        item.isPickedUp = ticks.placement(stored.id, stored: stored.isPickedUp)
        return item
    }

    private func celebrateIfJustFinished() {
        // Only the transition counts, including deleting the last unticked item.
        if wasAllDone == false && isAllDone {
            completionCount += 1
            haptics.play(.success)
            // The transition only, so re-opening a finished list doesn't report another trip.
            analytics.listCompleted(itemCount: totalCount)
        }
        wasAllDone = isAllDone
    }

    // MARK: Ticks

    /// Flips the row's look at once; the write follows when the tick settles.
    func tick(_ id: String) {
        guard let item = storedItems.first(where: { $0.id == id }) else { return }
        ticks.tap(id, stored: item.isPickedUp)
    }

    /// Everything a write needs is captured strongly and the view model weakly, so a pending
    /// tick is still saved after the screen is gone.
    private func makeTicks() -> TickWrites {
        TickWrites(
            clock: clock,
            write: { [weak self, source, analytics, hintOutcomes, listId] itemId, isPickedUp in
                var tick: TickResult?
                let saved = await Self.attempt(
                    { try await source.togglePickedUp(itemId: itemId, isPickedUp: isPickedUp) },
                    onSuccess: { tick = $0 },
                    onFailure: { self?.errorMessage = $0 })
                guard saved else { return false }
                analytics.itemToggled(inList: listId, isPickedUp: isPickedUp)
                if isPickedUp { await hintOutcomes.itemTicked(itemId, tick) }
                return true
            },
            onMomentEnded: { [weak self] _ in self?.rebuildContent() })
    }

    private func dropTick(of id: String) {
        guard ticks.moments[id] != nil else { return }
        ticks.cancel(id)
        rebuildContent()
    }

    // MARK: Actions

    func delete(_ id: String) async {
        // Cached before deleting so Undo can restore it.
        let item = storedItems.first { $0.id == id }
        dropTick(of: id)
        guard await run({ try await source.deleteItem(itemId: id) }) else { return }
        await hintOutcomes.itemDeleted(id)
        // Only offer Undo when there is something to restore.
        guard let item else { return }
        pendingUndo = item
        isOfferingUndo = true
    }

    /// The cache is cleared only once the item is safely back, so a failed restore can be retried.
    func undoDelete() async {
        guard let item = pendingUndo else { return }
        isOfferingUndo = false
        guard await run({ try await source.restoreItem(item) }) else { return }
        if pendingUndo?.id == item.id { pendingUndo = nil }
    }

    /// The snackbar timed out: the delete is final.
    func dismissUndo() {
        isOfferingUndo = false
        pendingUndo = nil
    }

    /// Adds the item when the draft is valid. Returns whether it was saved; on failure the
    /// error shows and the sheet stays open.
    func add(_ draft: ItemDraft) async -> Bool {
        guard draft.isValid else { return false }
        let shop = draft.shop.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = await run {
            try await source.addItem(
                listId: listId,
                name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                quantity: draft.quantity.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryId: draft.categoryId,
                shop: shop.isEmpty ? nil : shop,
                note: note.isEmpty ? nil : note)
        }
        if saved { analytics.itemAdded(toList: listId, categoryId: draft.categoryId) }
        return saved
    }

    /// Adds something usually bought, as it was last bought.
    func addUsual(_ item: UsualItem) async -> Bool {
        let saved = await run {
            try await source.addItem(listId: listId, name: item.name, quantity: "1", categoryId: item.categoryId,
                                     shop: nil, note: nil)
        }
        if saved { analytics.itemAdded(toList: listId, categoryId: item.categoryId) }
        return saved
    }

    /// Saves an edit from the dialog (Android `onEdit`). Only the dialog's fields change: the
    /// stored row keeps its id, list, created time and picked-up state. Returns whether it was saved.
    func edit(_ id: String, with draft: ItemDraft) async -> Bool {
        guard draft.isValid else { return false }
        guard var item = storedItems.first(where: { $0.id == id }) else {
            errorMessage = String(localized: .errorItemGone)
            return false
        }
        let previousCategoryId = item.categoryId
        let shop = draft.shop.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        item.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.quantity = draft.quantity.trimmingCharacters(in: .whitespacesAndNewlines)
        item.categoryId = draft.categoryId
        item.categoryName = nil
        item.shop = shop.isEmpty ? nil : shop
        item.note = note.isEmpty ? nil : note
        let updated = item
        guard await run({ try await source.updateItem(updated) }) else { return false }
        analytics.itemEdited(inList: listId, fromCategoryId: previousCategoryId, toCategoryId: updated.categoryId)
        return true
    }

    /// The voice sheet's persist step for this list (Android `addItemsWithVoice`): saves the
    /// drafts, then reports them. The lists' voice path reports the same events.
    func addItemsWithVoice(_ drafts: [ItemDraft], using repository: any ListItemsAdding) async
        -> Result<String, VoiceError> {
        let result = await saveVoiceDrafts(drafts, intoList: listId, using: repository)
        if case .success = result {
            analytics.voiceItemsAdded(toList: listId, categoryIds: drafts.map(\.categoryId))
        }
        return result
    }

    /// Runs a repository write; a failure becomes `errorMessage`. Returns whether it succeeded.
    private func run<T>(_ write: () async throws -> Result<T, AppError>) async -> Bool {
        await Self.attempt(write, onFailure: { errorMessage = $0 })
    }

    private static func attempt<T>(_ write: () async throws -> Result<T, AppError>,
                                   onSuccess: (T) -> Void = { _ in },
                                   onFailure: (String) -> Void) async -> Bool {
        do {
            switch try await write() {
            case .success(let value):
                onSuccess(value)
                return true
            case .failure(let error):
                onFailure(error.message)
                return false
            }
        } catch {
            // Only cancellation reaches here (safeCall maps everything else).
            return false
        }
    }

    private static func message(for error: any Error) -> String {
        SafeCall.map(error, onUnauthorized: { .unauthorized() }, onClientError: { _ in .unknown() }).message
    }
}

/// The screen's derived state, built once per database emission (Android `ShoppingItemsUiState`).
struct ListDetailContent: Equatable {
    let items: [ShoppingItem]
    /// Items in Android's DAO order (`ShoppingItemDao.getItemsByListId`): shop with nil
    /// last, then category id with nil last, then name.
    let sortedItems: [ShoppingItem]
    let activeItems: [ShoppingItem]
    let completedItems: [ShoppingItem]
    let activeGroups: [ShopGroup]

    init(items: [ShoppingItem]) {
        self.items = items
        sortedItems = items.sorted(by: Self.daoOrder)
        activeItems = sortedItems.filter { !$0.isPickedUp }
        completedItems = sortedItems.filter(\.isPickedUp)
        activeGroups = Self.groups(activeItems)
    }

    /// The no-shop group gets a "General" header only when other shops exist.
    func showsShopHeader(_ group: ShopGroup) -> Bool {
        group.shop != nil || activeGroups.count > 1
    }

    /// Active items grouped by shop, then category (Android `buildActiveSections`).
    /// Shops keep their first-seen order in `activeItems`; categories sort by name,
    /// case-insensitive, with the uncategorized bucket last. Items keep DAO order.
    private static func groups(_ activeItems: [ShoppingItem]) -> [ShopGroup] {
        var shops: [String?] = []
        var byShop: [String?: [ShoppingItem]] = [:]
        for item in activeItems {
            let shop = item.shop.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            if byShop[shop] == nil { shops.append(shop) }
            byShop[shop, default: []].append(item)
        }
        return shops.map { shop in
            let byCategory = Dictionary(grouping: byShop[shop] ?? []) { $0.categoryName }
            let categories = byCategory.keys.sorted(by: Self.namesNilLast).map {
                CategoryGroup(name: $0, items: byCategory[$0] ?? [])
            }
            return ShopGroup(shop: shop, categories: categories)
        }
    }

    private static func daoOrder(_ a: ShoppingItem, _ b: ShoppingItem) -> Bool {
        if (a.shop == nil) != (b.shop == nil) { return b.shop == nil }
        if let x = a.shop, let y = b.shop, x != y { return x < y }
        if (a.categoryId == nil) != (b.categoryId == nil) { return b.categoryId == nil }
        if let x = a.categoryId, let y = b.categoryId, x != y { return x < y }
        return a.name < b.name
    }

    private static func namesNilLast(_ a: String?, _ b: String?) -> Bool {
        switch (a, b) {
        case let (x?, y?): x.caseInsensitiveCompare(y) == .orderedAscending
        case (_?, nil): true
        default: false
        }
    }
}
