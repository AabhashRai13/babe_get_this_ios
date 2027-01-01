# iOS Feel Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the iOS app respond, move and layer like a finished native app: real haptics, press feedback, a satisfying tick, sheets instead of overlay dialogs, a designed Add Item sheet, a large list title, tinted icons and visible depth.

**Architecture:** New shared pieces live in `BabeGetThis/Core/DesignSystem/` (`cardSurface`, `pressFeedback`, `FittedSheet`, `IconField`, `SheetHandoff`). Every decision that can be made without a view is a small value type with its own unit test, as `ProgressCardCelebration` already is; views only read it. A pending tick and its writes belong to the list's view model, keyed by item id, and each screen presents its chained sheets through one route.

**Tech Stack:** SwiftUI, iOS 17+, Swift 6, XCTest with the `HostedView` helper in `BabeGetThisTests/DesignSystem/ComponentTests.swift`.

**Spec:** `docs/superpowers/specs/2026-12-28-ios-feel-and-pebble-identity-design.md` (findings F5–F9, F11–F17; decisions D2–D4).

## Global Constraints

- Work on the branch `feature/ios-feel-polish`, in the worktree `../ios-work/feel-polish`. It is cut from commit `faa1571` (the tip of `fix/e2e-test-findings`, one commit ahead of `development`), which carries the work Tasks 9, 10 and 13 build on.
- Never edit anything under `../android/`. Never `git push` without asking the owner. No `Co-Authored-By` or "Generated with Claude" lines in commits.
- iOS 17 is the floor: no API newer than iOS 17 without an availability check.
- Colours only through `AppColors.*`. Every new spacing, size or radius is a named `AppMetrics` value; no layout numbers in views.
- No numeric font sizes; a size that must be a number is an `@ScaledMetric` (`PolishPassTests`).
- No user-facing string literals. Copy is unchanged: reuse the existing `Localizable.xcstrings` symbols.
- Every icon-only button has an `.accessibilityLabel`.
- Under Reduce Motion (`@Environment(\.accessibilityReduceMotion)`) nothing added here scales, slides, springs or bounces; state changes cross-fade or switch.
- Code reads like a book: clear names, small functions. Comments only for what the code cannot say.
- Tests run with `./scripts/verify.sh "BGT Feel Polish" -only-testing:BabeGetThisTests/<Class>`; pass prints `VERIFY PASS: N tests, 0 failures`. "BGT Feel Polish" is an iPhone 18 Pro simulator kept for this plan, so runs here cannot collide with other sessions on "iPhone 18 Pro". One `verify.sh` at a time.
- Tests wait on a `ManualClock`, a gated repository double or a polled condition. No test passes or fails on a fixed sleep.
- `harness/features.json` names some tests by method. When a task renames such a test, change the name there in the same commit.
- To look at a change: after a `verify.sh` run, `xcrun simctl install "BGT Feel Polish" build/DerivedData/Build/Products/Dev-iphonesimulator/BabeGetThis.app`, then `xcrun simctl launch "BGT Feel Polish" com.babegetthis.ios.dev -sampleData`. The largest text size is `xcrun simctl ui "BGT Feel Polish" content_size accessibility-extra-extra-extra-large`; `content_size large` resets it.
- There is no UI test target, so real finger gestures (drag, hold, swipe) are checked by hand in the simulator. Each such check is its own step. The steps titled "Check … by hand" and "Look at it" are done by whoever coordinates the plan, after the task's commit; a task's implementer skips them and says so in the report.

## What the code does today

Facts the tasks rely on, read from the repository on 2026-12-28:

- `ListDetailViewModel.toggle(_:)` writes `!stored` and reads `stored` when it runs. Two calls before the database emits both write the same value.
- A ticked row belongs to a different `ForEach` once it is picked up, so SwiftUI rebuilds it and any `@State` on the old row is lost.
- `ListsViewModel` holds one flag per sheet (`isChooserPresented`, `isNamingList`, `isVoicePresented`, `authPrompt`, `authRoute`, `renamingList`, the two join flags, `profileRequested`) and `ListsView` has one `.sheet` or `.overlay` per flag. `ListsView` also tracks `isAwaitingSheetDismissal` with a 2 s timeout so a push waits for a closing sheet.
- The detail screen keeps `showingAdd` and `editingItem` in view `@State` and the rest in `ListDetailChromeModel`.
- `AppColors.shadow` is black at full alpha in light mode and fully clear in dark mode.
- `ScreenTrackingTests` already hosts `RootView` in a window and taps through sheets by accessibility label.

## Review Focus

1. **Rapid taps on one tick.** Writes go out in tap order, one at a time, and the row ends as the last tap says.
2. **Leaving the list, or the row moving, before the write.** The tick is still saved.
3. **A write that fails.** The row shows the stored value as soon as the failure is reported, and the error is shown.
4. **One sheet handing off to another, a sheet swiped away, a sheet cancelled.** The next sheet appears every time, and nothing appears after a cancel.
5. **Largest accessibility text size.** Sheets scroll, their buttons stay reachable, and the list title is not truncated.

### Where each requirement is checked

| Requirement | Automated | By hand |
|---|---|---|
| 1 Rapid taps | `TickWritesTests.testTwoQuickTapsWriteTrueThenFalseInOrder`, `…testATapDuringAWriteIsWrittenAfterIt`, `…testANewTapDuringTheGraceKeepsItsLook`, `ListDetailTickTests.testTwoQuickTicksLeaveTheRowWhereItWasAndWriteBoth` | Task 6 Step 9 |
| 2 Leaving or moving | `TickWritesTests.testTheWriteHappensAfterItsOwnerIsGone`, `ListDetailTickTests.testAPendingRowStaysInItsSection`, `…testLeavingTheScreenStillSavesTheTick` | Task 6 Step 9 |
| 3 Failed write | `TickWritesTests.testAFailedLastWriteEndsTheMomentAtOnce`, `…testAFailedFirstWriteDoesNotStopTheSecond`, `ListDetailTickTests.testAFailedTickShowsTheErrorAndTheStoredValue` | none needed |
| 4 Sheet handoffs | `SheetHandoffTests` (9), the five handoff cases in `ShoppingListViewModelTests`, the four in `ListDetailChromeTests`, `SheetPresentationTests` (5) | Task 11 Step 9 (finger swipe, voice "type instead") |
| 5 Largest text | `FittedSheetTests.testTallContentOpensLarge`, `SheetLayoutTests.testActionsStackAtAccessibilitySizes`, `AddItemSheetTests.testBothButtonsAreThereAtTheLargestTextSize`, `ListDetailHeaderTests.testALongNameIsLaidOutInFullAtTheLargestSize` | Task 7 Step 11, Task 12 Step 8, Task 13 Step 9 |
| Reduce Motion | `PressFeedbackTests`, `ListDetailMotionTests`, `TabPillMotionTests` | Task 6 Step 10, Task 15 Step 10 |
| A long press never also taps | `PressInteractionTests.testALongPressIsNotAlsoATap` | Task 3 Step 10 |

---

### Task 0: Preflight

**Files:** none changed; the spec and plans are committed.

- [ ] **Step 1: Confirm the working tree is clean.** Run `git status --short`. Expected: only the untracked `docs/superpowers/` files of this work. If anything else is listed, stop and ask the owner.

- [ ] **Step 2: Confirm the prerequisite work is in the branch.**

```bash
git grep -n "sheetDidClose" HEAD -- BabeGetThis/Features/Lists/ListsView.swift
```

```bash
git grep -n "placement: .principal" HEAD -- BabeGetThis/Features/ListDetail/ListDetailPlaceholderView.swift
```

Expected: each prints at least one line. If either prints nothing, stop: commit `faa1571` ("Fix the problems found in the first end-to-end run of the Prod build") is not in the branch, and Tasks 9, 10 and 13 build on it.

- [ ] **Step 3: Cut the branch in its own worktree.** `git worktree add ../ios-work/feel-polish -b feature/ios-feel-polish faa1571`, then copy `Config/Secrets.xcconfig` and the three documents into it.

- [ ] **Step 4: Create the simulator.** `xcrun simctl create "BGT Feel Polish" "iPhone 18 Pro"`. Expected: a device id.

- [ ] **Step 5: Record the baseline.** `./scripts/verify.sh "BGT Feel Polish"`. Expected: `VERIFY PASS: N tests, 0 failures`. Note N. A failure here is not this plan's to fix: stop and tell the owner.

- [ ] **Step 6: Commit the documents.**

```bash
git add docs/superpowers/specs/2026-12-28-ios-feel-and-pebble-identity-design.md docs/superpowers/plans/2026-12-28-ios-feel-polish.md docs/superpowers/plans/2026-12-28-ios-pebble-identity.md
git commit -m "Add the iOS feel and pebble identity spec and plans"
```

---

### Task 1: Native haptics

**Files:**
- Modify: `BabeGetThis/Core/DesignSystem/Components/Haptics.swift`
- Modify: `BabeGetThis/Features/Lists/ListsView.swift` (the tab pill's `play(.medium)`)
- Modify: `harness/features.json` (the `HapticsTests/testHapticMapMatchesAndroid` reference)
- Test: `BabeGetThisTests/DesignSystem/ComponentTests.swift` (`HapticsTests`)

**Interfaces:**
- Produces: `enum Haptic { case selection, light, medium, heavy, success }` and
  `enum HapticEffect { case selectionChanged, lightImpact, mediumImpact, heavyImpact, successNotification }`.

- [ ] **Step 1: Replace `testHapticMapMatchesAndroid` with the failing test**

```swift
func testHapticMapUsesNativeEffects() {
    XCTAssertEqual(Haptic.selection.effect, .selectionChanged)
    XCTAssertEqual(Haptic.light.effect, .lightImpact)
    XCTAssertEqual(Haptic.medium.effect, .mediumImpact)
    XCTAssertEqual(Haptic.heavy.effect, .heavyImpact)
    XCTAssertEqual(Haptic.success.effect, .successNotification)
    XCTAssertEqual(Haptic.allCases.count, 5)
}
```

- [ ] **Step 2: Run `HapticsTests`.** Expected: `VERIFY FAIL`, "type 'Haptic' has no member 'selection'".
- [ ] **Step 3: Extend `Haptic` and `HapticEffect`** with the mapping the test states.
- [ ] **Step 4: Play the new effects in `SystemHapticPlayer`:** `UISelectionFeedbackGenerator().selectionChanged()`, `UIImpactFeedbackGenerator(style: .heavy)`, `UINotificationFeedbackGenerator().notificationOccurred(.success)`.
- [ ] **Step 5: Play `.selection` when a tab pill is tapped** in `ListsView` (it was `.medium`).
- [ ] **Step 6: Rename the test in `harness/features.json`.**
- [ ] **Step 7: Run `HapticsTests`.** Expected: `VERIFY PASS: 1 tests, 0 failures`.
- [ ] **Step 8: Commit** — `git commit -m "Play the native selection, heavy and success haptics"`

---

### Task 2: One card surface with visible depth

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/CardSurface.swift`
- Modify: `BabeGetThis/Core/DesignSystem/AppMetrics.swift`, `BabeGetThis/Features/Lists/ListsView.swift` (`ListCard`), `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`ProgressCardView`, `ItemCardView`, `GroupHeaderView`)
- Test: `BabeGetThisTests/DesignSystem/CardSurfaceTests.swift`, `BabeGetThisTests/ThemeTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // AppMetrics
  static let cardBorderWidth: CGFloat = 0.5
  static let cardBorderOpacity: Double = 0.6

  enum Elevation: CaseIterable { case flat, card, raised
      var shadowOpacity: Double; var shadowRadius: CGFloat; var shadowY: CGFloat }
  extension View {
      func cardSurface(_ fill: Color = AppColors.surfaceContainerLow,
                       radius: CGFloat = AppMetrics.cardRadius,
                       elevation: Elevation = .card,
                       isBordered: Bool = true) -> some View
  }
  ```

