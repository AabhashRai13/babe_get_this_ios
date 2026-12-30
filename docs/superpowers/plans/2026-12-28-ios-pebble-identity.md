# iOS Pebble Identity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring the two pebble characters from the app icon into the app: on Welcome, sign-in, every empty state, the greeting, the finished-list celebration and the launch screen, with a warm palette and rounded type around them.

**Architecture:** The mascot is drawn in code. The face drawing that already exists for the recording screen moves into a shared `PebbleFaceDrawing`; a new `PebbleCharacterDrawing` adds the body. What a pebble looks like is a value (`PebbleLook` → `PebbleFace`), tested without a view, and `PebbleMascot` / `PebbleDuo` animate it with the existing `PebbleFrame` timing. Screens then swap their cart mark for a mascot one task at a time.

**Tech Stack:** SwiftUI `Canvas` and `TimelineView`, asset-catalog colours, iOS 17+, Swift 6, XCTest with `HostedView`.

**Spec:** `docs/superpowers/specs/2026-12-28-ios-feel-and-pebble-identity-design.md` (findings F1–F4, F10; decisions D5–D9; the "Fixed values" tables).

## Global Constraints

- Start from `feature/ios-feel-polish` (the feel-polish plan, PR 33), whether or not it has merged: this plan uses what it added. Work on `feature/ios-pebble-identity` in the worktree `ios-work/pebble-identity`. The integration branch is `development`; `main` lags behind.
- Never edit anything under `../android/`. Never `git push` without asking the owner. No `Co-Authored-By` or "Generated with Claude" lines in commits.
- iOS 17 is the floor.
- Colours only through `AppColors.*` and asset-catalog colours; no hex values in views. Every new colour is listed in `AppColors.assetNames` (light and dark differ) or `AppColors.fixedAssetNames` (same in both).
- The eight `ListAccent` pairs and `ListAccent(listId:)` do not change: a shared list keeps its colour on both platforms.
- No numeric font sizes; use `@ScaledMetric`. No user-facing string literals; copy is unchanged.
- Every mascot and heart is decorative: `.accessibilityHidden(true)`, and still under Reduce Motion.
- Mascot sizes stop growing at `DynamicTypeSize.accessibility1`, as `ListIconTile` does.
- Code reads like a book. Comments only for what the code cannot say.
- Tests run with `./scripts/verify.sh "BGT Feel Polish" -only-testing:BabeGetThisTests/<Class>`; pass prints `VERIFY PASS: N tests, 0 failures`. One `verify.sh` at a time per simulator. The baseline on `feature/ios-feel-polish` is 1392 tests.
- When a task renames a test that `harness/features.json` names, change the name there in the same commit.
- To look at a change: `xcrun simctl install "BGT Feel Polish" build/DerivedData/Build/Products/Dev-iphonesimulator/BabeGetThis.app`, then `xcrun simctl launch "BGT Feel Polish" com.babegetthis.ios.dev -sampleData` (omit `-sampleData` to see Welcome). Several simulators are booted on this machine, so name the device; `booted` is ambiguous. In the steps below, write `"BGT Feel Polish"` wherever a `simctl` command says `booted`.
- The "Look at it" steps belong to whoever runs the plan and can see a simulator, not to an implementer subagent, which cannot. An implementer skips them and says so in its report. Each is looked at in light mode, dark mode and at the largest text size, beside the Android screenshots in `../android/Babe-get-this/docs/screenshots`.
- The drawing reference is `BabeGetThis/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png`.

## Review Focus

1. **Reduce Motion on.** Mascots hold their resting pose and no hearts fly. Pinned in Tasks 2 and 6.
2. **VoiceOver on an empty state.** It reads the message and the button, never the mascot. Pinned in Task 3.
3. **Secondary text on the cream background.** At least 4.5:1 in light mode. Pinned in Task 4.
4. **Dark mode.** Every new colour has a dark value or is deliberately fixed, and the mascot's outline stays visible. Pinned in Tasks 1 and 4.
5. **Largest text size on the smallest phone.** The Welcome hero and its two buttons all stay reachable. Pinned in Task 2.

---

