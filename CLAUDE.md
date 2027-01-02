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
  migrations 001–006 (copied into `supabase/migrations` from `../android/Babe-get-this/supabase/migrations`)
  and the ones written here first, 007 on (`supabase/ios-first-migrations.txt`, for Android to copy).
- Signing, archiving and App Store uploads happen in the pipeline (Xcode Cloud, or until the cutover
  `.github/workflows/testflight.yml` with `scripts/release/`), never from the build loop. Only the owner
  runs `scripts/release/setup-signing-secrets.sh` (once a year) or rehearses `build-ipa.sh` on the Mac.

## Reference
- Android reference branch: `feat/got-this` (PR 39); for Got This itself `main`, which fixed several things after it.
- Read: `docs/technical-decisions/*`, `docs/product-decisions/*`, `docs/superpowers/specs/*`,
  `supabase/migrations/001-006`, `REALTIME_TEST_FINDINGS.md` (all under the Android folder).
- Parity spec for this app: `docs/PARITY.md` (once written).

## Stack
- SwiftUI, iOS 17+, `@Observable`, Swift 6 language mode.
- GRDB.swift (local DB), supabase-swift (Auth, PostgREST, Realtime), URLSession + AVAudioRecorder (voice),
  AuthenticationServices (Sign in with Apple), GoogleSignIn-iOS, Firebase (Analytics, Crashlytics).
- XcodeGen: `project.yml` is the source of truth. `BabeGetThis.xcodeproj`, `Info.plist` and the
  entitlements are generated from it **and committed**, because Xcode Cloud needs them in the repository.
  After changing `project.yml` or `Package.resolved`, run `scripts/generate-project.sh` and commit the
  result. New source files need nothing: the folders are synchronized.
- No DI framework: `AppContainer` is the composition root. MVVM + Repository, like Android.

## Key behaviour rules (from the Android app)
- Offline-first, exactly like Android: port `core/sync/SyncEngine.kt` (+ ShareRepository, paging, SyncTrigger)
  method by method into a Swift `actor`. Lists push before items; a list's first push is a plain INSERT.
  Always UPDATE existing local rows, never INSERT OR REPLACE.
- Got This: a tick goes through `TickStore`, which writes the item (with `pickedUpAt`), its purchase and its outbox
  row in one transaction. Never set `isPickedUp` any other way: a tick without an outbox row records no purchase
  on the server. Design: `docs/superpowers/specs/2027-01-02-ios-got-this-design.md`.
- Realtime: one channel `list-<id>` only while a list screen is open; every event or (re)subscribe → `catchUp(listId)`.

## Layout
```
project.yml            XcodeGen spec (targets, configs, schemes)
BabeGetThis.xcodeproj  Generated from project.yml and committed (scripts/generate-project.sh)
ci_scripts/            What Xcode Cloud runs around each build (docs/XCODE_CLOUD.md)
project.release.yml    project.yml + distribution signing for the app target's Prod config (pipeline only)
.github/workflows/     tests.yml (unit tests on PRs), testflight.yml (by hand, development -> TestFlight)
Config/*.xcconfig      Dev / Staging / Prod settings; Secrets.xcconfig is git-ignored
BabeGetThis/           App sources (App/, Core/, Features/, Resources/)
BabeGetThisTests/      XCTest unit tests (test plan Unit, the default)
BabeGetThisIntegrationTests/  Tests against the local Docker Supabase (test plan Integration only)
BabeGetThisUITests/    A few journeys on the sample lists (test plan Full only)
TestPlans/             Unit, Full + Integration .xctestplan files; they name targets by XcodeGen's stable ids
supabase/              config.toml (project_id babe-get-this-ios, ports 553xx) + migrations 001-006 copied from Android and 007 on
                       written here first; functions/revoke-apple-access disconnects Sign in with Apple
scripts/               make-app-icons.swift (regenerates AppIcon / -Dev / -Staging from the Android icon),
                       make-launch-icon.swift (regenerates LaunchIcon from the AppIcon art)
scripts/ci/            install-xcodegen (the fixed XcodeGen release both workflows install)
scripts/release/       what testflight.yml runs (install-signing, build-ipa, upload-to-testflight) + setup-signing-secrets
```