- [ ] **Step 1: Write the failing elevation test**

```swift
final class CardSurfaceTests: XCTestCase {
    func testElevationValues() {
        XCTAssertEqual(Elevation.flat.shadowOpacity, 0)
        XCTAssertEqual(Elevation.card.shadowOpacity, 0.08)
        XCTAssertEqual(Elevation.card.shadowRadius, 6)
        XCTAssertEqual(Elevation.card.shadowY, 2)
        XCTAssertEqual(Elevation.raised.shadowOpacity, 0.14)
        XCTAssertEqual(Elevation.raised.shadowRadius, 10)
        XCTAssertEqual(Elevation.raised.shadowY, 4)
    }
}
```

- [ ] **Step 2: Pin the shadow colour the dark-mode depth depends on,** in `ThemeTests`:

```swift
func testShadowIsBlackInLightAndClearInDark() throws {
    let shadow = try XCTUnwrap(UIColor(named: "Shadow", in: .main, compatibleWith: nil))
    var white: CGFloat = 0, alpha: CGFloat = 0
    shadow.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getWhite(&white, alpha: &alpha)
    XCTAssertEqual(white, 0); XCTAssertEqual(alpha, 1)
    shadow.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
    XCTAssertEqual(alpha, 0)
}
```

- [ ] **Step 3: Run `CardSurfaceTests` and `ThemeTests`.** Expected: `VERIFY FAIL`, "cannot find 'Elevation' in scope". The shadow test describes the asset as it is today and passes once the target compiles.
- [ ] **Step 4: Add the two `AppMetrics` values.**
- [ ] **Step 5: Implement `Elevation` and `cardSurface`.** The modifier draws the fill in a continuous rounded rectangle, an `AppColors.outline.opacity(AppMetrics.cardBorderOpacity)` border of `AppMetrics.cardBorderWidth` when `isBordered`, and a shadow of `AppColors.shadow.opacity(elevation.shadowOpacity)`. In dark mode that colour is clear, so depth there comes from the lighter card fill alone, as Android's does.
- [ ] **Step 6: Adopt it in `ListCard`** (`.card`).
- [ ] **Step 7: Adopt it in `ProgressCardView`** (`.raised`; unbordered when all done; keep the pulse overlay).
- [ ] **Step 8: Adopt it in `ItemCardView`** (radius `AppMetrics.tileRadius`; picked up → `AppColors.surfaceContainer`, `.flat`, unbordered).
- [ ] **Step 9: Raise the `GroupHeaderView` rule** from `outline.opacity(0.3)` to `outline.opacity(AppMetrics.cardBorderOpacity)`.
- [ ] **Step 10: Run `CardSurfaceTests`, `ThemeTests`, `ProgressCardTests` and `AccessibilityTextSizeTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 11: Look at it in light mode.** Cards on the lists and detail screens show a soft shadow and a visible edge.
- [ ] **Step 12: Look at it in dark mode** (`xcrun simctl ui "BGT Feel Polish" appearance dark`). Cards have no shadow and still read as raised from the background. Set `appearance light` again.
- [ ] **Step 13: Commit** — `git commit -m "Give cards one surface style with visible depth"`

---

### Task 3: Press feedback on cards

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/PressFeedback.swift`
- Modify: `BabeGetThis/Core/DesignSystem/AppMetrics.swift`, `BabeGetThis/Features/Lists/ListsView.swift` (`ListsPaneView`), `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`ItemCardView`), `BabeGetThis/Features/Lists/CreateListChooserSheet.swift` (`ChooserTile`)
- Test: `BabeGetThisTests/DesignSystem/PressFeedbackTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // AppMetrics
  static let pressedScale: CGFloat = 0.97
  static let pressedOpacity: Double = 0.85
  static let longPressDuration: TimeInterval = 0.5

  struct PressLook: Equatable { let scale: CGFloat; let opacity: Double
      init(isPressed: Bool, reduceMotion: Bool) }

  /// Decides what one touch becomes. SwiftUI reports the press, the long press and the tap
  /// separately; this makes sure a touch that long-pressed never also taps.
  struct PressInteraction: Equatable {
      enum Outcome: Equatable { case none, tap, longPress }
      private(set) var isPressed = false
      mutating func pressingChanged(_ isPressing: Bool)
      mutating func longPressRecognised() -> Outcome
      mutating func tapRecognised() -> Outcome
  }

  extension View {
      func pressFeedback(onTap: @escaping () -> Void, onLongPress: (() -> Void)? = nil) -> some View
  }
  struct PressableButtonStyle: ButtonStyle
  ```
  `pressFeedback` also makes the view's default accessibility action run `onTap`, so VoiceOver activation never depends on a gesture.

- [ ] **Step 1: Write the failing look tests**

```swift
final class PressFeedbackTests: XCTestCase {
    func testRestingLookIsUntouched() {
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: false).scale, 1)
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: false).opacity, 1)
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: true), PressLook(isPressed: false, reduceMotion: false))
    }
    func testPressedShrinks() {
        let look = PressLook(isPressed: true, reduceMotion: false)
        XCTAssertEqual(look.scale, AppMetrics.pressedScale); XCTAssertEqual(look.opacity, 1)
    }
    func testPressedUnderReduceMotionDimsInsteadOfShrinking() {
        let look = PressLook(isPressed: true, reduceMotion: true)
        XCTAssertEqual(look.scale, 1); XCTAssertEqual(look.opacity, AppMetrics.pressedOpacity)
    }
}
```

- [ ] **Step 2: Write the failing gesture-decision tests**

```swift
final class PressInteractionTests: XCTestCase {
    func testATapIsATap() {
        var press = PressInteraction()
        press.pressingChanged(true); XCTAssertTrue(press.isPressed)
        press.pressingChanged(false); XCTAssertFalse(press.isPressed)
        XCTAssertEqual(press.tapRecognised(), .tap)
    }
    func testATapThatNeverReportedPressingStillTaps() {
        var press = PressInteraction()
        XCTAssertEqual(press.tapRecognised(), .tap)
    }
    func testALongPressIsNotAlsoATap() {
        var press = PressInteraction()
        press.pressingChanged(true)
        XCTAssertEqual(press.longPressRecognised(), .longPress)
        press.pressingChanged(false)
        XCTAssertEqual(press.tapRecognised(), .none)
    }
    func testOneLongPressPerTouch() {
        var press = PressInteraction()
        press.pressingChanged(true)
        _ = press.longPressRecognised()
        XCTAssertEqual(press.longPressRecognised(), .none)
    }
    func testTheNextTouchTapsAgain() {
        var press = PressInteraction()
        press.pressingChanged(true); _ = press.longPressRecognised(); press.pressingChanged(false)
        press.pressingChanged(true); press.pressingChanged(false)
        XCTAssertEqual(press.tapRecognised(), .tap)
    }
    func testAPressCancelledByAScrollOrSwipeEndsThePressedLook() {
        var press = PressInteraction()
        press.pressingChanged(true); press.pressingChanged(false)
        XCTAssertFalse(press.isPressed)       // SwiftUI recognised no tap, so no outcome is asked for
    }
}
```

- [ ] **Step 3: Write the failing VoiceOver and swipe tests**

```swift
@MainActor
final class PressFeedbackHostedTests: XCTestCase {
    func testVoiceOverActivationTapsAndNeverLongPresses() throws {
        var taps = 0, longPresses = 0
        let hosted = HostedView(Text("Milk").pressFeedback(onTap: { taps += 1 }, onLongPress: { longPresses += 1 }))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: "Milk")).accessibilityActivate())
        XCTAssertEqual(taps, 1); XCTAssertEqual(longPresses, 0)
    }
    func testInsideASwipeableCardTheSwipeActionsAndTheTapBothWork() throws {
        var taps = 0, deletes = 0
        let hosted = HostedView(SwipeableCard(onSwipeLeft: { deletes += 1 }, haptics: RecordingHapticPlayer()) {
            Text("Milk").pressFeedback(onTap: { taps += 1 })
        })
        let card = try XCTUnwrap(hosted.element(labelled: "Milk"))
        XCTAssertEqual((card.accessibilityCustomActions ?? []).map(\.name), ["Delete"])
        XCTAssertTrue(card.accessibilityActivate())
        XCTAssertEqual(taps, 1); XCTAssertEqual(deletes, 0)
    }
}
```

- [ ] **Step 4: Run the three classes.** Expected: `VERIFY FAIL`, "cannot find 'PressLook' in scope".
- [ ] **Step 5: Add the three `AppMetrics` values, then implement `PressLook` and `PressInteraction`.** A long press is remembered until the next `pressingChanged(true)`.
- [ ] **Step 6: Implement `pressFeedback` and `PressableButtonStyle`.** The press and the long press come from one `onLongPressGesture(minimumDuration:perform:onPressingChanged:)`; the tap from `onTapGesture`; each callback goes through `PressInteraction` and only its outcome runs `onTap` or `onLongPress`. With no `onLongPress` the minimum duration is `.infinity`, so a hold of any length ends as a tap. The look animates with `.spring(response: 0.25, dampingFraction: 0.7)`, and switches without animation under Reduce Motion.
- [ ] **Step 7: Adopt it on the list card.** In `ListsPaneView` the `onTapGesture` + `onLongPressGesture` pair becomes `pressFeedback(onTap: { onOpen(list) }, onLongPress: { medium haptic; onRename(list.id) })`. Drop the card's own default `accessibilityAction`; keep the button trait and the named Rename action.
- [ ] **Step 8: Adopt it on the item card and the chooser tile.** `ItemCardView`: `.onTapGesture(perform: onEdit)` becomes `pressFeedback(onTap: onEdit)`. `ChooserTile`: `.buttonStyle(.plain)` becomes `PressableButtonStyle()`.
- [ ] **Step 9: Run `PressFeedbackTests`, `PressInteractionTests`, `PressFeedbackHostedTests`, `SwipeableCardTests`, `ItemCardTests` and `ItemEditTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 10: Check the real gestures by hand,** with `-sampleData`. Each line is one check:
  - Tap a list card: it shrinks, springs back and opens.
  - Hold a list card for one second, then lift: Rename opens and the list does not.
  - Hold an item card for two seconds, then lift: the editor opens once.
  - Put a finger on a card and scroll: the card springs back and nothing opens.
  - Swipe a list card left: it is deleted and does not open. Undo.
  - Swipe an item right: it is ticked and the editor does not open.