### Task 1: What a pebble looks like

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/Mascot/PebbleLook.swift`
- Create: six colour sets under `BabeGetThis/Resources/Assets.xcassets/Colors/`
- Modify: `BabeGetThis/Core/DesignSystem/AppColors.swift`
- Test: `BabeGetThisTests/DesignSystem/PebbleLookTests.swift`, `BabeGetThisTests/ThemeTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum PebbleExpression: CaseIterable, Sendable { case happy, joyful, sleepy, worried }
  enum PebbleTone: CaseIterable, Sendable { case slate, mist }
  struct PebbleLook: Equatable, Sendable {
      var tone: PebbleTone = .slate
      var expression: PebbleExpression = .happy
  }
  struct PebbleFace: Equatable {
      enum Eyes: Equatable { case open(Double), smiling, closed }
      let eyes: Eyes
      let browTilt: Double      // degrees; positive lifts the inner ends
      let smile: Double         // 1 is a full smile, -1 a frown
      init(expression: PebbleExpression, blink: Double)
  }
  ```
  `AppColors.pebbleBody`, `.pebbleBodyDeep`, `.pebbleMist`, `.pebbleMistDeep`, `.pebbleOutline`, `.pebbleFoot`, all in `fixedAssetNames`.

- [ ] **Step 1: Write the failing tests**

```swift
final class PebbleLookTests: XCTestCase {
    func testHappyEyesFollowTheBlink() {
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 0.12),
                       PebbleFace(expression: .happy, blink: 0.12))
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 0.12).eyes, .open(0.12))
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 1).smile, 1)
        XCTAssertEqual(PebbleFace(expression: .happy, blink: 1).browTilt, 0)
    }
    func testJoyfulEyesSmileWhateverTheBlink() {
        XCTAssertEqual(PebbleFace(expression: .joyful, blink: 0.12).eyes, .smiling)
        XCTAssertEqual(PebbleFace(expression: .joyful, blink: 1).smile, 1)
    }
    func testSleepyEyesStayClosed() {
        XCTAssertEqual(PebbleFace(expression: .sleepy, blink: 1).eyes, .closed)
        XCTAssertEqual(PebbleFace(expression: .sleepy, blink: 1).smile, 0.4)
    }
    func testWorriedLiftsTheBrowsAndTurnsTheMouthDown() {
        let face = PebbleFace(expression: .worried, blink: 1)
        XCTAssertEqual(face.eyes, .open(1)); XCTAssertEqual(face.browTilt, 14); XCTAssertEqual(face.smile, -0.5)
    }
}
```

In `ThemeTests.testFixedColorAssetsExistAndMatchAndroidInBothModes`, add to `expected`:

```swift
"PebbleBody": (0x6D, 0x87, 0x94), "PebbleBodyDeep": (0x52, 0x6D, 0x7A),
"PebbleMist": (0xA4, 0xB5, 0xBD), "PebbleMistDeep": (0x87, 0x9B, 0xA5),
"PebbleOutline": (0xF5, 0xF2, 0xEB), "PebbleFoot": (0x41, 0x59, 0x67),
```

- [ ] **Step 2: Run `PebbleLookTests` and `ThemeTests`.** Expected: `VERIFY FAIL`, "cannot find 'PebbleFace' in scope".

- [ ] **Step 3: Implement `PebbleLook.swift`, add the six colour sets (same value for light and dark) and the six `AppColors` members.**

- [ ] **Step 4: Run both classes.** Expected: `VERIFY PASS`.

- [ ] **Step 5: Commit** — `git commit -m "Describe a pebble's look and add the mascot colours"`

---

### Task 2: Draw the pebbles and put them on Welcome and sign-in

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/Mascot/PebbleFaceDrawing.swift`, `BabeGetThis/Core/DesignSystem/Mascot/PebbleCharacterDrawing.swift`, `BabeGetThis/Core/DesignSystem/Mascot/PebbleMascot.swift`
- Modify: `BabeGetThis/Features/VoiceCapture/VoiceCaptureAnimations.swift` (its private `face(in:)` moves out), `BabeGetThis/Features/Welcome/WelcomeView.swift` (`BrandMark`, which Welcome, `LoginView`, `EmptyListsView` and `FirstItemPromptView` all show; Task 3 replaces the last two), `CLAUDE.md` (UI section)
- Test: `BabeGetThisTests/DesignSystem/PebbleMascotTests.swift`; `BabeGetThisTests/VoiceCapture/VoiceCaptureAnimationTests.swift` runs unchanged

