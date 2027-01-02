# Got This on iOS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring Android's "Bought 3 days ago" hints and "Running low" suggestions, with one weekly notification, to iOS.

**Architecture:** A tick writes the item, a purchase and an outbox event in one GRDB transaction. `GotThisSync`, called by `SyncEngine`, sends the outbox and pulls the account's purchases. Pure Swift rules judge the history on the phone; one view model per list shows the hints and the suggestions row. The weekly notification is a local one, planned up to 7 evenings ahead and re-planned whenever the history may have changed.

**Tech Stack:** Swift 6, SwiftUI, GRDB, supabase-swift, CryptoKit (MD5), UserNotifications, XCTest. No new package.

**Spec:** `docs/superpowers/specs/2027-01-02-ios-got-this-design.md` (IOS-1 to IOS-9), which builds on Android's `docs/superpowers/specs/2026-11-09-got-this-design.md` (D1–D21, I1–I7). Read both.

## Global Constraints

- Work on `feature/got-this` in the worktree `ios-work/got-this`, cut from `development` at 734b4e9. The PR goes to `development`.
- Android reference: `main` at 4f5953f, **not** `feat/got-this`. The clone under `../android/` is behind and read-only, so read from a bare copy: `git clone --bare https://github.com/AabhashRai13/Babe-get-this.git <scratch>/android-latest.git`, then `git show main:<path>`. `G` = `app/src/main/java/com/babegetthis/android/feature/gotthis`, `GT` = the same path under `app/src/test`.
- "Port `XTest`" means every case of that Android test file, with its values and a Swift name of the same meaning, except the cases named as left out.
- Never `git push` without asking the owner. No `Co-Authored-By` or "Generated with Claude" lines. Never touch the Supabase project `fpzjyusgqdzqituokrwq`: it is production.
- No new or changed file under `supabase/migrations`.
- iOS 17 is the floor. Colours through `AppColors.*`, spacing through `AppMetrics`, no numeric font sizes, no user-facing literals. Copy uses Android's `strings.xml` keys and wording.
- Code reads like a book. Comments only for what the code cannot say.
- Times are epoch milliseconds (`Int64`); ids are lowercase UUID strings; the guest's `accountId` is NULL in `purchases` and `""` in the state tables.
- Telemetry never carries an item name or key, and never breaks a tick or a delete.
- Tests: `./scripts/verify.sh bgt-night-1 -jobs 6 -collect-test-diagnostics never -only-testing:BabeGetThisTests/<Class>`; a pass prints `VERIFY PASS: N tests, 0 failures`. One run at a time per simulator. "Full suite" is the same command without `-only-testing`. Copy `Config/Secrets.xcconfig` from `ios/Config/` first; it is git-ignored.
- Tasks 4 and 5 must ship together: after 4 alone, iOS sends tick times without tick events, and the server then records no purchase.

## Review Focus

1. **First launch after updating, with items already ticked.** They have no tick time. Unticking one neither crashes nor undoes a purchase, and editing one does not invent a tick. Pinned in Tasks 3 and 4.
2. **A double tap: tick, then untick at once.** No live purchase remains, and the server gets an undone event. Pinned in Tasks 4 and 12.
3. **First launch offline.** Nothing shows, ticks are still recorded, and everything appears and is sent once the flag arrives, without a restart. Pinned in Task 6.
4. **A planned notification whose reason is gone**: item ticked, history cleared, switch off, signed out. It is withdrawn. Pinned in Task 10.
5. **Midnight, a time-zone change or a clock change with the list open.** "Bought today" becomes "Bought yesterday" on return, and the notification fires at 18:00 local time. Pinned in Tasks 8 and 10.

## File map

| Folder | Files | Responsibility |
|---|---|---|
| `BabeGetThis/Core/GotThis/Rules/` | `GotThisRules`, `GotThisDays`, `GotThisIds`, `ItemKey`, `ItemGroups`, `ItemJudge`, `ShopDay`, `PurchaseHistory` | Pure rules |
| `BabeGetThis/Core/Database/` | `GotThisRecords`, `PurchaseDao`, `GotThisStateDao` | Tables and queries |
| `BabeGetThis/Core/GotThis/Store/` | `GotThisPrefs`, `TickStore`, `GotThisBackfill` | What the phone remembers |
| `BabeGetThis/Core/GotThis/Sync/` | `GotThisRows`, `GotThisRemote`, `SupabaseGotThisRemote`, `GotThisSync` | Server traffic |
| `BabeGetThis/Core/FeatureFlags/` | `FeatureFlagSource` | Reads `feature_flags` |
| `BabeGetThis/Core/GotThis/` | `GotThisSwitches`, `GotThisRepository`, `HintTracker` | What may show, reads, outcomes |
| `BabeGetThis/Core/GotThis/Reminder/` | `RunningLowPlanner`, `RunningLowScheduler`, `RunningLowMessage`, `NotificationGate` | The weekly notification |
| `BabeGetThis/Features/GotThis/` | `GotThisViewModel`, `BoughtHintMenu`, `UsualsRow`, `ChipFlow` | The screen pieces |

Tests mirror these under `BabeGetThisTests/GotThis/`. Tasks 1 and 2 touch no existing file.

---

## Part A: the shared purchase history

### Task 1: Days, ids, item keys and groups