- [ ] **Step 11: Commit** — `git commit -m "Make cards respond to a press"`

---

### Task 4: Pending ticks and their writes

**Files:**
- Create: `BabeGetThis/Features/ListDetail/TickMoment.swift`, `BabeGetThis/Features/ListDetail/TickWrites.swift`
- Create (tests): `BabeGetThisTests/Support/ManualClock.swift`, `BabeGetThisTests/ListDetail/TickMomentTests.swift`, `BabeGetThisTests/ListDetail/TickWritesTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// One item's tick between the first tap and the store catching up.
  struct TickMoment: Equatable {
      static let settleDelay: Duration = .milliseconds(350)
      static let confirmationGrace: Duration = .milliseconds(500)
      let origin: Bool                    // the stored value when the first tap landed
      private(set) var shown: Bool        // what the row looks like now
      init(stored: Bool)                  // the first tap: shown = !stored
      mutating func tapAgain()
      var isBackAtOrigin: Bool { get }
      func isConfirmed(byStored stored: Bool) -> Bool    // stored == shown, and shown != origin
  }

  /// Owns every pending tick of one list and writes them, one item at a time, in tap order.
  @MainActor @Observable
  final class TickWrites {
      typealias Write = @MainActor (_ itemId: String, _ isPickedUp: Bool) async -> Bool   // false: the write failed
      init(clock: any Clock<Duration> = ContinuousClock(),
           write: @escaping Write,
           onMomentEnded: @escaping @MainActor (_ itemId: String) -> Void = { _ in })
      private(set) var moments: [String: TickMoment]
      func tap(_ itemId: String, stored: Bool)
      func storeChanged(_ stored: [String: Bool])        // every item's stored value, after each emission
      func cancel(_ itemId: String)                      // the item is being deleted
      func shown(_ itemId: String, stored: Bool) -> Bool
      func placement(_ itemId: String, stored: Bool) -> Bool   // origin while a moment exists, else stored
      var isIdle: Bool { get }                           // nothing queued, writing or waiting
  }

  // Tests
  final class ManualClock: Clock, @unchecked Sendable {   // time moves only when a test says so
      func advance(by duration: Duration)
  }
  ```

The rules `TickWrites` follows, which the signatures alone do not fix:

1. A tap creates the item's moment or flips it, and queues one write of the value now shown. If nothing was queued or being written for that item at that instant, the write is marked to wait `TickMoment.settleDelay` first.
2. Each item has at most one worker. It takes the queue in order, one write at a time, waiting the settle delay before a marked write and not before an unmarked one.
3. A write's result does not stop the queue: every queued value is written.
4. When the queue is empty: if the last write failed, the moment ends at once. If it succeeded and the stored value already confirms the moment, it ends at once. Otherwise the worker waits `TickMoment.confirmationGrace`, counted from that write's return. A new tap or a confirming store change ends the wait early. If the wait runs out with no tap, the moment ends.
5. `storeChanged` ends a moment, and its wait, when its queue is empty, no write is running and the stored value confirms it.
6. There are no other timers. Only the item's own worker and `storeChanged` can end its moment, so an old wait can never end a newer tap's moment.
7. A running worker keeps `TickWrites` alive until it is idle. `TickWrites` must not keep its owner alive.

A failed write therefore has no recovery deadline: the row is back on the stored value in the same main-actor turn the failure is reported. The 500 ms grace applies only after a successful write and starts when that write returns, not at the tap.

- [ ] **Step 1: Write `ManualClock`.** `sleep(until:tolerance:)` suspends until `advance(by:)` has moved `now` to the deadline, returns at once for a deadline already passed, and throws `CancellationError` when its task is cancelled.

- [ ] **Step 2: Write the failing `TickMomentTests`**

```swift
final class TickMomentTests: XCTestCase {
    func testTheFirstTapShowsTheOppositeOfWhatIsStored() {
        let moment = TickMoment(stored: false)
        XCTAssertFalse(moment.origin); XCTAssertTrue(moment.shown); XCTAssertFalse(moment.isBackAtOrigin)
    }
    func testASecondTapGoesBackToTheOrigin() {
        var moment = TickMoment(stored: false); moment.tapAgain()
        XCTAssertFalse(moment.shown); XCTAssertTrue(moment.isBackAtOrigin)
    }
    func testOnlyAChangedStoredValueConfirms() {
        let ticked = TickMoment(stored: false)
        XCTAssertTrue(ticked.isConfirmed(byStored: true)); XCTAssertFalse(ticked.isConfirmed(byStored: false))
        var backAgain = ticked; backAgain.tapAgain()
        XCTAssertFalse(backAgain.isConfirmed(byStored: false), "a stale stored value looks the same as a confirmed one")
    }
}
```

- [ ] **Step 3: Write the failing `TickWritesTests`.** The fixture: a `ManualClock`; a recording write whose calls are appended to `writes: [(id: String, value: Bool)]` and which, when `gate` is on, suspends until the test calls `release(succeeding:)`; `endedMoments: [String]` from `onMomentEnded`; `settle()`, which yields until the main actor has nothing left to run; and a `tearDown` that releases any write still held.

```swift
@MainActor
final class TickWritesTests: XCTestCase {
    func testNothingIsWrittenBeforeTheSettleDelay() async {
        ticks.tap("a", stored: false); await settle()
        XCTAssertTrue(ticks.shown("a", stored: false)); XCTAssertEqual(writes.count, 0)
        clock.advance(by: .milliseconds(349)); await settle()
        XCTAssertEqual(writes.count, 0)
        clock.advance(by: .milliseconds(1)); await settle()
        XCTAssertEqual(writes.map(\.value), [true])
    }
    func testTwoQuickTapsWriteTrueThenFalseInOrder() async {
        ticks.tap("a", stored: false); ticks.tap("a", stored: false)
        XCTAssertFalse(ticks.shown("a", stored: false))
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }
    func testATapDuringAWriteIsWrittenAfterIt() async {
        gate = true
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(writes.count, 1)                       // the first write is in flight
        ticks.tap("a", stored: false); await settle()
        XCTAssertEqual(writes.count, 1, "writes for one item never overlap")
        release(succeeding: true); await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
        XCTAssertFalse(ticks.shown("a", stored: false))
    }
    func testAnEarlierWriteFinishingKeepsTheNewerLook() async {
        gate = true
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        ticks.tap("a", stored: false)
        release(succeeding: true); await settle()
        ticks.storeChanged(["a": true])                       // the first write lands in the store
        XCTAssertFalse(ticks.shown("a", stored: true), "the second tap's look survives")
        XCTAssertFalse(ticks.placement("a", stored: true), "and the row stays where it started")
    }
    func testAConfirmedTickEndsWhenTheStoreCatchesUp() async {
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertNotNil(ticks.moments["a"])
        ticks.storeChanged(["a": true]); await settle()
        XCTAssertNil(ticks.moments["a"]); XCTAssertEqual(endedMoments, ["a"]); XCTAssertTrue(ticks.isIdle)
    }
    func testAnUnconfirmedTickEndsAfterTheGrace() async {
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        clock.advance(by: .milliseconds(499)); await settle()
        XCTAssertNotNil(ticks.moments["a"])
        clock.advance(by: .milliseconds(1)); await settle()
        XCTAssertNil(ticks.moments["a"]); XCTAssertTrue(ticks.isIdle)
    }
    func testANewTapDuringTheGraceKeepsItsLook() async {
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        clock.advance(by: .milliseconds(200)); await settle()
        ticks.tap("a", stored: false)                         // 200 ms into the first write's grace
        clock.advance(by: .milliseconds(300)); await settle() // where that grace would have run out
        XCTAssertNotNil(ticks.moments["a"], "an older wait must not end a newer tap's moment")
        XCTAssertEqual(writes.map(\.value), [true], "the new tap is still inside its own settle delay")
        clock.advance(by: .milliseconds(50)); await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }
    func testATickRightAfterAConfirmedOneStillWaitsTheSettleDelay() async {
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        ticks.storeChanged(["a": true]); await settle()
        ticks.tap("a", stored: true)
        clock.advance(by: .milliseconds(349)); await settle()
        XCTAssertEqual(writes.count, 1)
        clock.advance(by: .milliseconds(1)); await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }
    func testAFailedLastWriteEndsTheMomentAtOnce() async {
        gate = true
        ticks.tap("a", stored: false); clock.advance(by: TickMoment.settleDelay); await settle()
        release(succeeding: false); await settle()
        XCTAssertNil(ticks.moments["a"]); XCTAssertFalse(ticks.shown("a", stored: false))
        XCTAssertTrue(ticks.isIdle, "no clock time passed since the failure")
    }
    func testAFailedFirstWriteDoesNotStopTheSecond() async {
        gate = true
        ticks.tap("a", stored: false); ticks.tap("a", stored: false)
        clock.advance(by: TickMoment.settleDelay); await settle()
        release(succeeding: false); await settle()
        release(succeeding: true); await settle()
        XCTAssertEqual(writes.map(\.value), [true, false])
    }
    func testItemsDoNotWaitForEachOther() async {
        gate = true
        ticks.tap("a", stored: false); ticks.tap("b", stored: true)
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(Set(writes.map(\.id)), ["a", "b"])
    }
    func testCancellingAnItemDropsItsQueuedWrite() async {
        ticks.tap("a", stored: false); ticks.cancel("a")
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(writes.count, 0); XCTAssertNil(ticks.moments["a"])
    }
    func testTheWriteHappensAfterItsOwnerIsGone() async {
        var owned: TickWrites? = makeTicks()
        owned?.tap("a", stored: false)
        owned = nil                                           // the screen and its view model are gone
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(writes.map(\.value), [true])
    }
}
```

- [ ] **Step 4: Run `TickMomentTests` and `TickWritesTests`.** Expected: `VERIFY FAIL`, "cannot find 'TickMoment' in scope".
- [ ] **Step 5: Implement `TickMoment`.**
- [ ] **Step 6: Implement `TickWrites`** to the seven rules above.
- [ ] **Step 7: Run both classes.** Expected: `VERIFY PASS: 3 tests` and `VERIFY PASS: 13 tests`, 0 failures.
- [ ] **Step 8: Commit** — `git commit -m "Queue ticks per item and write them in tap order"`

---

### Task 5: The view model owns the tick