**Interfaces:**
- Consumes: `PebbleLook`, `PebbleFace`, the mascot colours (Task 1); `PebbleFrame(elapsed:)` (existing: `breathe`, `bob`, `blink`, `hearts`).
- Produces:
  ```swift
  struct PebbleFaceDrawing { let face: PebbleFace; let featureColor: Color
      func draw(in context: GraphicsContext, center: CGPoint) }      // the 44-wide face the recorder draws today
  struct PebbleCharacterDrawing { let look: PebbleLook; let frame: PebbleFrame
      static let designSize = CGSize(width: 120, height: 150)
      func draw(in context: inout GraphicsContext, size: CGSize) }
  struct PebbleMascot: View { init(_ look: PebbleLook = PebbleLook(), hearts: Bool = false) }
  struct PebbleDuo: View { init() }     // the icon's pair: slate behind left, mist front right, a heart, the list card
  ```
  Both views fill the frame they are given, keeping their aspect (120:150 and 1:1).

- [ ] **Step 1: Write the failing tests**

```swift
@MainActor
final class PebbleMascotTests: XCTestCase {
    func testTheMascotIsHiddenFromVoiceOver() {
        XCTAssertEqual(HostedView(PebbleMascot()).labels, [])
        XCTAssertEqual(HostedView(PebbleDuo()).labels, [])
    }
    func testTheBrandMarkIsThePebblePairAndStaysDecorative() {
        XCTAssertEqual(HostedView(BrandMark()).labels, [])
    }
}
```

Under Reduce Motion the mascot draws `PebbleFrame(elapsed: 0)`, which `VoiceCaptureAnimationTests.testTheFirstPebbleFrameIsTheRestingPose` already pins as eyes open, no rings, no hearts.

- [ ] **Step 2: Run it.** Expected: `VERIFY FAIL`, "cannot find 'PebbleMascot' in scope".

- [ ] **Step 3: Move the face out**

`PebbleFaceDrawing` holds the brow, eye, blush and smile geometry now in `VoiceCaptureAnimations.swift`, driven by a `PebbleFace`: `.open(s)` squashes the eyes vertically by `s`; `.smiling` strokes each eye as an upward arc; `.closed` strokes a flat line; `browTilt` rotates each brow about its centre; `smile` scales the smile's control point (negative flips it). The recorder passes `PebbleFace(expression: .happy, blink: frame.blink)` and `AppColors.pebbleCream`, and looks as it did.

- [ ] **Step 4: Draw the character**

In the 120 × 150 design space: a body 88 wide and 118 tall with fully rounded ends, filled top to bottom `pebbleBody` → `pebbleBodyDeep` (`.slate`) or `pebbleMist` → `pebbleMistDeep` (`.mist`), with a 5-wide `pebbleOutline` stroke outside it; two `pebbleFoot` ovals under it; the face from `PebbleFaceDrawing` in `AppColors.pebblePupil`, centred in the upper half; three short lashes on each eye for `.mist`. Match the proportions of the reference icon. The body scales by `frame.breathe` about its base and the face moves by `frame.bob`.

- [ ] **Step 5: Build the views**

`PebbleMascot` is a `TimelineView(.animation(paused: reduceMotion))` over a `Canvas`, elapsed pinned to 0 under Reduce Motion, drawing the existing floating hearts above the head when `hearts` is true. `PebbleDuo` draws both pebbles, a `pebbleOutline` heart between their heads and the cream list card (a tick and two lines, then two empty circles and lines) in front, as the icon does. Both are `.accessibilityHidden(true)`.

- [ ] **Step 6: Replace the cart**

`BrandMark`'s body becomes `PebbleDuo()` in a square of `@ScaledMetric(relativeTo: .largeTitle) size: CGFloat = 168`, capped with `.dynamicTypeSize(...DynamicTypeSize.accessibility1)`. In `CLAUDE.md`'s UI section add: "The mascot is drawn in code: `PebbleMascot(look)` and `PebbleDuo()` in `Core/DesignSystem/Mascot/`. Decorative, hidden from VoiceOver, still under Reduce Motion."

- [ ] **Step 7: Run `PebbleMascotTests`, `VoiceCaptureAnimationTests` and `AccessibilityTextSizeTests`.** Expected: `VERIFY PASS` for each.