**Files:**
- Create: `Rules/GotThisDays.swift`, `Rules/GotThisIds.swift`, `Rules/ItemKey.swift`, `Rules/ItemGroups.swift`
- Test: `GotThis/GotThisDaysTests.swift`, `GotThisIdsTests.swift`, `ItemKeyTests.swift`, `ItemGroupsTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum GotThisDays {
      static let dayMillis: Int64 = 86_400_000
      static func epochDay(_ millis: Int64, in zone: TimeZone) -> Int
      static func weekday(_ epochDay: Int) -> Int                       // 1 = Monday ... 7 = Sunday
      static func isoWeek(_ millis: Int64, in zone: TimeZone) -> String // "2026-W46"
      static func millis(onDay epochDay: Int, atHour hour: Int, in zone: TimeZone) -> Int64
  }
  enum GotThisIds {
      static let guestStateId = ""
      static func tickId(itemId: String, tickedAt: Int64) -> String
      static func purchaseId(userId: String, tickId: String) -> String
      static func guestPurchaseId(tickId: String) -> String
      static func holdoutNumber(accountId: String) -> Int               // 0...99
  }
  enum ItemKey {
      static let version = 1
      static func of(_ name: String) -> String
      static func matches(_ a: String, _ b: String) -> Bool
  }
  struct KeyStat: Equatable, Sendable { let key: String; let purchases: Int; let lastBoughtAt: Int64 }
  struct ItemGroup: Equatable, Sendable { let canonicalKey: String; var keys: [String] }
  enum ItemGroups {
      static func build(_ stats: [KeyStat]) -> [ItemGroup]
      static func group(for key: String, in groups: [ItemGroup]) -> ItemGroup?
  }
  ```

- [ ] **Step 1: Write the failing tests.** Port `GT/domain/DaysTest`, `GotThisIdsTest`, `ItemKeyTest`, `ItemGroupsTest`. The ids are shared with the server and Android, so pin them exactly:
  ```swift
  let item = "11111111-1111-1111-1111-111111111111"
  let user = "22222222-2222-2222-2222-222222222222"
  let tick = GotThisIds.tickId(itemId: item, tickedAt: 1_793_527_200_000)
  XCTAssertEqual(tick, "ce0087de-31d1-fb82-a1e7-70abb1f8ce87")
  XCTAssertEqual(GotThisIds.purchaseId(userId: user, tickId: tick), "c680a8ae-0383-3f3c-356c-4a16906dd012")
  XCTAssertEqual(GotThisIds.guestPurchaseId(tickId: tick), "5ff805ee-b6fa-6688-3ae9-d990ea754c0f")
  XCTAssertEqual(GotThisIds.holdoutNumber(accountId: user), 12)
  XCTAssertEqual(GotThisIds.holdoutNumber(accountId: item), 2)
  ```
  Add `testWeekStaysAsciiWhateverThePhonesLanguage` (`"2026-W46"`, no locale-aware formatting).
- [ ] **Step 2: Run the four classes.** Expected: the build fails, types not found.
- [ ] **Step 3: Implement.** MD5 from `CryptoKit.Insecure.MD5`, written as 8-4-4-4-12 hex with no version bits. `ItemKey` works on Unicode scalars (`decomposedStringWithCompatibilityMapping`, then `Unicode.Scalar.Properties.generalCategory` for letter, number and mark); lengths and single edits count UTF-16 units, as Kotlin's do. Days use `TimeZone.secondsFromGMT(for:)`.
- [ ] **Step 4: Run them again.** Expected: PASS.
- [ ] **Step 5: Commit** `Add the days, ids and item matching behind Got This`.

### Task 2: Judging the history