**Files:**
- Modify: `BabeGetThis/Features/ListDetail/ListDetailViewModel.swift`, `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`ItemCardActions.forItem`)
- Modify (tests): `BabeGetThisTests/ListDetail/ListDetailTestSupport.swift` (`FakeListDetailItemsSource`)
- Test: `BabeGetThisTests/ListDetail/ListDetailTickTests.swift`

**Interfaces:**
- Consumes: `TickWrites`, `TickMoment`, `ManualClock` (Task 4).
- Produces:
  ```swift
  // ListDetailViewModel
  init(listId: String, source: any ListDetailItemsSource, analytics: any ListDetailAnalytics,
       haptics: any HapticPlaying = SystemHapticPlayer(), clock: any Clock<Duration> = ContinuousClock())
  func tick(_ id: String)                              // the circle, the swipe and VoiceOver all call this
  func isShownPickedUp(_ item: ShoppingItem) -> Bool
  var hasPendingTicks: Bool { get }
  // toggle(_:) stays: one immediate write of the opposite of the stored value.

  // FakeListDetailItemsSource
  var holdsToggles = false
  func releaseToggle(_ result: Result<Void, AppError> = .success(()))
  ```
  While an item has a moment, its `ShoppingItem.isPickedUp` in `content` is the moment's `origin`, so the row stays in its section and the progress count waits; `isShownPickedUp` gives its look.

- [ ] **Step 1: Give the fake a gate.** With `holdsToggles` on, `togglePickedUp` records the call and suspends until `releaseToggle` supplies its result.

- [ ] **Step 2: Write the failing tests.** The fixture: `source = FakeListDetailItemsSource()`, `clock = ManualClock()`, `model: ListDetailViewModel!` built with both, `observation`, a task running `model.observeItems()`, `show(_:)`, which sends rows and waits until the model has them, and `settle()` as in Task 4.

```swift
@MainActor
final class ListDetailTickTests: XCTestCase {
    func testATickLooksDoneAtOnceAndIsWrittenAfterTheDelay() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        XCTAssertTrue(model.isShownPickedUp(model.items[0])); XCTAssertTrue(source.toggled.isEmpty)
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true])
    }
    func testAPendingRowStaysInItsSection() async {
        await show([TestData.storedItem("a"), TestData.storedItem("b")])
        model.tick("a")
        XCTAssertEqual(model.activeItems.map(\.id), ["a", "b"]); XCTAssertEqual(model.pickedUpCount, 0)
        clock.advance(by: TickMoment.settleDelay); await settle()
        await show([TestData.storedItem("a", isPickedUp: true), TestData.storedItem("b")])
        XCTAssertEqual(model.completedItems.map(\.id), ["a"]); XCTAssertFalse(model.hasPendingTicks)
    }
    func testTwoQuickTicksLeaveTheRowWhereItWasAndWriteBoth() async {
        await show([TestData.storedItem("a")])
        model.tick("a"); model.tick("a")
        clock.advance(by: TickMoment.settleDelay); await settle()
        await show([TestData.storedItem("a", isPickedUp: true)])    // the first write shows up late
        XCTAssertEqual(model.activeItems.map(\.id), ["a"], "the row never visits Completed")
        XCTAssertFalse(model.isShownPickedUp(model.items[0]))
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true, false])
    }
    func testOverlappingTicksAreWrittenOneAtATime() async {
        source.holdsToggles = true
        await show([TestData.storedItem("a")])
        model.tick("a"); clock.advance(by: TickMoment.settleDelay); await settle()
        model.tick("a"); await settle()
        XCTAssertEqual(source.toggled.count, 1, "the second write waits for the first")
        source.releaseToggle(); await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true, false])
        source.releaseToggle()
    }
    func testAFailedTickShowsTheErrorAndTheStoredValue() async {
        await show([TestData.storedItem("a")])
        source.toggleResult = .failure(.unknown())
        model.tick("a"); clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertFalse(model.isShownPickedUp(model.items[0])); XCTAssertFalse(model.hasPendingTicks)
    }
    func testLeavingTheScreenStillSavesTheTick() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        observation.cancel(); model = nil                     // the screen is popped
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [true])
    }
    func testFinishingAListCelebratesWhenTheTickSettlesNotBefore() async {
        await show([TestData.storedItem("a")])
        model.tick("a")
        XCTAssertEqual(model.completionCount, 0)
        clock.advance(by: TickMoment.settleDelay); await settle()
        await show([TestData.storedItem("a", isPickedUp: true)])
        XCTAssertEqual(model.completionCount, 1)
    }
    func testDeletingAnItemDropsItsPendingTick() async {
        await show([TestData.storedItem("a")])
        model.tick("a"); await model.delete("a")
        clock.advance(by: TickMoment.settleDelay); await settle()
        XCTAssertTrue(source.toggled.isEmpty); XCTAssertEqual(source.deleted, ["a"])
    }
}
```

- [ ] **Step 3: Run `ListDetailTickTests`.** Expected: `VERIFY FAIL`, "value of type 'ListDetailViewModel' has no member 'tick'".
- [ ] **Step 4: Add `clock` to the initialiser and build the view model's `TickWrites`.** Its write closure captures the source, the analytics and the list id, and reaches the view model only weakly (to set `errorMessage`), so a pending write outlives the screen without a retain cycle.
- [ ] **Step 5: Add `tick`, `isShownPickedUp` and `hasPendingTicks`.**
- [ ] **Step 6: Build `content` from placement.** One private function turns `storedItems` into `content`, using `ticks.placement` for each row's `isPickedUp`, and runs the finished-list check. `apply(_:)` calls `ticks.storeChanged` first, then that function; `onMomentEnded` calls it too.
- [ ] **Step 7: Make `delete(_:)` cancel the item's tick** before it deletes.
- [ ] **Step 8: Route the row's toggle through `tick`.** `ItemCardActions.forItem` passes `onToggle: { model.tick(item.id) }`.
- [ ] **Step 9: Run `ListDetailTickTests`, `ListDetailViewModelTests`, `ItemCardTests` and every class under `BabeGetThisTests/ListDetail/ListCompleted` and `BabeGetThisTests/ListDetail/ShoppingItemsViewModel`.** Expected: `VERIFY PASS` for each. A test that toggled through `ItemCardActions.forItem` builds its view model with a `ManualClock` and advances it by `TickMoment.settleDelay`.
- [ ] **Step 10: Commit** — `git commit -m "Let the list's view model own pending ticks"`

---

### Task 6: The tick on screen

**Files:**
- Create: `BabeGetThis/Features/ListDetail/ListDetailMotion.swift`
- Modify: `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`ItemCardView`), `BabeGetThis/Features/ListDetail/ListDetailPlaceholderView.swift` (`itemRow`, the `model.items` animation)
- Test: `BabeGetThisTests/ListDetail/ListDetailMotionTests.swift`, `BabeGetThisTests/ListDetail/ItemSwipeEditTests.swift` (`ItemCardTests`)

**Interfaces:**
- Consumes: `ListDetailViewModel.tick`, `isShownPickedUp` (Task 5); `Haptic.light` (Task 1).
- Produces:
  ```swift
  enum ListDetailMotion {
      static let tickPeakHold: Duration = .milliseconds(120)
      static func tickPeakScale(reduceMotion: Bool) -> CGFloat     // 1.15, or 1
      static func tickPop(reduceMotion: Bool) -> Animation?        // nil under Reduce Motion
      static func rowMove(reduceMotion: Bool) -> Animation?        // nil under Reduce Motion
      static func tickFade(reduceMotion: Bool) -> Animation        // the colour and strikethrough change
  }
  struct ItemCardView { init(item: ShoppingItem, isPickedUp: Bool, onTick: @escaping () -> Void,
                             onEdit: @escaping () -> Void = {}) }
  ```
  `isPickedUp` is the look; `onTick` runs at the tap. The card no longer writes or waits.

- [ ] **Step 1: Write the failing motion tests**

```swift
final class ListDetailMotionTests: XCTestCase {
    func testTheTickPopsAndTheRowSpringsWhenMotionIsAllowed() {
        XCTAssertEqual(ListDetailMotion.tickPeakScale(reduceMotion: false), 1.15)
        XCTAssertEqual(ListDetailMotion.tickPop(reduceMotion: false),
                       .interpolatingSpring(stiffness: 1500, damping: 2 * 0.5 * sqrt(1500)))
        XCTAssertEqual(ListDetailMotion.rowMove(reduceMotion: false),
                       .interpolatingSpring(stiffness: 400, damping: 2 * sqrt(400)))
    }
    func testUnderReduceMotionTheTickDoesNotScaleAndTheRowDoesNotTravel() {
        XCTAssertEqual(ListDetailMotion.tickPeakScale(reduceMotion: true), 1)
        XCTAssertNil(ListDetailMotion.tickPop(reduceMotion: true))
        XCTAssertNil(ListDetailMotion.rowMove(reduceMotion: true))
    }
    func testTheColourChangeFadesEitherWay() {
        XCTAssertEqual(ListDetailMotion.tickFade(reduceMotion: true), .easeOut(duration: 0.22))
        XCTAssertEqual(ListDetailMotion.tickFade(reduceMotion: false), .easeOut(duration: 0.22))
    }
}
```

- [ ] **Step 2: Write the failing card tests** in `ItemCardTests`:

```swift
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
```

- [ ] **Step 3: Run `ListDetailMotionTests` and `ItemCardTests`.** Expected: `VERIFY FAIL`, "cannot find 'ListDetailMotion' in scope".
- [ ] **Step 4: Implement `ListDetailMotion`.**
- [ ] **Step 5: Change `ItemCardView`'s initialiser and make every look read `isPickedUp`:** the fill, the check, the strikethrough, the opacities, the chips, the card surface and the VoiceOver label.
- [ ] **Step 6: Pop the circle when `isPickedUp` changes.** `.onChange(of: isPickedUp)`: scale to `tickPeakScale`, and `tickPeakHold` later back to 1, both under `tickPop`. Under Reduce Motion the scale never leaves 1 and no spring runs. The card's own state change animates with `tickFade`.
- [ ] **Step 7: Build the row from the view model's look.** `itemRow` builds `ItemCardView(item: item, isPickedUp: model.isShownPickedUp(item), onTick: { SystemHapticPlayer().play(.light); model.tick(item.id) }, onEdit: actions.onEdit)`.
- [ ] **Step 8: Move rows with the spring, or not at all.** The list's `.animation(.easeOut(duration: 0.25), value: model.items)` becomes `.animation(ListDetailMotion.rowMove(reduceMotion: reduceMotion), value: model.items)`. Then run `ListDetailMotionTests`, `ItemCardTests`, `ItemEditTests` and `ListDetailTickTests`. Expected: `VERIFY PASS` for each.
- [ ] **Step 9: Check it by hand,** with `-sampleData` in "Sunday Roast". Each line is one check:
  - Tick "Red wine": the circle fills and pops where it is, the name strikes through, then the row glides to Completed and the progress bar moves.
  - Double-tap a circle quickly: it ticks, unticks, and the row never leaves its place.
  - Tap a circle five times fast: the row ends as the last tap left it and stays that way.
  - Tick an item and go back within a third of a second; reopen the list: it is ticked.
  - Swipe an item right: the same pop, then the glide.
- [ ] **Step 10: Check Reduce Motion by hand.** In the simulator's Settings → Accessibility → Motion turn on Reduce Motion. Tick an item: the circle fills with a fade and no pop, and the row appears under Completed without travelling. Turn Reduce Motion off.
- [ ] **Step 11: Commit** — `git commit -m "Pop the tick in place before its row moves"`