- [ ] **Step 8: Look at it.** Launch without `-sampleData`. Welcome shows the two pebbles breathing and blinking; put the icon PNG beside a screenshot and compare shapes, colours and the list card. "Sign in" shows the same pair. Open voice recording: the recorder pebble is unchanged. With `xcrun simctl ui "BGT Feel Polish" content_size accessibility-extra-extra-extra-large` (an iPhone 18 Pro; no smaller simulator is set aside for this work), both Welcome buttons are still reachable by scrolling; reset with `content_size large`.

- [ ] **Step 9: Commit** — `git commit -m "Draw the pebble pair and show it on Welcome and sign-in"`

---

### Task 3: A pebble in every empty state

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/Mascot/MascotEmptyState.swift`
- Modify: `BabeGetThis/Features/Lists/ListsViewModel.swift` (`Pane`), `BabeGetThis/Features/Lists/ListsView.swift` (`ListsPaneView`, `EmptyListsView`), `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`FirstItemPromptView`), `BabeGetThis/Features/VoiceCapture/VoiceCaptureSheet.swift`
- Test: `BabeGetThisTests/DesignSystem/MascotEmptyStateTests.swift`, `BabeGetThisTests/ListsViewModelTests.swift`

**Interfaces:**
- Consumes: `PebbleMascot`, `PebbleLook` (Tasks 1–2); `PrimaryButtonStyle`.
- Produces:
  ```swift
  struct EmptyStateAction { let title: String; var systemImage: String?; let identifier: String; let perform: () -> Void }
  struct MascotEmptyState: View {
      init(look: PebbleLook, hearts: Bool = false, title: String? = nil, message: String, action: EmptyStateAction? = nil)
  }
  extension ListsViewModel.Pane { var emptyLook: PebbleLook { get }; var emptyShowsHearts: Bool { get } }
  ```

- [ ] **Step 1: Write the failing tests**

```swift
@MainActor
final class MascotEmptyStateTests: XCTestCase {
    func testVoiceOverReadsTheTextAndTheButtonOnly() {
        let action = EmptyStateAction(title: "Add first item", identifier: "x", perform: {})
        let hosted = HostedView(MascotEmptyState(look: PebbleLook(), title: "List created!",
                                                 message: "Add your first item to get started", action: action))
        XCTAssertEqual(hosted.labels, ["List created!", "Add your first item to get started", "Add first item"])
    }
    func testTheButtonRunsItsAction() throws {
        var taps = 0
        let action = EmptyStateAction(title: "Add first item", identifier: "x", perform: { taps += 1 })
        let hosted = HostedView(MascotEmptyState(look: PebbleLook(), message: "m", action: action))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: "Add first item")).accessibilityActivate())
        XCTAssertEqual(taps, 1)
    }
}
```

In `ListsViewModelTests`:

```swift
func testAnEmptyActiveTabCelebratesAndAnEmptyCompletedTabSleeps() {
    let active = ListsViewModel.Pane(tab: .active, showsGreeting: false, sections: [])
    let completed = ListsViewModel.Pane(tab: .completed, showsGreeting: false, sections: [])
    XCTAssertEqual(active.emptyLook, PebbleLook(expression: .joyful)); XCTAssertTrue(active.emptyShowsHearts)
    XCTAssertEqual(completed.emptyLook, PebbleLook(expression: .sleepy)); XCTAssertFalse(completed.emptyShowsHearts)
}
```

- [ ] **Step 2: Run both classes.** Expected: `VERIFY FAIL`, "cannot find 'MascotEmptyState' in scope".

- [ ] **Step 3: Implement `MascotEmptyState` and the two `Pane` properties**

Centred column: the mascot in a `@ScaledMetric` 140 pt-tall frame (capped at `accessibility1`), the title in `.title2.bold()`, the message in `.body` `textSecondary`, the action as a `PrimaryButtonStyle` button.

- [ ] **Step 4: Use it in the five places**