## Overnight harness (`harness/night/`)
- `run-night.sh nights/<id>.json` = preflight → `claude -p` workers in `../ios-night/<id>/<task>` worktrees → `integrate.py`
  (scope/messages/clean checks, the task's features.json acceptance commands, merge into local `night/<id>/integration`,
  full suite after EACH merge with the merge undone if it breaks, merged tasks marked done). `run-waves.sh` chains dependent runs.
  Briefs: `harness/night/briefs/<task-id>.md`. Spec: `docs/superpowers/specs/2026-11-11-*`.
- `scripts/verify.sh <sim>` is the only build entry point (max two concurrent xcodebuilds, offline package cache).
- `scripts/git-hooks/commit-msg` (via `core.hooksPath`) rejects attribution trailers.

## CI and release: moving to Xcode Cloud
- `docs/XCODE_CLOUD.md` has the workflows, the variables, the cutover steps and the way back.
- Work merges into `development`, and TestFlight builds come from there. `main` is kept clean on purpose:
  it receives `development` only after an App Store release.
- Xcode Cloud runs tests without the source tree: a test that needs a repository file must have it as a
  resource of the test bundle.
- Production settings belong to the TestFlight workflow only, never to one that builds pull requests.

## Release with GitHub Actions (until the cutover is finished)
- A pull request and every merge into `development` run the unit tests (`tests.yml`). Integration tests stay local (Docker).
- Merging into `development` uploads nothing. A TestFlight build is started by hand, for as many merges
  as you like: GitHub > Actions > TestFlight > Run workflow, branch `development` (`testflight.yml`). It
  refuses a commit for which `tests.yml` has not passed (a merge into `development` starts that run),
  archives `BabeGetThis-Prod`, checks the archive and uploads it. A green run means Apple received the
  build: if Apple then rejects it while processing, only Apple's email to the owner says so.
- To run either workflow by hand, its file must be on the default branch (`main`): GitHub offers
  "Run workflow" for no other. For TestFlight choose the branch `development` in that menu; the
  environment refuses a run from any other branch.
- Production is the same build: once testers approve it, pick it for the App Store version in
  App Store Connect and submit it for review by hand. Then merge `development` into `main`, which
  records what shipped and uploads nothing (through a pull request, that merge runs `tests.yml`).
- The version is `MARKETING_VERSION` in `project.yml`: raise it in a PR once a version is live on the
  App Store, because Apple then refuses further builds of it. The build number is the workflow's run
  number and attempt (`41.1`, and `41.2` when that run is re-run), so never rename `testflight.yml`.
- Secrets live in the GitHub environment `testflight`, which only runs for the branch `development`.
  That rule is all that keeps them from a fork or a pull request, so: never use the environment in
  a workflow triggered by `pull_request_target`, never add a second branch to it, and do not make
  `development` the default branch (`schedule`, `issue_comment` and `workflow_run` run on the
  default branch). Whoever can push to `development` can read the secrets.
  The repo is public: never print a secret in a workflow, never upload the IPA as an artifact.
- The pipeline's App Store Connect key (`ASC_API_KEY_P8`, `ASC_KEY_ID`) must be an upload key: role
  Developer, enough to upload a build. The key that creates and revokes certificates stays on the
  owner's Mac and is never stored in GitHub.
- The Apple Distribution certificate and the profile "Babe Get This App Store" last one year.
  `scripts/release/setup-signing-secrets.sh` creates them and sets every secret (it takes both
  keys); the pipeline says so when they have expired.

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
scripts/generate-project.sh
xcodebuild -project BabeGetThis.xcodeproj -scheme BabeGetThis-Dev \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
# Integration tests (fail, never skip, without the stack), from the repo root. This repo's stack
# (babe-get-this-ios) runs on 553xx (API 127.0.0.1:55321), next to the Android stack on 543xx; the tests
# only reach 55321. These commands only act on this project: never `supabase stop --all`.
./scripts/check-migrations.sh   # supabase/migrations still match the Android clone, apart from the iOS-first ones (skips without it)
./scripts/check-android-strings.sh   # StringCatalogTests' copy of Android's strings.xml is current (skips without it)
for test in scripts/tests/*.test.sh; do "$test"; done   # tests for the scripts, on made-up input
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