---

### Task 7: Sheets that fit their content, and one field style

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/FittedSheet.swift`, `BabeGetThis/Core/DesignSystem/Components/IconField.swift`
- Modify: `BabeGetThis/Core/DesignSystem/AppMetrics.swift`, `BabeGetThis/App/RootView.swift`, `BabeGetThis/Features/Auth/LoginView.swift` (drop the private `LoginFieldChrome`), `BabeGetThis/Features/Lists/CreateListChooserSheet.swift`
- Create (tests): `BabeGetThisTests/Support/ViewSizing.swift` (the `size(of:at:width:)` helper, moved out of `AccessibilityTextSizeTests`)
- Test: `BabeGetThisTests/DesignSystem/FittedSheetTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // AppMetrics
  static let sheetRadius: CGFloat = 28
  static let sheetPadding: CGFloat = 24
  static let sheetSpacing: CGFloat = 16
  static let sheetTopGap: CGFloat = 10          // what a large sheet leaves above itself
  static let fieldMinHeight: CGFloat = 52

  enum FittedSheetSizing {
      /// 0 → .medium (not measured yet); up to `maxHeight` → .height(rounded up); taller → .large.
      static func detent(contentHeight: CGFloat, maxHeight: CGFloat) -> PresentationDetent
      /// A new measurement replaces the old one only when it differs by a point or more.
      static func accepts(_ measured: CGFloat, replacing current: CGFloat) -> Bool
  }
  extension EnvironmentValues { var fittedSheetMaxHeight: CGFloat { get set } }   // default .infinity

  struct FittedSheet<Content: View, Actions: View>: View {
      init(title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions)
  }
  extension FittedSheet where Actions == EmptyView {
      init(title: String? = nil, @ViewBuilder content: () -> Content)
  }
  /// Two buttons side by side; stacked, confirm first, at the accessibility text sizes.
  struct SheetActionRow<Cancel: View, Confirm: View>: View {
      init(@ViewBuilder cancel: () -> Cancel, @ViewBuilder confirm: () -> Confirm)
  }
  struct FieldChrome: ViewModifier { init(isError: Bool = false) }
  struct IconField<Field: View>: View {
      init(systemImage: String, label: String, counter: String? = nil, isError: Bool = false,
           @ViewBuilder field: () -> Field)
  }
  // Tests
  @MainActor func size<V: View>(of view: V, at type: DynamicTypeSize, width: CGFloat = 370) -> CGSize
  ```

How `FittedSheet` behaves, which the signatures do not fix:

- **Layout.** The title is pinned at the top. The content is in a `ScrollView` with `.scrollBounceBehavior(.basedOnSize)`. The actions are a `.safeAreaInset(edge: .bottom)` of that scroll view, so they sit above the keyboard and never scroll away.
- **What is measured.** The height it asks for is the sum of three natural heights: the title's, the scroll view's *content*, and the actions'. Each is read by its own `GeometryReader` background. None of them changes when the keyboard appears or when the detent changes, so measuring cannot feed back into itself; `accepts` drops sub-point noise.
- **Short content** gets a `.height` detent of exactly that sum.
- **Tall content** (more than `fittedSheetMaxHeight`, as at the accessibility text sizes) gets `.large`, and the content scrolls between the pinned title and the pinned actions.
- **Chrome.** A visible drag indicator, `.presentationCornerRadius(AppMetrics.sheetRadius)` and `.presentationBackground(AppColors.surface)`.
- **The maximum.** `RootView` reads its own height and top safe-area inset and sets `fittedSheetMaxHeight` to `height − topInset − AppMetrics.sheetTopGap`. A sheet inherits the environment of the view that presents it.

- [ ] **Step 1: Move `size(of:at:width:)` into `BabeGetThisTests/Support/ViewSizing.swift`** as a free `@MainActor` function. Run `AccessibilityTextSizeTests`. Expected: `VERIFY PASS`, the same count as before.

- [ ] **Step 2: Write the failing sizing tests**

```swift
final class FittedSheetTests: XCTestCase {
    func testUnmeasuredContentOpensAtMedium() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 0, maxHeight: 700), .medium)
    }
    func testShortContentGetsItsOwnHeightRoundedUp() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 189.2, maxHeight: 700), .height(190))
    }
    func testContentThatExactlyFitsIsStillFitted() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 700, maxHeight: 700), .height(700))
    }
    func testTallContentOpensLarge() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 701, maxHeight: 700), .large)
    }
    func testWithNoKnownMaximumContentIsFitted() {
        XCTAssertEqual(FittedSheetSizing.detent(contentHeight: 2_000, maxHeight: .infinity), .height(2_000))
    }
    func testSubPointChangesAreIgnoredSoMeasuringCannotOscillate() {
        XCTAssertFalse(FittedSheetSizing.accepts(300.4, replacing: 300))
        XCTAssertTrue(FittedSheetSizing.accepts(301, replacing: 300))
        XCTAssertTrue(FittedSheetSizing.accepts(300, replacing: 0))
    }
}
```

- [ ] **Step 3: Write the failing layout tests**

```swift
@MainActor
final class SheetLayoutTests: XCTestCase {
    private func row() -> some View {
        SheetActionRow(cancel: { Button("Cancel") {}.buttonStyle(OutlinedButtonStyle()) },
                       confirm: { Button("Create") {}.buttonStyle(PrimaryButtonStyle()) })
    }
    func testActionsSitSideBySideAtStandardSizes() {
        XCTAssertEqual(size(of: row(), at: .large).height, AppMetrics.buttonHeight, accuracy: 0.5)
    }
    func testActionsStackAtAccessibilitySizes() {
        XCTAssertGreaterThanOrEqual(size(of: row(), at: .accessibility3).height, 2 * AppMetrics.buttonHeight)
    }
    func testAnIconFieldShowsItsLabelAndCounter() {
        let hosted = HostedView(IconField(systemImage: "cart", label: "Item name", counter: "60/60") { Text("Milk") })
        XCTAssertTrue(hosted.labels.contains("60/60"), "labels: \(hosted.labels)")
        XCTAssertTrue(hosted.labels.contains("Milk"))
    }
}
```

- [ ] **Step 4: Run both classes.** Expected: `VERIFY FAIL`, "cannot find 'FittedSheetSizing' in scope".
- [ ] **Step 5: Add the five `AppMetrics` values and implement `FittedSheetSizing` and the environment value.**
- [ ] **Step 6: Implement `FittedSheet` and `SheetActionRow`** as described above.
- [ ] **Step 7: Implement `FieldChrome` and `IconField`.** `FieldChrome` is `LoginFieldChrome` moved, with `AppMetrics.fieldMinHeight` for its 52. `IconField` shows a caption label, then the icon and field inside `FieldChrome`, then the counter at the trailing edge.
- [ ] **Step 8: Set `fittedSheetMaxHeight` in `RootView`.**
- [ ] **Step 9: Adopt it.** `LoginView` uses `FieldChrome`. `CreateListChooserSheet` wraps its two tiles in `FittedSheet { … }` and drops its own height, detent, drag indicator, corner radius and background.
- [ ] **Step 10: Run `FittedSheetTests`, `SheetLayoutTests` and `LoginViewModelTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 11: Check it by hand at both text sizes.** Default size: "Create list" opens the Type / Voice sheet at its own height with no grey strip under the tiles, and sign-in looks as before. Largest size: the same sheet is taller or large, both tiles are fully visible or reachable by scrolling, and the sheet does not resize by itself while it is open. Reset the text size.
- [ ] **Step 12: Commit** — `git commit -m "Add content-fitted sheets and a shared field style"`

---

