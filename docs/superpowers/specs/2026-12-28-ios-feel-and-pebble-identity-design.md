# iOS feel and pebble identity: design

Date: 2026-12-28. Scope: the iOS app only. `../android/` stays read-only.

## Why

The iOS app copies Android's measurements and colours, but it lost what Material gives Android
for free (ripples, elevation, animated dialogs, large left-aligned titles, styled text fields)
and put nothing iOS-native in its place. Separately, the app icon promises two blushing pebble
characters with a heart, and almost none of that personality exists inside either app: the only
mascot is the face on the voice recording screen.

This design closes both gaps. It is the first place where iOS is allowed to look different
from Android on purpose.

## Audit findings

Each finding is an observed fact from the code and from the Dev build in the simulator.

Identity (both apps):

- **F1** The mascot stops at the app icon. Welcome, sign-in and every empty state show a grey
  cart in a grey circle (`BrandMark`, `Features/Welcome/WelcomeView.swift`).
- **F2** The palette is slate blue-grey on a cold grey background (`#EDF1F4`). The icon's cream
  (`#F5F2EB`) and blush (`#E99A99`) appear only in the recording mascot.
- **F3** Android's own checklist (`../android/Babe-get-this/docs/ui/better_ui_feel.md`) asks for
  illustrated empty states, mascot variations and animated illustrations. None were built.
- **F4** The launch screen is a clipboard glyph, not the pebbles.

Where iOS is behind Android:

- **F5** The tick circle does not pop. Android scales it 1 → 1.15 → 1. `docs/PARITY.md` marks
  DET-05 done, but `ItemCardView` has no scale. A ticked row is also rebuilt in the Completed
  section at once, so any animation on the old row is cut off.
- **F6** Add Item is a stock full-height `Form`: no field icons, a toolbar "Add", empty space,
  no focused field. Android has a compact card with an icon per field and a filled "+ Add".
- **F7** The name, join and sign-in dialogs are overlays inside the navigation stack. They
  appear with no animation, the toolbar stays bright above the dim layer, the "Create list"
  button rides up with the keyboard, and the field is the stock white box.
- **F8** Haptics copy Android's two-buzz limit: `.success` plays a medium impact.
- **F9** Cards have no press feedback. Android cards ripple.
- **F10** An empty tab shows one line of grey text. Android shows an icon above it.
- **F11** The list name is a small centred inline title. Android shows it large and left-aligned.
- **F12** Cards are flat: shadows at 4–8% opacity, borders at 30%, header rules nearly invisible.
- **F13** Icons are untinted black in the toolbar and Settings; a map pin stands for a shop and
  an ant for crash reports.
- **F14** Settings is bare rows on the background.
- **F15** The Type / Voice sheet shows a grey strip below its tiles.
- **F16** The top bar is default system glass with no brand colour.
- **F17** (seen in passing) The accessibility tree reported both tabs as selected.

## Decisions

- **D1 Two plans.** `plans/2026-12-28-ios-feel-polish.md` (F5–F17 except F10) ships first and
  stands alone. `plans/2026-12-28-ios-pebble-identity.md` (F1–F4, F10) builds on it.
- **D2 Native where Android used Material.** Dialogs become bottom sheets sized to their
  content, or large with scrolling content when it does not fit. The system dims the whole
  screen, moves the sheet above the keyboard and makes it modal for VoiceOver. This replaces
  Android's centred dialog on iOS. Each screen presents its chained sheets through one route,
  and the next sheet opens only after the one before reports its dismissal.
