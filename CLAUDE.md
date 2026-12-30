# Babe, Get This — iOS

Native Swift/SwiftUI port of the Android app at `../android/Babe-get-this`.
The Android app and its docs ARE the spec. Extract decisions from them; don't re-ask the owner.

## Hard rules
- **Never edit anything under `../android/`.** It is a read-only reference clone.
- **Never `git push`** without asking the owner first, every single time.
- **No `Co-Authored-By` or "Generated with Claude" lines** in commits or PRs.
- **Never touch production Supabase.** The project NAMED "babegetthis-staging"
  (ref `fpzjyusgqdzqituokrwq`) IS PRODUCTION. Real staging is "babe-get-this-real-staging"
  (ref `vdiheceziirgvbudxdxg`). Dev and tests use the local Supabase in Docker with
  migrations 001–006 (copied into `supabase/migrations` from `../android/Babe-get-this/supabase/migrations`).
- No code signing, archiving or App Store uploads.

## Reference
- Android reference branch: `feat/got-this` (PR 39) until it merges into `main`.
- Read: `docs/technical-decisions/*`, `docs/product-decisions/*`, `docs/superpowers/specs/*`,
  `supabase/migrations/001-006`, `REALTIME_TEST_FINDINGS.md` (all under the Android folder).
- Parity spec for this app: `docs/PARITY.md` (once written).

## Stack
- SwiftUI, iOS 17+, `@Observable`, Swift 6 language mode.
- GRDB.swift (local DB), supabase-swift (Auth, PostgREST, Realtime), URLSession + AVAudioRecorder (voice),
  AuthenticationServices (Sign in with Apple), GoogleSignIn-iOS, Firebase (Analytics, Crashlytics).
- XcodeGen: `project.yml` is the source of truth; `*.xcodeproj` is generated and git-ignored.
- No DI framework: `AppContainer` is the composition root. MVVM + Repository, like Android.

## Key behaviour rules (from the Android app)
- Offline-first, exactly like Android: port `core/sync/SyncEngine.kt` (+ ShareRepository, paging, SyncTrigger)
  method by method into a Swift `actor`. Lists push before items; a list's first push is a plain INSERT.
  Always UPDATE existing local rows, never INSERT OR REPLACE.
- iOS v1 must NOT send `picked_up_at` (acts as a pre-Got-This client).
- Realtime: one channel `list-<id>` only while a list screen is open; every event or (re)subscribe → `catchUp(listId)`.

## Layout
```
project.yml            XcodeGen spec (targets, configs, schemes)
Config/*.xcconfig      Dev / Staging / Prod settings; Secrets.xcconfig is git-ignored
BabeGetThis/           App sources (App/, Core/, Features/, Resources/)
BabeGetThisTests/      XCTest unit tests (test plan Unit, the default)
BabeGetThisIntegrationTests/  Tests against the local Docker Supabase (test plan Integration only)
TestPlans/             Unit + Integration .xctestplan files; they name targets by XcodeGen's stable ids
supabase/              config.toml (project_id babe-get-this-ios, ports 553xx) + migrations 001-006 copied from Android
scripts/               make-app-icons.swift (regenerates AppIcon / -Dev / -Staging from the Android icon),
                       make-launch-icon.swift (regenerates LaunchIcon from the AppIcon art)
```

## Overnight harness (`harness/night/`)
- `run-night.sh nights/<id>.json` = preflight → `claude -p` workers in `../ios-night/<id>/<task>` worktrees → `integrate.py`
  (scope/messages/clean checks, the task's features.json acceptance commands, merge into local `night/<id>/integration`,
  full suite after EACH merge with the merge undone if it breaks, merged tasks marked done). `run-waves.sh` chains dependent runs.
  Briefs: `harness/night/briefs/<task-id>.md`. Spec: `docs/superpowers/specs/2026-11-11-*`.
- `scripts/verify.sh <sim>` is the only build entry point (max two concurrent xcodebuilds, offline package cache).
- `scripts/git-hooks/commit-msg` (via `core.hooksPath`) rejects attribution trailers.

## UI
- Colours live in the asset catalog (light + dark). Primary, the list accents and the dark palette are Android's
  (`ui/theme/Color.kt`); the light surfaces are iOS's own warm cream and blush (spec 2026-12-28).
  Use `AppColors.*` and `ListAccent(listId:)`; never hard-code hex values in views.
- Spacing and radii: `AppMetrics`. Buttons: `PrimaryButtonStyle`, `OutlinedButtonStyle`, `TonalFABStyle`.
- System font in the rounded design (`bgtTypography()`, `NavigationBarTypography`) with Dynamic Type text styles.
  No numeric font sizes: a size that must be a number is an `@ScaledMetric` (`PolishPassTests` checks).
- The mascot is drawn in code: `PebbleMascot(look)` and `PebbleDuo()` in `Core/DesignSystem/Mascot/`. Decorative,
  hidden from VoiceOver, still under Reduce Motion.
- Copy lives in `BabeGetThis/Resources/Localizable.xcstrings` under Android's `strings.xml` keys (iOS-only
  keys get a comment). Use the generated symbols, `Text(.shoppingListEmptyTitle)` /
  `String(localized: .snackbarDeleted(name))`; never a user-facing literal. `TextField(LocalizedStringResource, ...)`
  is iOS 26+, so pass `String(localized:)` there. Icon-only buttons need `.accessibilityLabel`.
- Launch argument `-sampleData` (non-prod only) skips Welcome and shows sample lists, for screenshots.

## Commands
```bash
xcodegen generate
xcodebuild -project BabeGetThis.xcodeproj -scheme BabeGetThis-Dev \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
# Integration tests (fail, never skip, without the stack), from the repo root. This repo's stack
# (babe-get-this-ios) runs on 553xx (API 127.0.0.1:55321), next to the Android stack on 543xx; the tests
# only reach 55321. These commands only act on this project: never `supabase stop --all`.
./scripts/check-migrations.sh   # supabase/migrations still match the Android clone (skips without it)
./scripts/check-android-strings.sh   # StringCatalogTests' copy of Android's strings.xml is current (skips without it)
scripts/tests/check-android-strings.test.sh   # tests for that check, on throwaway repos
supabase start && supabase db reset --local
./scripts/verify.sh "iPhone 18 Pro" -testPlan Integration -only-testing:BabeGetThisIntegrationTests
supabase stop
```

## Environments
| Config  | Bundle ID                   | Supabase                       | Transcribe API                                     |
|---------|-----------------------------|--------------------------------|----------------------------------------------------|
| Dev     | com.babegetthis.ios.dev     | local Docker (127.0.0.1:54321) | http://127.0.0.1:8080/                             |
| Staging | com.babegetthis.ios.staging | real staging (vdiheceziirgvbudxdxg) | https://babegetthisapis-staging.up.railway.app/ |
| Prod    | com.babegetthis.ios         | production                     | https://babegetthisapis-production.up.railway.app/ |

Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and fill in keys.