### Task 8: A sheet handoff that waits for the dismissal

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/SheetHandoff.swift`
- Test: `BabeGetThisTests/DesignSystem/SheetHandoffTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// Which sheet a screen shows, and which one is waiting for it to finish closing.
  struct SheetHandoff<Route: Equatable>: Equatable {
      private(set) var presented: Route?
      private(set) var pending: Route?
      private(set) var isDismissing = false
      var isBusy: Bool { get }                       // a sheet is up, closing, or waiting to open
      func isRequested(_ route: Route) -> Bool       // presented or pending
      mutating func present(_ route: Route)
      mutating func dismiss()                        // the app closes it and forgets what was waiting
      mutating func swipedAway()                     // the user dragged it down
      mutating func didDismiss()                     // the sheet's onDismiss
  }
  ```
  A screen binds one `.sheet(item:)` to `presented`, calls `swipedAway()` when SwiftUI sets that binding to nil, and calls `didDismiss()` from `onDismiss`. The next sheet is presented only from `didDismiss()`, never in the same update that closes the one before.

- [ ] **Step 1: Write the failing tests** (`Route` is a test enum with cases `a`, `b`, `c`):

```swift
final class SheetHandoffTests: XCTestCase {
    func testWithNothingUpASheetOpensAtOnce() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a)
        XCTAssertEqual(sheets.presented, .a); XCTAssertTrue(sheets.isBusy); XCTAssertFalse(sheets.isDismissing)
    }
    func testASecondSheetWaitsForTheFirstToFinishClosing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b)
        XCTAssertNil(sheets.presented); XCTAssertEqual(sheets.pending, .b)
        XCTAssertTrue(sheets.isDismissing); XCTAssertTrue(sheets.isBusy)
        XCTAssertTrue(sheets.isRequested(.b)); XCTAssertFalse(sheets.isRequested(.a))
        sheets.didDismiss()
        XCTAssertEqual(sheets.presented, .b); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isDismissing)
    }
    func testItStaysBusyThroughTheWholeHandoff() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a)
        sheets.present(.b); XCTAssertTrue(sheets.isBusy)
        sheets.didDismiss(); XCTAssertTrue(sheets.isBusy)
    }
    func testASheetAskedForWhileAnotherIsStillSlidingAwayWaits() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.dismiss()
        sheets.present(.b)
        XCTAssertNil(sheets.presented); XCTAssertEqual(sheets.pending, .b)
        sheets.didDismiss(); XCTAssertEqual(sheets.presented, .b)
    }
    func testTheLatestRequestWins() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b); sheets.present(.c)
        sheets.didDismiss(); XCTAssertEqual(sheets.presented, .c)
    }
    func testSwipingASheetAwayOpensNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.swipedAway()
        XCTAssertTrue(sheets.isBusy, "still sliding away")
        sheets.didDismiss()
        XCTAssertNil(sheets.presented); XCTAssertFalse(sheets.isBusy)
    }
    func testCancellingForgetsTheSheetThatWasWaiting() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b); sheets.dismiss()
        sheets.didDismiss()
        XCTAssertNil(sheets.presented); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isBusy)
    }
    func testALateOrRepeatedDismissReportChangesNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.b)
        sheets.didDismiss(); sheets.didDismiss()
        XCTAssertEqual(sheets.presented, .b)
    }
    func testAskingForTheSheetAlreadyUpDoesNothing() {
        var sheets = SheetHandoff<Route>(); sheets.present(.a); sheets.present(.a)
        XCTAssertEqual(sheets.presented, .a); XCTAssertNil(sheets.pending); XCTAssertFalse(sheets.isDismissing)
    }
}
```

- [ ] **Step 2: Run `SheetHandoffTests`.** Expected: `VERIFY FAIL`, "cannot find 'SheetHandoff' in scope".
- [ ] **Step 3: Implement `SheetHandoff`.**
- [ ] **Step 4: Run `SheetHandoffTests`.** Expected: `VERIFY PASS: 9 tests, 0 failures`.
- [ ] **Step 5: Commit** — `git commit -m "Add a sheet handoff that waits for the dismissal"`

---

### Task 9: The lists screen presents through one route

**Files:**
- Modify: `BabeGetThis/Features/Lists/ListsViewModel.swift`, `BabeGetThis/Features/Lists/ListsView.swift`
- Test: `BabeGetThisTests/Lists/ShoppingListViewModelTests.swift`

**Interfaces:**
- Consumes: `SheetHandoff` (Task 8).
- Produces:
  ```swift
  enum ListsSheet: Identifiable, Equatable {
      case chooser, name, rename(ShoppingListSummary), voice
      case authPrompt(AuthPromptContent), join, joinAuthPrompt
      case auth(ListsViewModel.AuthRoute), profile
      var id: String { get }
  }
  // ListsViewModel
  private(set) var sheets: SheetHandoff<ListsSheet>
  var isSheetPresented: Bool { sheets.isBusy }
  func sheetSwipedAway()
  func sheetDidDismiss()
  func typeInsteadOfVoice()            // voice → name; replaces the view's two assignments
  ```
  Every existing flag (`isChooserPresented`, `isNamingList`, `isVoicePresented`, `authPrompt`, `authRoute`, `renamingList`, `isJoinDialogPresented`, `isJoinAuthPromptPresented`, `isProfilePresented`) stays as a computed property over `sheets`. Reading one answers "is this sheet up or about to be". The ones that were settable still are: `true` or a value presents, `false` or `nil` dismisses that sheet if it is the one requested. Existing tests and call sites keep compiling. In this task the name, rename, join and prompt views are still drawn as today, inside the routed sheet; Task 11 restyles them.

- [ ] **Step 1: Write the failing tests,** built with the file's `viewModel()` helper:

```swift
func testPickingTypeHandsTheChooserOffToTheNameSheet() {
    let vm = viewModel()
    vm.startCreating()
    XCTAssertEqual(vm.sheets.presented, .chooser)
    vm.pickType()
    XCTAssertNil(vm.sheets.presented); XCTAssertEqual(vm.sheets.pending, .name)
    XCTAssertTrue(vm.isSheetPresented); XCTAssertTrue(vm.isNamingList); XCTAssertFalse(vm.isChooserPresented)
    vm.sheetDidDismiss()
    XCTAssertEqual(vm.sheets.presented, .name); XCTAssertTrue(vm.isSheetPresented)
}
func testAGuestPickingVoiceGetsThePromptThenSignIn() {
    let vm = viewModel()
    vm.startCreating(); vm.pickVoice(); vm.sheetDidDismiss()
    XCTAssertEqual(vm.sheets.presented, .authPrompt(.voice))
    vm.promptSignIn()
    XCTAssertTrue(vm.isSheetPresented); XCTAssertEqual(vm.authRoute, .login)
    vm.sheetDidDismiss()
    XCTAssertEqual(vm.sheets.presented, .auth(.login))
}
func testTypeInsteadHandsVoiceOffToTheNameSheet() {
    let vm = viewModel()
    vm.isVoicePresented = true
    vm.typeInsteadOfVoice()
    XCTAssertTrue(vm.isSheetPresented)
    vm.sheetDidDismiss()
    XCTAssertEqual(vm.sheets.presented, .name)
}
func testSwipingASheetAwayPresentsNothingElse() {
    let vm = viewModel()
    vm.startCreating(); vm.sheetSwipedAway(); vm.sheetDidDismiss()
    XCTAssertNil(vm.sheets.presented); XCTAssertFalse(vm.isSheetPresented)
}
func testCancellingTheNameSheetPresentsNothingElse() {
    let vm = viewModel()
    vm.startCreating(); vm.pickType(); vm.sheetDidDismiss()
    vm.isNamingList = false; vm.sheetDidDismiss()
    XCTAssertNil(vm.sheets.presented); XCTAssertFalse(vm.isSheetPresented)
}
```

- [ ] **Step 2: Run `ShoppingListViewModelTests`.** Expected: `VERIFY FAIL`, "value of type 'ListsViewModel' has no member 'sheets'".
- [ ] **Step 3: Add `ListsSheet` and `sheets`; turn the stored flags into computed properties** over it, and make each method that set a flag call `present` or `dismiss`.
- [ ] **Step 4: Make `closeEverythingAfterSignOut()` call `sheets.dismiss()`** in place of clearing each flag.
- [ ] **Step 5: Add `sheetSwipedAway()`, `sheetDidDismiss()` and `typeInsteadOfVoice()`.**
- [ ] **Step 6: Present from one modifier in `ListsView`.** One `.sheet(item:onDismiss:)` bound to `viewModel.sheets.presented` (its setter calls `sheetSwipedAway()` for nil) switches on the route and builds the same content each old `.sheet` and dialog `.overlay` built. Remove those modifiers and overlays.
- [ ] **Step 7: Replace the view's own bookkeeping.** `isAwaitingSheetDismissal` and its `onChange` go. `open(_:)` queues the list while `viewModel.isSheetPresented`. `onDismiss` calls `viewModel.sheetDidDismiss()` and then pushes the queued list if nothing is presented.
- [ ] **Step 8: Keep the watchdog.** The 2 s `sheetSlideTimeout` task stays, keyed on `viewModel.sheets.isDismissing`, and calls the same closing function, for a dismissal that is never reported.
- [ ] **Step 9: Use `typeInsteadOfVoice()`** for the voice sheet's `onSwitchToType`.
- [ ] **Step 10: Run `ShoppingListViewModelTests`, `ShoppingListViewModelTelemetryTests`, `ListsViewModelTests`, `ScreenTrackingTests` and the classes under `BabeGetThisTests/Lists/Adoption`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 11: Commit** — `git commit -m "Present the lists screen's sheets through one route"`

---

### Task 10: The detail screen presents its chained sheets through one route

**Files:**
- Modify: `BabeGetThis/Features/ListDetail/ListDetailChromeModel.swift`, `BabeGetThis/Features/ListDetail/ListDetailPlaceholderView.swift`
- Test: `BabeGetThisTests/ListDetail/ListDetailChromeTests.swift`

**Interfaces:**
- Consumes: `SheetHandoff` (Task 8).
- Produces:
  ```swift
  enum ListDetailSheet: Identifiable, Equatable {
      case authPrompt(AuthPromptContent), auth(ListDetailChromeModel.AuthRoute), voice
      case addItem, editItem(ShoppingItem)
      var id: String { get }
  }
  // ListDetailChromeModel
  private(set) var sheets: SheetHandoff<ListDetailSheet>
  func addItemTapped()
  func edit(_ item: ShoppingItem)
  func typeInsteadOfVoice()            // voice → add item
  func sheetSwipedAway()
  func sheetDidDismiss()
  ```
  `authPrompt`, `authRoute` and `isVoicePresented` stay as computed properties over `sheets`, as in Task 9. The Share live sheet and the system share sheet keep their own modifiers: their presentation is driven by `ShareLiveViewModel` and by UIKit, and neither is ever chained to another sheet.

- [ ] **Step 1: Write the failing tests** in `ListDetailChromeTests`, with the file's existing way of building the chrome for a guest and for a signed-in account:

```swift
func testAGuestsMicOpensThePromptAndSignInFollowsIt() {
    let chrome = guestChrome()
    chrome.voiceFabTapped()
    XCTAssertEqual(chrome.sheets.presented, .authPrompt(.voice))
    chrome.promptSignIn()
    XCTAssertNil(chrome.sheets.presented); XCTAssertEqual(chrome.sheets.pending, .auth(.login))
    chrome.sheetDidDismiss()
    XCTAssertEqual(chrome.sheets.presented, .auth(.login))
}
func testTypeInsteadHandsVoiceOffToAddItem() {
    let chrome = signedInChrome()
    chrome.voiceFabTapped(); chrome.typeInsteadOfVoice(); chrome.sheetDidDismiss()
    XCTAssertEqual(chrome.sheets.presented, .addItem)
}
func testEditingOpensTheEditorForThatItem() {
    let chrome = signedInChrome()
    let milk = ShoppingItem(id: "a", name: "Milk", quantity: "1")
    chrome.edit(milk)
    XCTAssertEqual(chrome.sheets.presented, .editItem(milk))
}
func testSwipingAddItemAwayOpensNothing() {
    let chrome = signedInChrome()
    chrome.addItemTapped(); chrome.sheetSwipedAway(); chrome.sheetDidDismiss()
    XCTAssertNil(chrome.sheets.presented); XCTAssertFalse(chrome.sheets.isBusy)
}
```

- [ ] **Step 2: Run `ListDetailChromeTests`.** Expected: `VERIFY FAIL`, "value of type 'ListDetailChromeModel' has no member 'sheets'".
- [ ] **Step 3: Add `ListDetailSheet`, `sheets` and the five methods; make the three flags computed.**
- [ ] **Step 4: Present from one modifier in `ListDetailScreen`.** One `.sheet(item:onDismiss:)` replaces the auth, voice, add and edit sheets and the sign-in prompt overlay.
- [ ] **Step 5: Remove the view's `showingAdd` and `editingItem` state.** The "+ Add" button and the first-item prompt call `chrome.addItemTapped()`, a row's edit calls `chrome.edit(item)`, and the voice sheet's `onSwitchToType` calls `chrome.typeInsteadOfVoice()`.
- [ ] **Step 6: Run `ListDetailChromeTests`, `ItemEditTests`, `ScreenTrackingTests` and the classes under `BabeGetThisTests/ListDetail/LeaveEmpty`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 7: Commit** — `git commit -m "Present the list screen's chained sheets through one route"`

---

### Task 11: Name, join and sign-in prompts as designed sheets

**Files:**
- Modify: `BabeGetThis/Features/Lists/CreateListDialog.swift`, `BabeGetThis/Features/Lists/AuthPromptDialog.swift`, `BabeGetThis/Features/Share/JoinListDialog.swift` (the views only; `CreateListDialogState` is untouched)
- Create (tests): `BabeGetThisTests/App/AppHost.swift`, `BabeGetThisTests/App/SheetPresentationTests.swift`
- Modify (tests): `BabeGetThisTests/Telemetry/ScreenTrackingTests.swift` (uses `AppHost`), `BabeGetThisTests/Lists/CreateListDialogFieldTests.swift`

**Interfaces:**
- Consumes: `FittedSheet`, `SheetActionRow`, `FieldChrome` (Task 7); the routes of Tasks 9 and 10.
- Produces:
  ```swift
  /// Hosts `RootView` in a window, as ScreenTrackingTests did privately.
  @MainActor final class AppHost {
      init(_ container: AppContainer) throws
      func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) async throws
      func waitFor(_ label: String, file: StaticString = #filePath, line: UInt = #line) async
      func waitUntil(_ message: String, file: StaticString = #filePath, line: UInt = #line,
                     _ condition: () -> Bool) async
      var labels: [String] { get }                 // every accessibility label in the window, sheets included
      var isShowingASheet: Bool { get }            // the root controller is presenting something
  }
  ```
  `CreateListDialog`, `AuthPromptDialog` and `JoinListDialog` keep their names and initialisers and become plain sheet content: no scrim, no `ZStack`, no `.isModal` trait.

- [ ] **Step 1: Move the hosting helpers out of `ScreenTrackingTests` into `AppHost`** and make that class use it. Run `ScreenTrackingTests`. Expected: `VERIFY PASS`, the same count as before.

- [ ] **Step 2: Write the presentation tests.** `container` is a guest container on the lists screen, built the way `ScreenTrackingTests.makeContainer(screen: .lists)` builds one. A guest has no lists, so the screen shows the empty state and its "create first list" button.

```swift
@MainActor
final class SheetPresentationTests: XCTestCase {
    private let create = String(localized: .shoppingListEmptyCta)