**Files:**
- Create: `Rules/GotThisRules.swift`, `Rules/ItemJudge.swift`, `Rules/ShopDay.swift`, `Rules/PurchaseHistory.swift`
- Test: `GotThis/GotThisRulesTests.swift`, `ItemJudgeTests.swift`, `PredictionScoringTests.swift`, `ShopDayTests.swift`, `PurchaseHistoryTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  ```swift
  enum GotThisRules { /* every constant of G/domain/GotThisRules.kt, same values, lowerCamelCase */
      static let planAheadDays = 7          // IOS-3
      static let reminderHour = 18
      static func categoryWindowDays(_ categoryId: String?) -> Int
  }
  enum HintSource: String, Sendable { case regular, category }
  struct JudgedPurchase: Equatable, Sendable { let boughtAt: Int64; let categoryId: String? }
  struct ItemProfile: Equatable, Sendable { /* the fields of Android's ItemProfile; days as Int */ }
  enum ItemJudge {
      static func profile(_ purchases: [JudgedPurchase], now: Int64, in zone: TimeZone) -> ItemProfile
      static func scoreLatestShop(_ purchases: [JudgedPurchase], in zone: TimeZone) -> Int?
  }
  enum ShopDay { static func usualWeekday(_ boughtAt: [Int64], now: Int64, in zone: TimeZone) -> Int? }

  struct HistoryPurchase: Equatable, Sendable { let name: String; let itemKey: String; let categoryId: String?; let boughtAt: Int64 }
  struct BoughtHint: Equatable, Sendable { let itemId: String; let daysAgo: Int; let source: HintSource; let canonicalKey: String }
  struct UsualItem: Equatable, Sendable, Identifiable { let canonicalKey: String; let name: String; let categoryId: String?; let daysOverdue: Int }
  /// One person's live purchases, grouped once and then asked as often as needed.
  struct PurchaseHistory: Sendable {
      init(_ purchases: [HistoryPurchase])
      var boughtTimes: [Int64] { get }
      func hints(for unticked: [(id: String, name: String)], mutedKeys: Set<String>, now: Int64, in zone: TimeZone) -> [String: BoughtHint]
      func due(uncheckedNames: [String], mutedKeys: Set<String>, at judgedAt: Int64, in zone: TimeZone) -> [UsualItem]
      func predictionError(forKey key: String, now: Int64, in zone: TimeZone) -> Int?
  }
  ```

- [ ] **Step 1: Write the failing tests.** Port `GotThisRulesTest` (every id in `DefaultCategories.all` except `cat-other` has a window), `ItemJudgeTest`, `PredictionScoringTest`, `ShopDayTest`. For `PurchaseHistoryTests`, port the judging cases of `GT/data/GotThisRepositoryTest`: hints, typo match, weekly regular, mutes on any key, usuals order, near-spelling already on a list, the name from the canonical key. Leave out the locked-list cases (IOS-8). Add `testFiveThousandPurchasesAreJudgedInUnderAHundredMilliseconds` (200 names, 25 purchases each, hints for 30 items).
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement**, following `G/domain/ItemJudge.kt`, `ShopDay.kt` and the bodies of `hintsFor` and `due` in `G/data/GotThisRepository.kt`.
- [ ] **Step 4: Run them again.** Expected: PASS.
- [ ] **Step 5: Commit** `Judge what is a regular, what was bought recently and what is due`.

### Task 3: Tables, queries and stored settings

**Files:**
- Create: `Core/Database/GotThisRecords.swift`, `PurchaseDao.swift`, `GotThisStateDao.swift`, `Core/GotThis/Store/GotThisPrefs.swift`
- Modify: `Core/Database/AppDatabase.swift` (migration `v2`, `purchases` and `gotThisState` accessors), `Records.swift`, `ShoppingItemDao.swift`
- Test: `GotThis/GotThisMigrationTests.swift`, `PurchaseDaoTests.swift`, `GotThisPrefsTests.swift`

**Interfaces:**
- Produces: `PurchaseRecord`, `TickOutboxRecord`, `ItemMuteRecord`, `HintImpressionRecord`, with Android's tables `purchases`, `tick_outbox`, `item_mutes`, `hint_impressions`, same column names, keys and indexes (spec, "Room"). There is no `reminder_followups` (IOS-7). `ShoppingItemRecord.pickedUpAt: Int64?`.
  - DAO methods carry the names and SQL of `G/data/local/dao/PurchaseDao.kt` and `GotThisStateDao.kt`, minus follow-ups. Each one a transaction needs is a `static func …(_ db: Database, …)`, as `ShoppingListDao.claimList` is.
  - `ShoppingItemDao`: `static func setPickedUp(_ db: Database, itemId: String, isPickedUp: Bool, pickedUpAt: Int64?, updatedAt: Int64, pendingSync: Bool) throws`; `static func uncheckedNames(_ db: Database, accountId: String?) throws -> [String]`.
  ```swift
  protocol GotThisPrefs: AnyObject, Sendable {
      var keyVersion: Int { get set }
      var backfillDone: Bool { get set }
      var guestHoldoutNumber: Int { get }
      func lastAppliedReset(_ accountId: String) -> Int64?
      func setLastAppliedReset(_ accountId: String, _ millis: Int64)   // never moves back
      func pendingClear(_ accountId: String) -> Int64?
      func setPendingClear(_ accountId: String, _ millis: Int64?)
      var usualsHiddenUntil: Int64 { get set }
      var lastUsualsShownDay: Int { get set }
      var hintsEnabled: Bool { get set }          // default true
      var runningLowEnabled: Bool { get set }     // default true
      var killed: Bool { get set }                // default true until flags load
      var holdoutOn: Bool { get set }             // default true until flags load
      func runningLowWeeks(_ accountId: String) -> [RunningLowWeek]
      func setRunningLowWeeks(_ accountId: String, _ weeks: [RunningLowWeek])
  }
  extension GotThisPrefs { func watermark(_ accountId: String) -> Int64? }
  struct RunningLowWeek: Codable, Equatable, Sendable { let isoWeek: String; let isOurs: Bool; var firesAt: Int64? }
  final class UserDefaultsGotThisPrefs: GotThisPrefs   // suite "got_this"
  ```

- [ ] **Step 1: Write the failing tests.** Port `PurchaseDaoTest` (minus follow-ups) and `SharedPrefsGotThisPrefsTest`. In `GotThisMigrationTests`, migrate to `v1`, insert a ticked item, migrate fully: `testTheUpdateKeepsListsAndItems`, `testAnItemTickedBeforeTheUpdateHasNoTickTime` (`pickedUpAt == nil`, `isPickedUp == true`), `testHistoryOutlivesItsItem` (deleting the item keeps its purchase).
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement.** Leave migration `v1` untouched. Upserts use `upsert(db)`, never `INSERT OR REPLACE`. Split `IN` lists at `GotThisRules.sqlInChunk` (900).
- [ ] **Step 4: Run them, then `ShoppingItemDaoTests`, `ShoppingListDaoTests` and `OnDiskDatabaseTests`.** Expected: PASS.
- [ ] **Step 5: Commit** `Store purchases, the tick outbox and what was learned from hints`.

### Task 4: A tick records a purchase

**Files:**
- Create: `Core/GotThis/Store/TickStore.swift`
- Modify: `Core/Repositories/ShoppingItem/ShoppingItemRepository.swift`, `StoredShoppingItem.swift`, `Core/Remote/SyncRows.swift`, `SyncMappers.swift`, `LocalRecords.swift`, `Core/Sync/Engine/SyncRecordConversions.swift`, `Features/ListDetail/ListDetailViewModel.swift` (the source protocol)
- Test: `GotThis/TickStoreTests.swift`, `ShoppingItemRepositoryTests`, `SyncMappersTests`, `SyncRowsTests`, `SharedListRemoteTests`

**Interfaces:**
- Consumes: Tasks 1 and 3.
- Produces:
  ```swift
  struct TickResult: Equatable, Sendable {
      let listId: String; let ownerId: String?; let itemKey: String
      let changed: Bool     // false for a repeated tap
      let recorded: Bool    // a purchase was written
      var synced: Bool { ownerId != nil }
  }
  struct TickStore: Sendable {
      init(writer: any DatabaseWriter, now: @escaping @Sendable () -> Int64)
      func tick(itemId: String) async throws -> TickResult?      // nil: the item is gone
      func untick(itemId: String) async throws -> TickResult?
  }
  ```
  - `togglePickedUp(itemId:isPickedUp:)` now returns `Result<TickResult?, AppError>`, in `ListDetailItemsSource` too. `ShoppingItemRepository.init` gains `now: @escaping @Sendable () -> Int64 = …`.
  - `StoredShoppingItem`, `LocalItemRecord` and `ItemRow` gain `pickedUpAt`; the wire key is `picked_up_at`, and nil encodes as null.

- [ ] **Step 1: Write the failing tests.** Port `TickStoreTest`. In the repository tests: `testEditingATickedItemKeepsItsTickTime`, `testUndoingADeleteKeepsTheTickTime`, `testARepeatedTickDoesNotKickASync`. In the mapper tests, replace the three "never sends picked_up_at" assertions with Android's two round-trip cases plus its "keeps this phone's own tick time" case from `SyncMappersTest`. Add:
  ```swift
  func testUntickingAnItemTickedBeforeTheUpdateKeepsItsHistory() async throws   // pickedUpAt nil: no undo, no outbox row
  func testATickUndoneAtOnceLeavesNoLivePurchase() async throws                // purchase tombstoned, outbox row has undoneAt
  ```
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement** from `G/data/TickStore.kt`, one `writer.write` per tick. `ItemRow.toRecord(local:)` keeps the local tick time when both the row and the local item are ticked.
- [ ] **Step 4: Run the changed classes, then `ListDetailTickTests` and `ShoppingItemsViewModelTests`.** Expected: PASS.
- [ ] **Step 5: Commit** `Record a purchase with every tick, and undo it within two hours`.

### Task 5: Sending and receiving the history

**Files:**
- Create: `Core/GotThis/Sync/GotThisRows.swift`, `GotThisRemote.swift`, `SupabaseGotThisRemote.swift`, `GotThisSync.swift`, `Core/GotThis/Store/GotThisBackfill.swift`, `BabeGetThisTests/GotThis/GotThisFakes.swift`
- Modify: `Core/Sync/Engine/SyncEngine.swift`, `App/AppContainer.swift`, `BabeGetThisTests/Sync/Engine/SyncEngineFakes.swift`, and every test file that builds a `SyncEngine`
- Test: `GotThis/GotThisSyncPushTests.swift`, `GotThisSyncPullTests.swift`, `GotThisBackfillTests.swift`, `SupabaseGotThisRemoteTests.swift`, `SyncEngineClaimTests`, `SyncEngineEvictionTests`, `SyncEngineAccountCatchUpTests`, `SyncEnginePushTests`

**Interfaces:**
- Consumes: Tasks 1, 3 and 4.
- Produces:
  ```swift
  struct TickReply: Decodable, Equatable, Sendable { let accepted, retry, rejected: [String] }
  protocol GotThisRemote: Sendable {
      func recordTicks(_ events: [TickEventRow]) async throws -> TickReply
      func uploadOwnPurchases(_ rows: [OwnPurchaseRow]) async throws
      func clearHistory(clearedAt: String) async throws -> String
      func fetchResetAt() async throws -> String?
      func fetchPurchases(since: String?) async throws -> [PurchaseRow]
      func claimRunningLowWeek(_ isoWeek: String) async throws -> Bool
  }
  struct GotThisSync: Sendable {   // called only while SyncEngine holds its gate
      init(database: AppDatabase, remote: any GotThisRemote, prefs: any GotThisPrefs, syncPoints: any SyncPointStore,
           backfill: GotThisBackfill, now: @escaping @Sendable () -> Int64)
      func dropNeverSentLists() async throws
      func push(userId: String) async throws
      func pull(userId: String) async throws
      func unsyncedCount(accountId: String) async throws -> Int
      func prepareClaim() async throws
      func claimGuestHistory(userId: String) async throws
      func evict() async throws
  }
  actor GotThisBackfill { init(database: AppDatabase, prefs: any GotThisPrefs, now: @escaping @Sendable () -> Int64); func runOnce() async throws; func backfillGuestTicks() async throws }
  ```
  - `SyncEngine.init` gains `gotThis: GotThisSync`, with no default, so nothing can forget it. Tests build engines through a new `SyncEngine.forTests(database:remote:syncPoints:ownership:gotThisRemote:prefs:currentUserId:)`.

- [ ] **Step 1: Write the failing tests.** Port `GotThisSyncPushTest`, `GotThisSyncPullTest`, `GotThisBackfillTest`, `GotThisRowsTest`, and the Got This cases of `SyncEngineClaimTest`, `SyncEngineTest` and `SyncEngineAccountCatchUpTest`. Change two for IOS-5: `testAPushWhileTheFeatureIsOffSendsOnlyAPendingClear` and `testAPendingClearCountsAsUnsyncedEvenWhileTheFeatureIsOff`. `SupabaseGotThisRemoteTests` checks, as `SharedListRemoteTests` does, each RPC's path and body: `p_events` with all seven keys, nulls included, then `p_rows`, `p_cleared_at` and `p_week`.
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement** from `G/data/GotThisSync.kt`. Page purchases through `SharedListPaging.fetchAll`; start every call at `client.withLiveSession`.
- [ ] **Step 4: Hook the engine** where Android does: `dropNeverSentLists()` replaces `deleteNeverSentDeletedLists()`; `push` after the items; `prepareClaim()` first and `claimGuestHistory` after `finishFirstRun()` in the claim; `pull` last in the account catch-up; `evict()` before `deleteAccountLists()`; `unsyncedCount` added in `hasUnsyncedChanges`. `push` and `pull` run inside a helper that reports a failure through `safeCall`'s reporter and swallows everything but cancellation: lists must sync even if history cannot. Test: `testAHistoryFailureStillSyncsTheLists`.
- [ ] **Step 5: Wire `AppContainer.syncEngine`** with the real remote and `UserDefaultsGotThisPrefs()`. The container owns one `GotThisBackfill` and one prefs object and hands the same ones to everything: the backfill's "only once" holds only within one instance.
- [ ] **Step 6: Run the full suite.** Expected: PASS.
- [ ] **Step 7: Commit** `Sync the purchase history with the account`.

### Task 6: The kill switch and what may show

**Files:**
- Create: `Core/FeatureFlags/FeatureFlagSource.swift`, `Core/GotThis/GotThisSwitches.swift`
- Modify: `App/AppContainer.swift`, `Core/Sync/Trigger/SyncTrigger.swift`
- Test: `GotThis/GotThisSwitchesTests.swift`, `FeatureFlagSourceTests.swift`, `SyncTriggerTests`

**Interfaces:**
- Produces:
  ```swift
  protocol FeatureFlagSource: Sendable { func fetch() async throws -> [String: Bool] }
  struct SupabaseFeatureFlags: FeatureFlagSource          // anonymous select of key, enabled: guests read it too
  struct FixedFeatureFlags: FeatureFlagSource { let flags: [String: Bool] }

  @MainActor @Observable final class GotThisSwitches {
      init(prefs: any GotThisPrefs, flags: any FeatureFlagSource)
      /// True when this fetch turned the feature on.
      func loadFlagsIfNeeded() async -> Bool
      var hintsEnabled: Bool { get set }
      var runningLowEnabled: Bool { get set }
      func isHoldout(_ accountId: String?) -> Bool
      func showsHints(for accountId: String?) -> Bool
      func showsRunningLow(for accountId: String?) -> Bool
      func shadowsHints(for accountId: String?) -> Bool
      func shadowsRunningLow(for accountId: String?) -> Bool
  }
  ```
  - `SyncTrigger.syncNow()`: today's private `kick()`, made available. `SyncTrigger.init` gains `afterSync: @escaping @Sendable () async -> Void = {}`, run after each kick's catch-up.

- [ ] **Step 1: Write the failing tests.** Port `GotThisAccessTest`. Add `testAFailedFetchIsTriedAgainOnTheNextForeground`, `testASuccessfulFetchIsNotRepeated`, `testAViewReadingASwitchUpdatesWhenTheFlagArrives` (`withObservationTracking` fires), `testAfterSyncRunsOnceTheCatchUpIsDone`, and `testTicksMadeBeforeTheFlagArrivesAreSentAfterIt`.
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement.** In `start()`, and on each foreground while no fetch has succeeded, load the flags and call `syncNow()` if the feature came on. `start()` also runs `backfill.runOnce()` off the main actor. Dev uses `FixedFeatureFlags(["got_this": true])`; sample containers write the same flags to their prefs.
- [ ] **Step 4: Run the full suite.** Expected: PASS.
- [ ] **Step 5: Commit** `Read the Got This switch from the server`.

---

## Part B: "Bought 3 days ago"

### Task 7: Reading the history, and learning from hints

**Files:**
- Create: `Core/GotThis/GotThisRepository.swift`, `Core/GotThis/HintTracker.swift`
- Modify: `Core/Telemetry/AnalyticsEvent.swift`, `AnalyticsEventMapper.swift`, `Features/ListDetail/ListDetailViewModel.swift`, `App/AppContainer.swift`
- Delete: `Core/Repositories/PurchaseHistory/PurchaseHistoryRepository.swift`
- Test: `GotThis/GotThisRepositoryTests.swift`, `HintTrackerTests.swift`, `AnalyticsEventMapperTests`, `ListDetailViewModelTests`, `ClearPurchaseHistoryTests`

**Interfaces:**
- Consumes: Tasks 2, 3, 4 and 6.
- Produces:
  ```swift
  struct HistorySnapshot: Equatable, Sendable {
      var ownerId: String?
      var unticked: [ListedItem]           // this list's live unticked items: id, name
      var uncheckedNames: [String]         // on any of the owner's lists
      var purchases: [HistoryPurchase]     // the owner's live ones
      var mutes: [ItemMuteRecord]
      func mutedKeys(at now: Int64) -> Set<String>
  }
  struct GotThisRepository: PurchaseHistoryClearing {
      func snapshots(forList listId: String) -> AsyncThrowingStream<HistorySnapshot, any Error>   // no repeats
      func snapshot(ownerId: String?) async throws -> HistorySnapshot
      func clearPurchaseHistory() async -> Result<Void, AppError>                                  // guests too
  }
  protocol HintOutcomeRecording: Sendable {
      func itemTicked(_ itemId: String, _ tick: TickResult?) async
      func itemDeleted(_ itemId: String) async
  }
  struct HintTracker: HintOutcomeRecording {
      func hintsPresent(_ hints: [BoughtHint], ownerId: String?) async
      func hintMuted(itemId: String) async
      func usualsPresent(count: Int, ownerId: String?) async
  }
  ```
  - Events: `gotThisHintShown(source:daysAgo:holdout:)`, `gotThisHintOutcome(_:holdout:)` (removed, ticked, muted), `gotThisUsualsShown(count:holdout:)`, `gotThisUsualAdded`, `gotThisPredictionScored(errorDays:)`, `gotThisReminderOpened`, with Android's wire names and parameters.
  - `ListDetailViewModel.init` gains `hintOutcomes: any HintOutcomeRecording`.

- [ ] **Step 1: Write the failing tests.** Port `GotThisTrackerTest`, the event cases of `AnalyticsEventMapperTest`, and the observing and clearing cases of `GotThisRepositoryTest`. In `ListDetailViewModelTests`: `testATickReportsItsOutcomeAfterItIsSaved`, `testAFailedTickReportsNothing`, `testADeleteReportsItsOutcome`. Update `ClearPurchaseHistoryTests`: guests get the row too, and clearing offline succeeds at once and stays queued.
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement.** One `ValueObservation` fetches the whole snapshot with `.removeDuplicates()`; nothing judges inside it. Clearing stores the pending clear first, then deletes, then kicks a push.
- [ ] **Step 4: Run the full suite.** Expected: PASS.
- [ ] **Step 5: Commit** `Read the purchase history and learn from what people do with hints`.

### Task 8: The hint on an item, and its setting

**Files:**
- Create: `Features/GotThis/GotThisViewModel.swift`, `Features/GotThis/BoughtHintMenu.swift`
- Modify: `ListDetailComponents.swift` (`ItemCardView`), `ListDetailPlaceholderView.swift`, `AppContainer.swift` (`ListDetailModels.gotThis`), `SettingsView.swift`, `SettingsViewModel.swift`, `SampleListSeeder.swift`, `Localizable.xcstrings`
- Test: `GotThis/GotThisViewModelTests.swift`, `BoughtHintMenuTests.swift`, `SettingsTests`, `SettingsViewModelTests`, `StringCatalogTests`

**Interfaces:**
- Consumes: Tasks 6 and 7.
- Produces:
  ```swift
  @MainActor @Observable final class GotThisViewModel {
      init(listId: String, repository: GotThisRepository, switches: GotThisSwitches, tracker: HintTracker,
           now: @escaping @Sendable () -> Int64, zone: @escaping @Sendable () -> TimeZone)
      var hints: [String: BoughtHint] { get }      // empty unless the switches allow them
      func observe() async                         // the screen's .task
      func resumed()                               // judges the last snapshot again, now
      func muteHint(itemId: String) async
  }
  struct BoughtHintMenu: View { let itemName: String; let daysAgo: Int; let onRemove: () -> Void; let onMute: () -> Void }
  ```
  - `SettingsSection` gains `.gotThis`, between Privacy and About: hints switch and Clear purchase history.

- [ ] **Step 1: Write the failing tests.** Port the hint cases of `GotThisViewModelTest`. Add `testBoughtTodayBecomesYesterdayOnReturnAfterMidnight`, `testAChangedTimeZoneIsUsedOnReturn`, `testAPickedUpItemShowsNoHint`, `testVoiceOverReadsTheHintAndOffersBothActions`, `testTappingTheHintDoesNotOpenTheEditor`, and the wording for 0, 1 and 3 days. In `StringCatalogTests`, drop `got_this_` and `settings_got_this_` from the excluded prefixes, and exclude by full key the ones iOS does not use: `got_this_channel_name`, `got_this_prompt_title`, `got_this_prompt_body` and the three `settings_got_this_clear_*` (iOS has `settings_clear_history_*`).
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** `hints` reads the switches when asked, so SwiftUI redraws when one changes. The hint sits under the name as a `Menu` with a 44 pt tap height, `.footnote`, `AppColors.textSecondary`. Remove goes through the screen's existing delete, with its Undo. `resumed()` runs on `scenePhase == .active`.
- [ ] **Step 4: Seed `-sampleData`** with purchases that give Sunday Roast one hint and, for Task 9, eight due regulars.
- [ ] **Step 5: Run the full suite.** Expected: PASS.
- [ ] **Step 6: Look at it** in the simulator with `-sampleData -openList <Sunday Roast id>`: light, dark and the largest text size; the menu opens, and the card's tap, swipe and tick still work. If the simulator panel is refused, use the off-screen render test and say what was not seen.
- [ ] **Step 7: Commit** `Show when an item on the list was last bought`.

**Checkpoint:** Parts A and B are complete and could ship without Part C.

---

## Part C: "Running low"

### Task 9: The "Usually bought around now" row

**Files:**
- Create: `Features/GotThis/UsualsRow.swift`, `Features/GotThis/ChipFlow.swift`
- Modify: `GotThisViewModel.swift`, `ListDetailPlaceholderView.swift`, `SettingsView.swift`, `SettingsViewModel.swift`, `Localizable.xcstrings`
- Test: `GotThisViewModelTests`, `GotThis/UsualsRowTests.swift`, `SettingsTests`

**Interfaces:**
- Consumes: Task 8.
- Produces:
  ```swift
  struct UsualsState: Equatable { let chips: [UsualItem]; let more: Int }
  extension GotThisViewModel {
      var usuals: UsualsState? { get }     // nil: no row
      func expandUsuals()
      func hideUsualsForNow()              // 24 h, on every list
      func addUsual(_ item: UsualItem) async
  }
  struct ChipFlow: Layout                  // wraps chips onto new lines, leading aligned
  ```
  - `GotThisViewModel.init` gains `addItem: @escaping @MainActor (UsualItem) async -> Bool`, which adds quantity "1" and the last category through the item repository and reports a failure on the list's snackbar.

- [ ] **Step 1: Write the failing tests.** Port the usuals cases of `GotThisViewModelTest` (six chips and "+2", expand, Not now for a day, holdout, a failed add is not counted). Add `testTheRowShowsOnAnEmptyListToo`, `testAddingAUsualToAFinishedListMakesItUnfinished`, `testADoubleTapOnAChipAddsOneItem`, `testChipsWrapAtTheLargestTextSize`, `testEachChipReadsAsAddItsName`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Place the row after the progress card in `itemList`, and after the header in `screenWithoutItems`. Add the Running-low switch to Settings.
- [ ] **Step 4: Run the full suite.** Expected: PASS.
- [ ] **Step 5: Look at it**, as in Task 8, on a full list and an empty one.
- [ ] **Step 6: Commit** `Suggest what is usually bought around now`.

### Task 10: Planning the weekly notification

**Files:**
- Create: `Reminder/RunningLowPlanner.swift`, `RunningLowMessage.swift`, `NotificationGate.swift`, `RunningLowScheduler.swift`
- Modify: `App/AppContainer.swift`, `App/BabeGetThisApp.swift`, `Localizable.xcstrings`
- Test: `GotThis/RunningLowPlannerTests.swift`, `RunningLowMessageTests.swift`, `RunningLowSchedulerTests.swift`

**Interfaces:**
- Consumes: Tasks 2, 3, 5, 6 and 7.
- Produces:
  ```swift
  struct RunningLowPlan: Equatable, Sendable { let epochDay: Int; let firesAt: Int64; let isoWeek: String; let names: [String]; let more: Int }
  enum RunningLowPlanner {
      /// The first suitable evening of each ISO week within the next 7 evenings, soonest first.
      static func plans(from snapshot: HistorySnapshot, now: Int64, in zone: TimeZone) -> [RunningLowPlan]
  }
  enum NotificationPermission: Sendable { case notAsked, allowed, refused }
  protocol NotificationGate: Sendable {
      func permission() async -> NotificationPermission
      func requestPermission() async -> Bool
      func schedule(_ plan: RunningLowPlan, in zone: TimeZone) async throws   // one fixed identifier: replaces the last
      func cancelScheduled() async
  }
  enum RunningLowMessage { static func body(names: [String], more: Int) -> String }
  actor RunningLowScheduler {
      enum Claiming: Sendable { case allowed, onlyWeeksAlreadyWon }
      func refresh(_ claiming: Claiming) async   // calls run one after another, never interleaved
  }
  ```

- [ ] **Step 1: Write the failing planner tests.** An evening counts when it is still ahead, tomorrow is the usual weekday (or there is no usual weekday), and `due` judged one day after that evening is not empty.
  ```swift
  func testASaturdayShopperIsRemindedOnFridayAtSix()
  func testWithNoUsualDayItIsTheFirstEveningSomethingIsDue()
  func testAfterSixTodayIsNoLongerAnOption()
  func testNothingIsPlannedMoreThanSevenEveningsAhead()
  func testAnItemThatLapsesBeforeThatEveningIsNotNamed()
  func testThreeNamesThenACount()                     // five due: 3 names, more == 2
  func testSixInTheEveningHoldsAcrossAClockChange()   // Europe/London, 2026-10-25
  func testSundayEveningBelongsToTheWeekThatIsEnding()
  ```
- [ ] **Step 2: Write the failing scheduler tests.**
  ```swift
  func testAnAccountClaimsTheWeekBeforeScheduling()
  func testAWeekLostToAnotherPhoneIsSkippedAndNotAskedAgain()
  func testReplanningAWeekAlreadyWonDoesNotClaimAgain()
  func testAWeekWhoseNotificationHasFiredIsNotUsedTwice()
  func testAClaimThatFailsSchedulesNothingAndIsTriedNextTime()
  func testGoingToTheBackgroundNeverTouchesTheNetwork()
  func testAGuestClaimsOnThePhone()
  func testASignedInOwnerWithoutALiveSessionStaysSilent()
  func testTickingTheLastDueItemWithdrawsTheNotification()
  func testClearingHistoryWithdrawsTheNotification()
  func testTurningTheSwitchOffWithdrawsTheNotification()
  func testSigningOutWithdrawsTheNotification()
  func testWithoutPermissionNothingIsClaimed()
  func testAHoldoutPersonGetsNothingAndClaimsNothing()
  ```
  Also port the text cases of `RunningLowNotifierTest` (one, two, three names, and "N more"; long names clipped).
- [ ] **Step 3: Run them.** Expected: the build fails.
- [ ] **Step 4: Implement.** Use a `UNCalendarNotificationTrigger` from year, month, day and hour with no time zone, so it fires at 18:00 wherever the phone is. Cancelling sets the won week's `firesAt` to nil, which keeps that week usable. Drop weeks before the current one.
- [ ] **Step 5: Wire it.** `refresh(.allowed)`: from `SyncTrigger.afterSync`, after a data-owner change, after Clear, when the switch changes and when permission is granted. `refresh(.onlyWeeksAlreadyWon)`: on `scenePhase == .background`.
- [ ] **Step 6: Run the full suite.** Expected: PASS.
- [ ] **Step 7: Commit** `Plan one running-low notification a week`.

### Task 11: Permission, and opening the notification

**Files:**
- Create: `App/NotificationRouter.swift`
- Modify: `UsualsRow.swift`, `GotThisViewModel.swift`, `SettingsView.swift`, `SettingsViewModel.swift`, `BabeGetThisApp.swift`, `RootView.swift`, `ListsNavigation.swift`, `ListsViewModel.swift`, `Localizable.xcstrings`
- Test: `BabeGetThisTests/App/NotificationRouterTests.swift`, `BabeGetThisTests/Navigation/ListsNavigationTests.swift` (new), `GotThisViewModelTests`, `SettingsTests`

**Interfaces:**
- Consumes: Tasks 9 and 10.
- Produces:
  ```swift
  enum RunningLowDestination: Equatable { case list(ShoppingListSummary), newList }
  @MainActor @Observable final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
      private(set) var destination: RunningLowDestination?
      func didOpenDestination()
  }
  ```
  - `GotThisViewModel.offersWeeklyHeadsUp: Bool` (permission `.notAsked` and running low on) and `askForWeeklyHeadsUp() async`.
  - `ListsNavigation.show(_ list: ShoppingListSummary)` replaces the whole path. `ListsViewModel.startNamingList()` opens the name dialog.

- [ ] **Step 1: Write the failing tests.** `testATapOpensTheListEditedLast`, `testATapWithNoListsOpensTheNameDialog`, `testATapOnWelcomeIsDropped`, `testADestinationIsUsedOnce`, `testATapReportsReminderOpened`, `testATapFromAClosedAppWaitsForTheListsScreen`, `testTheHeadsUpOfferGoesOnceAnswered`, `testTheSettingsRowSaysNotificationsAreOffAndOpensSystemSettings`, `testARefusedPermissionLeavesTheSwitchOn`, `testShowReplacesTheWholePath`.
- [ ] **Step 2: Run them.** Expected: the build fails.
- [ ] **Step 3: Implement.** Set the delegate in `BabeGetThisApp.init`, before launch finishes, or a tap that starts the app is lost. Choose the list at the tap with `ShoppingListDao.mostRecentlyEdited`. Close any open sheet before navigating. While the app is open, show the notification as a banner. Read the permission again on each return to the app.
- [ ] **Step 4: Run the full suite.** Expected: PASS.
- [ ] **Step 5: Look at it**: allow notifications, schedule one a minute ahead from a temporary debug call, close the app, tap the notification, then remove the call.
- [ ] **Step 6: Commit** `Ask for the weekly heads-up and open it on the right list`.

---

## Part D: proof against a real server

### Task 12: Two phones, the docs and the whole gate

**Files:**
- Create: `BabeGetThisIntegrationTests/GotThisIntegrationTests.swift`
- Modify: `LegacyTickIntegrationTests.swift`, `SyncEngineIntegrationTests.swift`, `docs/PARITY.md`, `CLAUDE.md`, `scripts/check-migrations.sh`, `scripts/check-android-strings.sh`

- [ ] **Step 1: Write the integration tests** against the local stack, two phones each:
  ```swift
  func testAPartnersTickShowsAsAHintOnMyOwnList() async throws
  func testATickAndQuickUntickLeavesNeitherPhoneAHint() async throws
  func testATickSentByThisAppIsNotCountedTwice() async throws          // one purchase per person, no legacy tick
  func testAnOfflineTickOnADeletedSharedListReachesThePartner() async throws
  func testClearingMyHistoryLeavesMyPartnersAlone() async throws
  func testAGuestsHistoryMovesIntoTheAccountOnce() async throws
  func testOnlyOneOfTwoPhonesWinsTheWeek() async throws
  ```
  `LegacyTickIntegrationTests` stays as proof for older app versions. Its row must now leave out `picked_up_at` explicitly.
- [ ] **Step 2: Run** `supabase start && supabase db reset --local`, then `./scripts/verify.sh bgt-night-1 -jobs 6 -collect-test-diagnostics never -testPlan Integration -only-testing:BabeGetThisIntegrationTests`, then `supabase stop`. Expected: PASS.
- [ ] **Step 3: Update the docs.** PARITY: GOT-01 to GOT-06 and STR-15 become `[done]` with the IOS-n differences, SET-04 and SYNC-18 are corrected, and Got This leaves "Not in v1". CLAUDE.md: remove "iOS v1 must NOT send `picked_up_at`" and name Android `main` as the reference. Both check scripts default to `origin/main`; they need the owner to run `git fetch` in the Android clone, so until then run them with `BGT_ANDROID_REPO` set to the bare copy and `BGT_ANDROID_REF=main`.
- [ ] **Step 4: Run the full suite and both check scripts.** Expected: PASS, `MIGRATIONS MATCH`, and the strings check clean.
- [ ] **Step 5: Commit** `Prove Got This between two phones and bring the docs up to date`.
- [ ] **Step 6: Stop.** Hand the owner the design's "Before release" list. Ask before pushing the branch or opening the PR.