| Where | Look | Hearts | Copy and action |
|---|---|---|---|
| `EmptyListsView` (no lists) | `.happy` | no | existing title, subtitle and "create first list" button (`lists.createFirst`) |
| `ListsPaneView`, empty Active tab | `pane.emptyLook` (`.joyful`) | yes | `pane.emptyMessage` |
| `ListsPaneView`, empty Completed tab | `pane.emptyLook` (`.sleepy`) | no | `pane.emptyMessage` |
| `FirstItemPromptView` | `.happy`, tone `.mist` | no | existing copy and button (`add-first-item-button`) |
| `VoiceCaptureSheet` `.failed` and `.needsPermission` | `.worried` | no | a 120 pt `PebbleMascot` above the existing message; buttons unchanged |

- [ ] **Step 5: Run `MascotEmptyStateTests`, `ListsViewModelTests`, `ShoppingListViewModelTests` and `VoiceCaptureSheetTests`.** Expected: `VERIFY PASS` for each.

- [ ] **Step 6: Look at it.** With `-sampleData`: delete "Saturday BBQ" on Completed to see the sleepy pebble; open a new empty list to see the first-item pebble.

- [ ] **Step 7: Commit** — `git commit -m "Show a pebble in every empty state"`

---

### Task 4: Warm palette and blush

**Files:**
- Modify: the `Background`, `Surface`, `SurfaceContainerLow`, `SurfaceContainer`, `SurfaceContainerHigh`, `SurfaceContainerHighest`, `Outline` and `TextSecondary` colour sets (light values only)
- Create: `Blush`, `BlushContainer`, `OnBlushContainer` colour sets
- Modify: `BabeGetThis/Core/DesignSystem/AppColors.swift`, `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (the finished percentage badge), `CLAUDE.md` (UI section)
- Test: `BabeGetThisTests/ThemeTests.swift`, `BabeGetThisTests/App/LaunchScreenTests.swift`

**Interfaces:**
- Produces: `AppColors.blush` (fixed), `AppColors.blushContainer`, `AppColors.onBlushContainer` (light and dark; both in `assetNames`).

- [ ] **Step 1: Write the failing tests** in `ThemeTests`:

```swift
func testTheLightPaletteIsWarm() {
    let expected: [String: Int] = [
        "Background": 0xF7F3EC, "Surface": 0xF7F3EC, "SurfaceContainerLow": 0xFFFDFA,
        "SurfaceContainer": 0xEFEAE2, "SurfaceContainerHigh": 0xE8E2D9, "SurfaceContainerHighest": 0xDFD8CD,
        "Outline": 0xD8D0C4, "TextSecondary": 0x666666,
        "BlushContainer": 0xF6DADA, "OnBlushContainer": 0x8A4B4B,
    ]
    for (name, hex) in expected { XCTAssertEqual(Self.hex(name, .light), hex, name) }
    XCTAssertEqual(Self.hex("BlushContainer", .dark), 0x4A2E2E)
    XCTAssertEqual(Self.hex("OnBlushContainer", .dark), 0xF1C4C4)
    XCTAssertEqual(Self.hex("Background", .dark), 0x121212)
}

func testSecondaryTextReadsOnTheBackgroundAndOnCards() {
    for surface in ["Background", "SurfaceContainerLow"] {
        XCTAssertGreaterThanOrEqual(Self.contrast("TextSecondary", on: surface, .light), 4.5, surface)
    }
    XCTAssertGreaterThanOrEqual(Self.contrast("OnBlushContainer", on: "BlushContainer", .light), 4.5)
    XCTAssertGreaterThanOrEqual(Self.contrast("OnBlushContainer", on: "BlushContainer", .dark), 4.5)
}
```

`hex(_:_:)` resolves a named colour for a `UIUserInterfaceStyle` to `0xRRGGBB`; `contrast(_:on:_:)` is the WCAG 2 ratio `(L1 + 0.05) / (L2 + 0.05)` over relative luminance. Add `"Blush": (0xE8, 0x9B, 0x9B)` to the fixed-colour test. In `LaunchScreenTests` change the light background from `0xEDF1F4` to `0xF7F3EC`.

- [ ] **Step 2: Run `ThemeTests` and `LaunchScreenTests`.** Expected: `VERIFY FAIL` on the hex values.

- [ ] **Step 3: Edit the colour sets** to the spec's "Fixed values", add the three blush sets and their `AppColors` members and asset-name entries.

- [ ] **Step 4: Use blush for the finished badge.** In `ProgressCardView` the percentage badge at 100% is `blushContainer` with `onBlushContainer` text (it was `primary` / `onPrimary`).

- [ ] **Step 5: Update `CLAUDE.md`'s UI section.** Replace "Colours live in the asset catalog (light + dark), ported from Android `ui/theme/Color.kt`." with: "Colours live in the asset catalog (light + dark). Primary, the list accents and the dark palette are Android's (`ui/theme/Color.kt`); the light surfaces are iOS's own warm cream and blush (spec 2026-12-28)."

- [ ] **Step 6: Run `ThemeTests` and `LaunchScreenTests`.** Expected: `VERIFY PASS`.

- [ ] **Step 7: Look at it.** Lists, detail, Add Item, Settings and sign-in in light mode: cream background, near-white cards, readable grey text. Then `xcrun simctl ui booted appearance dark`: unchanged from before; set it back to `light`.

- [ ] **Step 8: Commit** — `git commit -m "Warm the light palette and add blush"`

---

### Task 5: Rounded type

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/Typography.swift`
- Modify: `BabeGetThis/App/RootView.swift`, `CLAUDE.md` (UI section)
- Test: `BabeGetThisTests/DesignSystem/TypographyTests.swift`