    func testTheNameSheetFollowsTheChooser() async throws {
        let app = try AppHost(container)
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        XCTAssertEqual(container.lists.sheets.presented, .name)
        XCTAssertFalse(app.labels.contains(String(localized: .createListVoice)), "the chooser is gone")
    }
    func testTheListsStayBusyForTheWholeHandoff() async throws {
        let app = try AppHost(container)
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        var sawIdle = false
        await app.waitUntil("the name sheet never opened") {
            if !container.lists.isSheetPresented { sawIdle = true }
            return container.lists.sheets.presented == .name
        }
        XCTAssertFalse(sawIdle, "isSheetPresented dropped to false between the two sheets")
    }
    func testAGuestsVoiceChoiceLeadsToThePromptAndThenToSignIn() async throws {
        let app = try AppHost(container)
        try await app.tap(create)
        try await app.tap(String(localized: .createListVoice))
        await app.waitFor(AuthPromptContent.voice.title)
        try await app.tap(AuthPromptContent.confirmTitle)
        await app.waitFor(String(localized: .authWelcome))
        XCTAssertEqual(container.lists.sheets.presented, .auth(.login))
    }
    func testCancellingTheNameSheetLeavesNoSheet() async throws {
        let app = try AppHost(container)
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        try await app.tap(String(localized: .cancel))
        await app.waitUntil("a sheet stayed up after Cancel") { !container.lists.isSheetPresented && !app.isShowingASheet }
        XCTAssertNil(container.lists.sheets.presented); XCTAssertNil(container.lists.sheets.pending)
    }
    func testCreatingTheListClosesTheNameSheet() async throws {
        let app = try AppHost(container)
        try await app.tap(create)
        try await app.tap(String(localized: .createListType))
        await app.waitFor(String(localized: .shoppingListCreateTitle))
        await container.lists.confirmCreate(named: "Weekly")
        await app.waitUntil("the name sheet stayed up after creating") { !container.lists.isSheetPresented }
    }
}
```

- [ ] **Step 3: Run `SheetPresentationTests`.** Expected: `VERIFY PASS: 5 tests`. Task 9 already made the handoffs work; these tests now guard them through the restyle. A failure here is a defect in Task 9: fix it there before going on.
- [ ] **Step 4: Rebuild `CreateListDialog`'s view** as `FittedSheet(title: state.title) { field } actions: { SheetActionRow { Cancel } confirm: { Create or Save } }`. The field sits in `FieldChrome` (no `.roundedBorder`), still takes focus on appear, and keeps its identifiers, counter and submit behaviour. Cancel is `OutlinedButtonStyle`, confirm is `PrimaryButtonStyle`.
- [ ] **Step 5: Rebuild `AuthPromptDialog`'s view** the same way: the title, the body as content, "Create account" outlined and "Sign in" primary. Each button calls only `onRegister` or `onLogin`; the route handoff closes the prompt.
- [ ] **Step 6: Rebuild `JoinListDialog`'s view** the same way, with its code field in `FieldChrome` and its inline error under the field.
- [ ] **Step 7: Run `SheetPresentationTests`, `CreateListDialogTests`, `CreateListDialogFieldTests`, `ListDetailChromeTests` and `ScreenTrackingTests`.** Expected: `VERIFY PASS` for each. Where a test looked for the scrim or the `.isModal` trait, assert the title and the two buttons instead.
- [ ] **Step 8: Check the look by hand,** with `-sampleData`. Create list → Type: the name sheet rises above the keyboard, the whole screen dims including the toolbar, and the "Create list" button behind does not move. Long-press a list: Rename, with the name filled in. Join: the code sheet.
- [ ] **Step 9: Check the transitions no test can drive.** Each line is one check:
  - Drag the name sheet down with a finger: it closes and nothing else opens. "Create list" works again at once.
  - Drag the chooser down halfway and let go: it springs back and still works.
  - Signed in against the local stack, open Voice from the lists, let it fail or deny the microphone, tap "Type instead": the voice sheet closes and the name sheet opens.
  - In a list, do the same from the mic button: Add Item opens.
- [ ] **Step 10: Commit** — `git commit -m "Restyle the name, join and sign-in prompts as sheets"`

---

### Task 12: A designed Add Item sheet

**Files:**
- Modify: `BabeGetThis/Features/ListDetail/AddItemSheet.swift`, `BabeGetThis/Features/ListDetail/CategoryPickerView.swift`
- Modify (tests): `BabeGetThisTests/DesignSystem/ComponentTests.swift` (`HostedView`)
- Test: `BabeGetThisTests/ListDetail/AddItemSheetTests.swift`

**Interfaces:**
- Consumes: `FittedSheet`, `SheetActionRow`, `IconField` (Task 7); `ItemDraft`, `CategoryPickerModel` as they are.
- Produces: `AddItemSheet` keeps its initialiser. The private `LabeledField` is removed. `HostedView` gains `func element(withIdentifier identifier: String) -> NSObject?`.

- [ ] **Step 1: Write the failing tests**

```swift
@MainActor
final class AddItemSheetTests: XCTestCase {
    func testEveryFieldShowsItsLabel() {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        for label in ["Item name", "Quantity (required)", "Category (optional)", "Shop (optional)", "Note (optional)"] {
            XCTAssertTrue(hosted.labels.contains { $0.contains(label) }, "missing \(label) in \(hosted.labels)")
        }
    }
    func testAddIsDisabledWhileTheDraftIsBlank() throws {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        let add = try XCTUnwrap(hosted.element(withIdentifier: "add-item-confirm"))
        XCTAssertTrue(add.accessibilityTraits.contains(.notEnabled))
    }
    func testEditModeSaysSave() {
        let milk = ShoppingItem(id: "a", name: "Milk", quantity: "1")
        let hosted = HostedView(AddItemSheet(editing: milk) { _, _ in true })
        XCTAssertNotNil(hosted.element(labelled: "Save"))
    }
    func testBothButtonsAreThereAtTheLargestTextSize() {
        let hosted = HostedView(AddItemSheet { _, _ in true }.environment(\.dynamicTypeSize, .accessibility5))
        XCTAssertNotNil(hosted.element(withIdentifier: "add-item-confirm"))
        XCTAssertNotNil(hosted.element(labelled: "Cancel"))
    }
}
```

- [ ] **Step 2: Add `element(withIdentifier:)` to `HostedView`,** beside `element(labelled:)`; it matches `accessibilityIdentifier`.
- [ ] **Step 3: Run `AddItemSheetTests`.** Expected: `VERIFY FAIL` ("add-item-confirm" not found).
- [ ] **Step 4: Rebuild the sheet's body** as `FittedSheet(title:)` with no `NavigationStack` and no `Form`. Its content is five `IconField`s in this order with these symbols: name `cart`, quantity `number`, category `tag`, shop `storefront`, note `pencil`. Its actions are a `SheetActionRow`: Cancel (`OutlinedButtonStyle`) and the confirm button (`PrimaryButtonStyle`, a `Label` with `plus` when adding, identifier `add-item-confirm`, disabled while `!draft.isValid || isSaving`).
- [ ] **Step 5: Focus the name field on appear when adding,** not when editing. The three length limits and the save flow are unchanged.
- [ ] **Step 6: Fit `CategoryPickerView` inside an `IconField`** by dropping its form-row styling.
- [ ] **Step 7: Run `AddItemSheetTests`, `CategoryPickerTests`, `ItemDraftTests` and `ItemEditTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 8: Check it by hand at both text sizes.** Default size: "+ Add" opens a fitted sheet with the keyboard up on the name field, an icon in each field and a filled "+ Add" that enables once name and quantity are typed; typing, and the keyboard coming and going, do not make the sheet jump or resize. Largest size: the sheet opens large, the fields scroll under the title, Cancel and Add stay pinned above the keyboard, and the note field can be scrolled into view and typed in. Reset the text size.
- [ ] **Step 9: Commit** — `git commit -m "Redesign the Add Item sheet with icon fields and pinned actions"`

---

### Task 13: A large, left-aligned list title

**Files:**
- Modify: `BabeGetThis/Core/DesignSystem/DynamicTypeLayout.swift`, `BabeGetThis/Core/DesignSystem/AppMetrics.swift`, `BabeGetThis/Features/ListDetail/ListDetailComponents.swift`, `BabeGetThis/Features/ListDetail/ListDetailPlaceholderView.swift`
- Test: `BabeGetThisTests/ListDetail/ListDetailHeaderTests.swift`

**Interfaces:**
- Consumes: `ListIconTile`, `ListAccent(listId:)`; `size(of:at:width:)` (Task 7).
- Produces:
  ```swift
  // AppMetrics
  static let headerSpacing: CGFloat = 12

  extension DynamicTypeSize { var titleLineLimit: Int? { get } }   // 3 at standard sizes, nil at accessibility sizes

  enum HeaderVisibility {
      /// The large title counts as visible while any of it is below the navigation bar.
      static func isVisible(titleMaxY: CGFloat, barMaxY: CGFloat) -> Bool
  }
  struct ListDetailHeaderView: View {
      init(name: String, accent: ListAccent, onTitleFrameChange: @escaping (CGRect) -> Void = { _ in })
  }
  ```
  `onTitleFrameChange` reports the title text's frame in global coordinates, first when it is laid out and again whenever it moves.

Why global frames and not a preference in a named scroll space: the screen is a SwiftUI `List`, whose rows are separately hosted cells. A reader inside the row can always report its own global frame through a closure; it cannot rely on a coordinate space named on the list, or on a preference crossing the cell boundary. `onAppear` and `onDisappear` alone are not used to decide visibility: a row appears before it is on screen and disappears after it has left.