- **D3 The tick settles in place.** A tap shows the ticked look and the pop at once; the write
  (and so the row's move to Completed) starts 350 ms later. The row then moves with a
  no-bounce spring. The list's view model owns the pending look and writes each item's taps
  one at a time, in tap order, so two quick taps are two writes that cancel out. A failed
  write puts the row back on the stored value as soon as the failure is reported.
- **D4 Haptics use the real iOS effects.** Selection tick for tab switches, success
  notification for a finished list, heavy impact for `.heavy`.
- **D5 The mascot is drawn in code.** The recording pebble is already a SwiftUI `Canvas`. The
  same face drawing gets a body, four expressions and a second, lighter pebble. No image assets,
  no artist, and it animates. Commissioned art can replace the drawing later behind the same views.
- **D6 Warm light palette.** Light background becomes cream `#F7F3EC` and cards `#FFFDFA`.
  Primary stays slate `#607D8B`. Blush joins as the celebration accent. Dark mode is unchanged.
  The eight list accents are unchanged, so a shared list keeps its colour on both platforms.
- **D7 Rounded type.** The app uses the rounded system design (SF Rounded) with the same
  Dynamic Type text styles.
- **D8 Launch shows the app icon art** on the cream background, and the app's first frame shows
  the same image, so there is no flash before Welcome.
- **D9 Copy is unchanged.** Every string keeps its Android key and text.

## Fixed values

Light palette (dark values unchanged):

| Asset | Was | Becomes |
|---|---|---|
| `Background`, `Surface` | `#EDF1F4` | `#F7F3EC` |
| `SurfaceContainerLow` | `#FCFDFE` | `#FFFDFA` |
| `SurfaceContainer` | `#E6EBEF` | `#EFEAE2` |
| `SurfaceContainerHigh` | `#DDE3E8` | `#E8E2D9` |
| `SurfaceContainerHighest` | `#D4DBE0` | `#DFD8CD` |
| `Outline` | `#C7CFD5` | `#D8D0C4` |
| `TextSecondary` | `#757575` | `#666666` |

`#666666` on `#F7F3EC` is 5.19:1 and on `#FFFDFA` is 5.66:1. The old pair was 4.06:1.
It is darker than the `#6B6B6B` first chosen because secondary text also sits on two tinted
surfaces, where `#6B6B6B` fell under 4.5:1: the tab track `#EFEAE2` (4.45:1, now 4.80:1) and the
greeting card, `PrimaryContainer` at 40 % over the background, `#E7E8E6` (4.34:1, now 4.67:1).

New colours: `Blush` `#E89B9B` (both modes, the existing `PebbleBlush` value);
`BlushContainer` light `#F6DADA`, dark `#4A2E2E`; `OnBlushContainer` light `#8A4B4B`
(5.01:1 on its container), dark `#F1C4C4`.

Mascot colours, sampled from `AppIcon.appiconset/icon-1024.png`, the same in both modes:
big pebble `#6D8794` → `#526D7A` (top to bottom), small pebble `#A4B5BD` → `#879BA5`,
outline `#F5F2EB`, foot `#415967`. The tick on the list the pair holds is `#5F8B85`, the light
`Tertiary`, in both modes, as its paper is cream in both.

Motion: Compose's `spring(dampingRatio d, stiffness s)` is written
`.interpolatingSpring(stiffness: s, damping: 2 * d * sqrt(s))`, as `ProgressCardView` already does.
Tick pop: peak 1.15 held 120 ms, `d = 0.5`, `s = 1500`. Row move: `d = 1`, `s = 400`.
Press: scale 0.97. Tick settle delay: 350 ms.

Elevation: card = shadow 8% opacity, radius 6, y 2. Raised = 14%, radius 10, y 4.
Card border: `Outline` at 60%, 0.5 pt.

## Out of scope

- Any change under `../android/`.
- New copy, sound effects, a custom icon pack, Rive or Lottie.
- PIN lock, reminders and in-app review, which stay out of iOS v1.
- The Google logo on the sign-in button: uncommitted work on `chore/free-team-dev-builds`
  already adds it.

## Preconditions

Commit `faa1571` ("Fix the problems found in the first end-to-end run of the Prod build", the tip
of `fix/e2e-test-findings`, one commit ahead of `development`) changes `ListsView.swift`,
`ListDetailPlaceholderView.swift` and `LoginView.swift`. Both plans edit those files, so the
feel-polish branch is cut from that commit and the pebble plan starts from the feel-polish branch.

## Open to the owner

D2, D6 and D7 make iOS look different from Android. Each is isolated in its own task so it can
be dropped or tuned without touching the rest.