**Interfaces:**
- Produces:
  ```swift
  extension View { func bgtTypography() -> some View }          // .fontDesign(.rounded)
  @MainActor enum NavigationBarTypography {
      static var largeTitleFont: UIFont { get }                  // rounded, bold, the .largeTitle size
      static var titleFont: UIFont { get }                       // rounded, semibold, the .headline size
      static func apply()                                        // sets both on UINavigationBar.appearance()
  }
  ```

- [ ] **Step 1: Write the failing test**

```swift
@MainActor
final class TypographyTests: XCTestCase {
    func testNavigationTitlesAreRoundedAtTheirTextStyleSize() {
        let large = NavigationBarTypography.largeTitleFont
        XCTAssertTrue(large.fontName.contains("Rounded"), large.fontName)
        XCTAssertEqual(large.pointSize, UIFont.preferredFont(forTextStyle: .largeTitle).pointSize)
        let title = NavigationBarTypography.titleFont
        XCTAssertTrue(title.fontName.contains("Rounded"), title.fontName)
        XCTAssertEqual(title.pointSize, UIFont.preferredFont(forTextStyle: .headline).pointSize)
    }
}
```

- [ ] **Step 2: Run it.** Expected: `VERIFY FAIL`, "cannot find 'NavigationBarTypography' in scope".

- [ ] **Step 3: Implement `Typography.swift`**

The fonts come from `UIFont.preferredFont(forTextStyle:)`'s descriptor `.withDesign(.rounded)` plus the weight trait. `apply()` sets `largeTitleTextAttributes` and `titleTextAttributes` on the navigation bar appearance without replacing the bar's background.

- [ ] **Step 4: Apply it.** `RootView.init` calls `NavigationBarTypography.apply()` beside `BackChevron.install()`; `RootView`'s root gets `.bgtTypography()`. Not `BabeGetThisApp.init`: touching a bar's appearance there turns the accent colour system blue everywhere, as `BackChevron` found.

- [ ] **Step 5: Run `TypographyTests` and `PolishPassTests`.** Expected: `VERIFY PASS`.

- [ ] **Step 6: Look at every sheet.** Open the chooser, name, Add Item, sign-in, voice, profile and share-live sheets. Their text must be rounded like the screen behind. For any sheet that still shows the default design, add `.bgtTypography()` to that sheet's content root (for the fitted sheets, inside `FittedSheet`).

- [ ] **Step 7: Update `CLAUDE.md`'s UI section.** Replace "System font (SF) with Dynamic Type text styles; Android uses default Roboto, so there is nothing to port." with: "System font in the rounded design (`bgtTypography()`, `NavigationBarTypography`) with Dynamic Type text styles."

- [ ] **Step 8: Commit** — `git commit -m "Set the app in the rounded system font"`

---

### Task 6: Hearts when a list is finished, and a pebble in the greeting

**Files:**
- Create: `BabeGetThis/Core/DesignSystem/Mascot/HeartBurst.swift`
- Modify: `BabeGetThis/Features/ListDetail/ListDetailComponents.swift` (`ProgressCardView`), `BabeGetThis/Features/Lists/ListsView.swift` (`GreetingCard`)
- Test: `BabeGetThisTests/DesignSystem/HeartBurstTests.swift`; `BabeGetThisTests/ListDetail/ProgressCardTests.swift` runs unchanged