- [ ] **Step 1: Write the failing tests**

```swift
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
}
```

- [ ] **Step 2: Run `ListDetailHeaderTests`.** Expected: `VERIFY FAIL`, "cannot find 'ListDetailHeaderView' in scope".
- [ ] **Step 3: Add `AppMetrics.headerSpacing`, `titleLineLimit` and `HeaderVisibility`.**
- [ ] **Step 4: Implement the header.** At standard sizes the list's `ListIconTile` (cart) sits beside the name. At accessibility sizes the tile sits above the name, which then has the header's full width. The name is `.title.bold()`, leading-aligned, with `typeSize.titleLineLimit`. The header adds no horizontal padding of its own; the list row supplies it. A `GeometryReader` behind the name reports its global frame through `onTitleFrameChange`.
- [ ] **Step 5: Put it on the screen.** It is the first row of `itemList`, before the progress card, and sits above `FirstItemPromptView`.
- [ ] **Step 6: Drive the bar title from the real position.** The screen reads the navigation bar's bottom edge (its content's top safe-area inset, in global coordinates) and keeps `isHeaderVisible = HeaderVisibility.isVisible(titleMaxY: frame.maxY, barMaxY: barBottom)`. The row's `onDisappear` sets it false, only as the fallback for a row the list has recycled far off screen. The toolbar's principal title has opacity `isHeaderVisible ? 0 : 1`, cross-faded with `.easeInOut(duration: 0.15)`.
- [ ] **Step 7: Run `ListDetailHeaderTests`, `ListDetailChromeTests` and `AccessibilityTextSizeTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 8: Check the scroll by hand.** In "Sunday Roast" the name is large and left-aligned beside its coloured tile and the bar shows no title. Scroll slowly: the small title fades in as the last of the large one passes under the bar, not before and not after. Scroll back: it fades out as the large one reappears. Fling to the bottom and back: the two never show together and never both vanish.
- [ ] **Step 9: Check the largest text size by hand.** Rename a list to a 40-character name and open it: every word of the name is visible, on as many lines as it needs, the toolbar buttons are still in place, and the items start below it. Reset the text size.
- [ ] **Step 10: Commit** — `git commit -m "Show the list name as a large leading title"`

---

### Task 14: Tinted icons, friendlier symbols and grouped Settings

**Files:**
- Modify: `BabeGetThis/Core/DesignSystem/AppMetrics.swift`, `BabeGetThis/Features/Lists/ListsView.swift` (`topBarButton`), `BabeGetThis/Features/ListDetail/ListDetailPlaceholderView.swift` (toolbar, shop header symbol), `BabeGetThis/Features/Settings/SettingsView.swift`, `BabeGetThis/Core/DesignSystem/Components/SettingsRow.swift`
- Test: `BabeGetThisTests/DesignSystem/ComponentTests.swift` (`SettingsRowTests`); `BabeGetThisTests/Localization/PolishPassTests.swift` runs unchanged

**Interfaces:**
- Consumes: `cardSurface` (Task 2).
- Produces: `AppMetrics.iconTileSize: CGFloat = 32` and `AppMetrics.smallRadius: CGFloat = 8`. `SettingsRow` draws its icon inside a tile of `iconTileSize` (scaled with `@ScaledMetric`) and `smallRadius`, filled `AppColors.primaryContainer` with the glyph in `AppColors.onPrimaryContainer`.

- [ ] **Step 1: Write the test** in `SettingsRowTests`:

```swift
func testTheIconIsDecorative() {
    let hosted = HostedView(SettingsRow(title: "Crash reports", icon: "ladybug", onTap: {}))
    XCTAssertEqual(hosted.labels, ["Crash reports"])
}
```

- [ ] **Step 2: Run `SettingsRowTests`.** Expected: `VERIFY PASS`. The icon is already hidden from VoiceOver; this pins it through the restyle.
- [ ] **Step 3: Add the two `AppMetrics` values.**
- [ ] **Step 4: Tint the toolbars.** Every icon toolbar button on the lists and detail screens draws its symbol with `.foregroundStyle(AppColors.primary)` and keeps its accessibility label and identifier.
- [ ] **Step 5: Swap two symbols.** Shop header: `mappin.and.ellipse` → `storefront`. Crash reports row: `ant` → `ladybug`.
- [ ] **Step 6: Give `SettingsRow` the icon tile.**
- [ ] **Step 7: Group Settings.** In `SettingsView` each section's rows sit together inside one `.cardSurface()` with `AppMetrics.screenPadding` around it; the section header stays above its card.
- [ ] **Step 8: Run `SettingsRowTests`, `PolishPassTests` and `ListDetailChromeTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 9: Look at it.** Toolbar icons are slate, not black, in light and in dark. Settings shows two cards with tiled icons.
- [ ] **Step 10: Commit** — `git commit -m "Tint toolbar icons and group Settings into cards"`

---

### Task 15: A sliding tab pill, and only one selected tab

**Files:**
- Create: `BabeGetThis/Features/Lists/TabPillMotion.swift`
- Modify: `BabeGetThis/Features/Lists/ListsView.swift` (`TabPillRow`, the pane transition)
- Test: `BabeGetThisTests/Lists/TabPillRowTests.swift`

**Interfaces:**
- Produces:
  ```swift
  struct TabPillMotion: Equatable {
      let reduceMotion: Bool
      var slidesPill: Bool { get }                 // one capsule travelling between the tabs
      var animation: Animation { get }             // the spring, or the 0.2 s cross-fade
      var slidesPanes: Bool { get }                // the tab content moves sideways, or only fades
      /// The tab whose symbol bounces: the one just selected, when motion is allowed.
      func tabToBounce(from old: ListsViewModel.Tab, to new: ListsViewModel.Tab) -> ListsViewModel.Tab?
  }
  ```
  `TabPillRow` keeps its initialiser `TabPillRow(selected:onSelect:)`.

- [ ] **Step 1: Write the failing motion tests**

```swift
final class TabPillMotionTests: XCTestCase {
    func testWithMotionThePillSlidesOnASpringAndOnlyTheNewTabBounces() {
        let motion = TabPillMotion(reduceMotion: false)
        XCTAssertTrue(motion.slidesPill); XCTAssertTrue(motion.slidesPanes)
        XCTAssertEqual(motion.animation, .spring(response: 0.3, dampingFraction: 0.8))
        XCTAssertEqual(motion.tabToBounce(from: .active, to: .completed), .completed)
        XCTAssertEqual(motion.tabToBounce(from: .completed, to: .active), .active)
    }
    func testTappingTheSelectedTabBouncesNothing() {
        XCTAssertNil(TabPillMotion(reduceMotion: false).tabToBounce(from: .active, to: .active))
    }
    func testUnderReduceMotionNothingSlidesOrBouncesAndThePillCrossFades() {
        let motion = TabPillMotion(reduceMotion: true)
        XCTAssertFalse(motion.slidesPill); XCTAssertFalse(motion.slidesPanes)
        XCTAssertEqual(motion.animation, .easeInOut(duration: 0.2))
        XCTAssertNil(motion.tabToBounce(from: .active, to: .completed))
    }
}
```

- [ ] **Step 2: Write the failing selected-trait test**

```swift
@MainActor
final class TabPillRowTests: XCTestCase {
    func testOnlyTheSelectedTabIsSelected() throws {
        let hosted = HostedView(TabPillRow(selected: .active) { _ in })
        let active = try XCTUnwrap(hosted.element(labelled: "Active"))
        let completed = try XCTUnwrap(hosted.element(labelled: "Completed"))
        XCTAssertTrue(active.accessibilityTraits.contains(.selected))
        XCTAssertFalse(completed.accessibilityTraits.contains(.selected))
    }
}
```

- [ ] **Step 3: Run both classes.** Expected: `VERIFY FAIL`, "cannot find 'TabPillMotion' in scope". Once that compiles, `testOnlyTheSelectedTabIsSelected` fails on the Completed assertion if F17 is real; if it passes, F17 was the simulator reader's artefact and the test stays as a guard.
- [ ] **Step 4: Implement `TabPillMotion`.**
- [ ] **Step 5: Slide the pill.** When `slidesPill`, one primary capsule moves between the tabs with `matchedGeometryEffect` in a `@Namespace`. When not, there is no matched geometry: each tab keeps its own background and cross-fades, as today. Both use `motion.animation`.
- [ ] **Step 6: Bounce only the newly selected symbol.** `TabPillRow` keeps a bounce count per tab. On a change of `selected` it increments the count of `motion.tabToBounce(from:to:)`, if any, and each icon has `.symbolEffect(.bounce, value: itsCount)`. A deselected tab's count does not change, so its symbol stays still; under Reduce Motion no count changes.
- [ ] **Step 7: Fade the panes under Reduce Motion.** The pane transition is `.move(edge:)` combined with `.opacity` when `slidesPanes`, and `.opacity` alone when not.
- [ ] **Step 8: Fix the selected trait** if Step 3 showed it wrong, so exactly one tab carries it. The stacked layout at accessibility sizes stays.
- [ ] **Step 9: Run `TabPillMotionTests`, `TabPillRowTests`, `ListsViewModelTests` and `AccessibilityTextSizeTests`.** Expected: `VERIFY PASS` for each.
- [ ] **Step 10: Check it by hand, with and without Reduce Motion.** Without: the slate pill slides between Active and Completed, the tapped tab's icon bounces once, and the other icon stays still. With Reduce Motion on: the pill fades from one tab to the other without travelling, no icon bounces, and the content fades instead of sliding. Turn Reduce Motion off.
- [ ] **Step 11: Commit** — `git commit -m "Slide the tab pill between tabs"`

---

### Task 16: Whole-suite check

- [ ] **Step 1: Run the unit suite.** `./scripts/verify.sh "BGT Feel Polish"`. Expected: `VERIFY PASS`, 0 failures, and more tests than Task 0's baseline.
- [ ] **Step 2: Run the copy drift check.** `./scripts/check-android-strings.sh`. Expected: pass.
- [ ] **Step 3: Run the migration drift check.** `./scripts/check-migrations.sh`. Expected: pass.
- [ ] **Step 4: Confirm no layout number slipped into a view.** Run the command below and read each line it prints: a number there must be a ratio, an opacity, a duration or a count, never a spacing, a size or a radius.

```bash
git diff faa1571 -- BabeGetThis/Features BabeGetThis/Core/DesignSystem | grep -E '^\+' | grep -E '(cornerRadius|padding|spacing|frame|offset)[^A-Za-z]*[(:, ] *-?[0-9]'
```

- [ ] **Step 5: Walk the "Where each requirement is checked" table.** Every test it names exists and passed in Step 1; every hand check it names was done.
- [ ] **Step 6: Note the iOS tick behaviour in the parity spec.** In `docs/PARITY.md`, DET-05 gains: "iOS shows the pop in place, writes 350 ms later through a per-item queue, and moves the row once the store confirms (spec 2026-12-28, D3)."
- [ ] **Step 7: Commit** — `git commit -m "Note the iOS tick behaviour in the parity spec"`