**Interfaces:**
- Consumes: `AppColors.blush`, `AppColors.pebbleBody`; `PebbleMascot`; `ProgressCardCelebration` as it is.
- Produces:
  ```swift
  struct HeartParticle: Equatable {
      let x: Double        // -1...1 across the width
      let rise: Double     // 0...1 of the travel
      let scale: Double
      let opacity: Double
      let isBlush: Bool
  }
  enum HeartBurstTimeline {
      static let count = 9
      static let duration = 1.4       // seconds for one heart
      static let stagger = 0.04       // seconds between hearts
      static func particles(at elapsed: Double) -> [HeartParticle]
  }
  struct HeartBurst: View { init(trigger: Int) }    // plays once whenever trigger changes
  ```

- [ ] **Step 1: Write the failing tests**

```swift
final class HeartBurstTests: XCTestCase {
    func testNothingFliesBeforeTheStartOrAfterTheLastHeartLands() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: -0.1), [])
        let end = HeartBurstTimeline.duration + HeartBurstTimeline.stagger * Double(HeartBurstTimeline.count)
        XCTAssertEqual(HeartBurstTimeline.particles(at: end), [])
    }
    func testMidFlightEveryHeartIsRisingAndVisible() {
        let hearts = HeartBurstTimeline.particles(at: 0.6)
        XCTAssertEqual(hearts.count, HeartBurstTimeline.count)
        for heart in hearts {
            XCTAssertTrue((0...1).contains(heart.rise)); XCTAssertTrue((-1...1).contains(heart.x))
            XCTAssertGreaterThan(heart.opacity, 0); XCTAssertLessThanOrEqual(heart.opacity, 0.95)
        }
    }
    func testLaterHeartsTrailEarlierOnesAndColoursAlternate() {
        let hearts = HeartBurstTimeline.particles(at: 0.6)
        XCTAssertGreaterThan(hearts[0].rise, hearts[8].rise)
        XCTAssertNotEqual(hearts[0].isBlush, hearts[1].isBlush)
    }
    func testTheSameInstantAlwaysDrawsTheSameHearts() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: 0.3), HeartBurstTimeline.particles(at: 0.3))
    }
}
```

- [ ] **Step 2: Run it.** Expected: `VERIFY FAIL`, "cannot find 'HeartBurstTimeline' in scope".

- [ ] **Step 3: Implement `HeartBurstTimeline` and `HeartBurst`**

Heart `i` starts `i * stagger` late, sits at an `x` fixed by its index (spread evenly, no randomness), and follows the existing floating heart's curve: opacity up to 0.95 over the first 18% then down to 0, scale 0.5 → 1.05. `HeartBurst` draws them with the heart path from `PebbleCharacterDrawing`'s hearts in a `TimelineView`, only while a burst is running, and draws nothing under Reduce Motion.

- [ ] **Step 4: Celebrate with it**

`ProgressCardView` overlays `HeartBurst(trigger: burstCount)` (not clipped to the card, `allowsHitTesting(false)`) and `celebrate()` increments `burstCount`. `GreetingCard` gets a 56 pt `PebbleMascot()` at its trailing edge, sunk 10 pt so it peeks over the bottom, clipped by the card's shape.

- [ ] **Step 5: Run `HeartBurstTests`, `ProgressCardTests` and `AccessibilityTextSizeTests`.** Expected: `VERIFY PASS` for each.

- [ ] **Step 6: Look at it.** Tick every item in "Sunday Roast": the card pops, hearts rise from it, the badge turns blush, and the success haptic plays on a device. Reopen the finished list: no hearts. The greeting card shows a pebble peeking at its right edge.

- [ ] **Step 7: Commit** — `git commit -m "Celebrate a finished list with hearts and greet with a pebble"`

---

### Task 7: The launch screen shows the icon art

**Files:**
- Create: `scripts/make-launch-icon.swift`
- Replace: `BabeGetThis/Resources/Assets.xcassets/LaunchIcon.imageset/` (two PNGs and `Contents.json`; the two SVGs go)
- Modify: `BabeGetThis/App/RootView.swift` (the `.launch` case), `harness/features.json` (the `LaunchScreenTests/testLaunchColoursMatchAndroidSplash` reference), `CLAUDE.md` (the `scripts/` line of Layout), `project.yml` (the comment above `UILaunchScreen`), `docs/PARITY.md` (the APP-04 line)
- Test: `BabeGetThisTests/App/LaunchScreenTests.swift`

**Interfaces:**
- Produces: image `LaunchIcon`, 160 × 160 pt at @2x and @3x, the app icon art with corners rounded at 22.5% of its side and transparent outside them, the same in light and dark.

- [ ] **Step 1: Replace `testLaunchColoursMatchAndroidSplash` with the failing test**

```swift
func testLaunchShowsTheIconArtOnTheAppBackground() throws {
    let launch = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
    let background = try XCTUnwrap(UIColor(named: try XCTUnwrap(launch["UIColorName"] as? String), in: .main, compatibleWith: nil))
    assertRGB(background.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)), 0xF7F3EC, "light background")
    assertRGB(background.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)), 0x121212, "dark background")

    let imageName = try XCTUnwrap(launch["UIImageName"] as? String)
    for style in [UIUserInterfaceStyle.light, .dark] {
        let image = try XCTUnwrap(UIImage(named: imageName, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: style)))
        XCTAssertEqual(image.size, CGSize(width: 160, height: 160))
        XCTAssertEqual(Self.alpha(of: image, atFraction: CGPoint(x: 0, y: 0)), 0, "the corner is cut away")
        XCTAssertEqual(Self.alpha(of: image, atFraction: CGPoint(x: 0.5, y: 0.5)), 255, "the centre is drawn")
    }
}
```

`alpha(of:atFraction:)` renders the image into an RGBA bitmap, as `opaquePixelColours(of:)` does today, and returns that pixel's alpha; remove `opaquePixelColours` and `isClose` once nothing uses them.

- [ ] **Step 2: Run `LaunchScreenTests`.** Expected: `VERIFY FAIL` on the image size.

- [ ] **Step 3: Write `scripts/make-launch-icon.swift`**

A CoreGraphics script in the style of `scripts/make-app-icons.swift`: it reads `AppIcon.appiconset/icon-1024.png`, clips to a rounded rectangle (corner radius 22.5% of the side) and writes `launch-icon@2x.png` (320 px) and `launch-icon@3x.png` (480 px) plus a `Contents.json` with those two universal images and `"template-rendering-intent" : "original"`. Run it and delete the two SVGs.

- [ ] **Step 4: Keep the first frame the same.** In `RootView` the `.launch` case shows `AppColors.background` with `Image(.launchIcon)` centred and hidden from accessibility, so nothing jumps when the launch screen hands over.

- [ ] **Step 5: Rename the test in `harness/features.json`; add `make-launch-icon.swift` to the `scripts/` line in `CLAUDE.md`.** The comment above `UILaunchScreen` in `project.yml`, the doc comment on `LaunchScreenTests` and the APP-04 line in `docs/PARITY.md` still describe Android's monochrome glyph on `#EDF1F4`; make each say what the launch screen now shows (the icon art on the app background, iOS's own, spec D8).

- [ ] **Step 6: Run `LaunchScreenTests` and `AppStartTests`.** Expected: `VERIFY PASS`.

- [ ] **Step 7: Look at it.** Delete the app from the simulator (iOS caches launch screens), install and launch: the pebble icon shows on cream, then Welcome appears with no flash of an empty screen.

- [ ] **Step 8: Commit** — `git commit -m "Show the pebble icon on the launch screen"`

---

### Task 8: Whole-suite check

- [ ] **Step 1: Run the unit suite.** `./scripts/verify.sh "BGT Feel Polish"`. Expected: `VERIFY PASS`, 0 failures, more than the 1392 tests of the baseline.
- [ ] **Step 2: Run the drift checks.** `./scripts/check-android-strings.sh` and `./scripts/check-migrations.sh`. Expected: both pass.
- [ ] **Step 3: Walk the app once in light and once in dark** with `-sampleData`, and once from Welcome without it: lists, both tabs, a list, tick to finished, Add Item, chooser, name sheet, Settings, sign-in, voice. Every screen that had a cart mark now has a pebble, and nothing clips at the default text size.
