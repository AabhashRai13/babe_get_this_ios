# Xcode Cloud

Xcode Cloud builds, tests and delivers the app. GitHub keeps the source and the pull requests.
Workflows live in App Store Connect, not in this repository; this page is their written record, so
change both together.

Status: the repository is ready, the workflows are not set up yet. Until the [cutover](#cutover-from-github-actions)
is finished, `.github/workflows/` stays in place as the way back.

## How it fits together

```
pull request             "Pull Request"    unit tests                          -> status on GitHub
merge into development   "Development"     production build + unit tests
every Sunday, or by hand "Comprehensive"   unit + UI tests with coverage
by hand, on development  "TestFlight"      settings check -> archive -> symbols -> internal testers
```

Work merges into `development`, and testers get their builds from there. `main` holds only what was
released: `development` is merged into it after the App Store release, and that merge builds nothing.

| In the repository | What it is for |
|---|---|
| `BabeGetThis.xcodeproj` | Committed, because Xcode Cloud needs a project that is always there. Generated from `project.yml` by `scripts/generate-project.sh`. |
| `ci_scripts/ci_post_clone.sh` | Project up to date? For an archive: production settings valid? For a pull request: no production settings, and the script tests. |
| `ci_scripts/ci_pre_xcodebuild.sh` | For an archive: writes `Config/Secrets.xcconfig`. |
| `ci_scripts/ci_post_xcodebuild.sh` | For an archive: checks the app's settings and sends the dSYMs to Crashlytics. |
| `TestPlans/Unit.xctestplan` | Unit tests. |
| `TestPlans/Full.xctestplan` | Unit tests and `BabeGetThisUITests`, with coverage. |
| `TestPlans/Integration.xctestplan` | Needs the local Supabase in Docker. **Not run by Xcode Cloud**, see below. |

Things to know about the machines:

- Each action gets a new machine. Only files in git and the workflow's environment variables are there.
- Tests run on a machine **without the source code**. A test that needs a repository file must have it
  as a resource of the test bundle, as `PolishPassTests` does.
- Packages come from `Package.resolved` only. All of them are public, so no access has to be granted.

## Changing the project

Adding, moving or deleting a source file changes nothing in the project: its folders are synchronized.
After a change to `project.yml` or `Package.resolved`, run this and commit the result:

```bash
scripts/generate-project.sh
```

`scripts/verify.sh` does it too. Xcode Cloud fails with `PROJECT FAIL` when it was forgotten.
Do not change build settings in Xcode: the next generation removes them.

## Setting it up

Needs the Account Holder, Admin or App Manager role, and admin rights on the GitHub repository.

1. Open `BabeGetThis.xcodeproj` on `development` in Xcode. Report navigator > Cloud > Get Started.
2. Choose the product with the bundle id `com.babegetthis.ios`. It is the only one offered.
3. **Edit the suggested workflow before the first build** into "Pull Request" below. Xcode suggests an
   archive of the default branch, `main`: before the first release that is only the starter
   project, and an archive fails without production settings.
4. Grant access to GitHub, for this repository only. Start the first build on `development`.
5. In App Store Connect > Babe, Get This > Xcode Cloud, add the other three workflows.

### Settings all workflows share

Create one custom alias for Xcode and one for macOS, and use them in every workflow, so that a version
is changed in one place.

- **Xcode: 27.3**, the version the app is developed with. If the list does not have it, take the newest 27.x.
- **macOS**: the newest release offered for that Xcode.
- Test destination: **iPhone 18 Pro**, newest iOS. One is enough: the app is iPhone only.

### The workflows

| | Pull Request | Development | Comprehensive | TestFlight |
|---|---|---|---|---|
| Start condition | Pull Request Changes: any source branch, target `development` or `main` | Branch Changes: `development` | Schedule: `development`, weekly, Sunday night. Manual Start: any branch | Manual Start: branch `development` only |
| Auto-cancel builds | on | on | on | off |
| Files and folders | any | Don't start for: folders `docs`, `harness`, `supabase`, `.github`, `.claude`; extension `md` | n/a | n/a |
| Clean | off | off | off | **on** |
| Actions | Test: `BabeGetThis-Dev`, plan `Unit`, required to pass | Build: `BabeGetThis-Prod`, any iOS device. Test: `BabeGetThis-Dev`, plan `Unit` | Test: `BabeGetThis-Dev`, plan `Full` | Archive: `BabeGetThis-Prod`, iOS, "TestFlight and App Store" |
| Environment variables | **none** | **none** | **none** | [the nine below](#production-settings) |
| Restrict editing | off | off | off | **on** |
| Post-action | none | Notify on failure | Notify on failure | TestFlight Internal Testing: the internal group |

Why it is like this:

- "Pull Request" builds the merge of both branches. It needs no build action: testing compiles the app.
- "Development" compiles the production configuration, which no pull request does. It repeats the unit tests,
  because two pull requests that pass alone can break each other. Auto-cancel makes one build of several
  quick merges.
- "TestFlight and App Store" only makes the build *eligible* for the App Store, so the build that testers
  approved can be the one released. Nothing is submitted for review: that stays a manual step.

### Requiring it on pull requests

Xcode Cloud reports to GitHub by itself, but GitHub blocks a merge only when told to. After the first
pull request build: GitHub > Settings > Rules > Rulesets > New branch ruleset, targets `development` and `main`, "Require a
pull request before merging" and "Require status checks to pass". Pick the check with the name that the
pull request shows for the "Pull Request" workflow. Add it only after that check has reported once: a
required check that never reports blocks every merge.

## Production settings

Set these in the environment of the **TestFlight** workflow and nowhere else, each marked **Secret**.
A pull request can change the scripts and tests that run in its build, so it could read any variable of
the "Pull Request" workflow. That build fails if it finds one of them.

| Variable | Value |
|---|---|
| `PROD_SUPABASE_URL` | Address of the production Supabase project, `https://...` |
| `PROD_SUPABASE_ANON_KEY` | Its anon (publishable) key. Never the service role key. |
| `PROD_GOOGLE_IOS_CLIENT_ID` | Google OAuth client of `com.babegetthis.ios` |
| `PROD_GOOGLE_REVERSED_CLIENT_ID` | The same id, reversed |
| `PROD_FIREBASE_GOOGLE_APP_ID` | `GOOGLE_APP_ID` in `GoogleService-Info.plist` |
| `PROD_FIREBASE_GCM_SENDER_ID` | `GCM_SENDER_ID` |
| `PROD_FIREBASE_API_KEY` | `API_KEY` |
| `PROD_FIREBASE_PROJECT_ID` | `PROJECT_ID` |
| `APP_STORE_ID` | Optional: the app's id in digits, for "Rate the app" |

The first eight are required. A missing or malformed one stops the build in the post-clone script, before
packages are resolved, and the log names it without its value.

### Firebase

- Production is the Firebase project `babe-get-this`, the one the Android app uses. Staging is
  `babe-get-this-stg`. Dev sends nothing.
- The iOS app has to be registered there once: Firebase console > `babe-get-this` > Project settings >
  Your apps > Add app > Apple, bundle id `com.babegetthis.ios`. Download `GoogleService-Info.plist`, copy
  the four values into the variables above, and delete the file. Skip the console's code steps.
- `GoogleService-Info.plist` is not in the app and not in git. The values go from `Config/Prod.xcconfig`
  into Info.plist, and `TelemetryVendors` configures Firebase with them.
- Only Analytics and Crashlytics use Firebase. Sign-in is Supabase, so it works without Firebase.
- The app keeps Firebase off, without an error, when a value is missing or malformed. That is why both
  the settings and the archived app are checked.

## Signing

Xcode Cloud signs with a certificate and profile that Apple manages. There is nothing to export, store
or renew. The project uses automatic signing with team `D2P98R57L2`.

| Configuration | Bundle id | Archived by Xcode Cloud |
|---|---|---|
| Prod | `com.babegetthis.ios` | yes |
| Staging | `com.babegetthis.ios.staging` | no |
| Dev | `com.babegetthis.ios.dev` | no |

The app is one target without extensions. Its only capability is Sign in with Apple, which must stay
enabled on the App ID.

## Delivering to TestFlight

1. Run the integration tests on the Mac (below) if the change touches sync, sharing or sign-in.
2. App Store Connect > Xcode Cloud > TestFlight > Start Build, branch `development`.
3. The build appears for the internal group once Apple has processed it.

- The build number is Xcode Cloud's own (`CI_BUILD_NUMBER`): a whole number that rises with every build
  of any workflow, so numbers in TestFlight have gaps.
- The version is `MARKETING_VERSION` in `project.yml`. Raise it once a version is live on the App Store.
- Apple keeps a build's files for 30 days. Download the archive of a build that goes to the App Store.
- To release: choose the approved build for the version in App Store Connect and submit it by hand. Once
  it is live, merge `development` into `main`.

## Integration tests

They need the local Supabase in Docker, which Xcode Cloud's machines do not offer, and they must not run
against a hosted project. Run them on the Mac:

```bash
supabase start && supabase db reset --local
```

```bash
./scripts/verify.sh "iPhone 18 Pro" -testPlan Integration -only-testing:BabeGetThisIntegrationTests
```

## Compute hours

25 hours a month are included. Xcode Cloud counts the time of every action, also when actions run side
by side. Measured so far, on other machines:

| | Mac used for development | GitHub runner |
|---|---|---|
| Compile app and tests, nothing cached | 1 min | |
| Compile, unit tests | 1.5 min | 21 min |
| 1241 unit tests alone | 20 s | |
| 3 UI tests alone | 35 s | |
| Production archive | | 6 min |

Compiling is nearly all of it, so running fewer unit tests saves nothing. Fewer builds do.
Estimate for a month like the last ones (20 pull requests, each built twice, merged in small groups):

| Workflow | Builds | Minutes each | Hours |
|---|---|---|---|
| Pull Request | 40 | 12 to 21 | 8 to 14 |
| Development | 12 | 18 to 29 | 4 to 6 |
| Comprehensive | 4 | 15 to 25 | 1 to 2 |
| TestFlight | 4 | 8 to 15 | 0.5 to 1 |
| **Total** | | | **13 to 23** |

Replace the minutes with real ones after the first week (App Store Connect > Users and Access > Xcode
Cloud). If a month heads for more than 20 hours, in this order: run `scripts/verify.sh` before pushing;
push once instead of after every commit; put `[ci skip]` in the last commit message of a push that needs
no build; remove the test action from "Development"; make "Comprehensive" manual only.

## When something fails

| Message | What to do |
|---|---|
| `PROJECT FAIL` | Run `scripts/generate-project.sh` and commit the result. |
| `SETTINGS FAIL: fix these` | Correct the named variables in the TestFlight workflow. |
| `SETTINGS FAIL: remove these` | Production variables are attached to the "Pull Request" workflow. Remove them. |
| `ARCHIVE FAIL` | A setting did not reach the app: compare `Config/Prod.xcconfig` and `info` in `project.yml`. |
| `SYMBOLS FAIL` | No dSYM, or the Firebase package moved `upload-symbols`. The path is in `ci_scripts/upload-crash-symbols.sh`. |
| A test fails only in Xcode Cloud | It probably reads a file from the repository. Make it a resource of the test bundle. |
| No status on a pull request | It must target `development` or `main`. Check the GitHub access under Xcode Cloud > Settings > Repositories. |
| Missing capability when signing | Enable Sign in with Apple on the App ID `com.babegetthis.ios`. |

The scripts can be tried on the Mac with made-up settings: `scripts/tests/xcode-cloud-scripts.test.sh`.

## Cutover from GitHub Actions

Do these in order. Do not start a step before the one above it has worked.

1. Merge the pull request that brings this page into `development`. `testflight.yml` still runs on every
   merge there, so until step 6 a merge also uploads a build from GitHub.
2. Set up the "Pull Request" workflow. A build passes.
3. All unit tests pass in it.
4. A pull request on GitHub shows its status.
5. The "TestFlight" workflow delivers a build to the internal group, and a test crash is readable in Crashlytics.
6. Turn the old workflows off: `gh workflow disable tests.yml` and `gh workflow disable testflight.yml`.
7. Require the Xcode Cloud check on `development` and `main`.
8. After two weeks without needing them, remove: both workflow files, `scripts/release/`, `scripts/ci/`,
   `project.release.yml`, the GitHub environment `testflight` with its seven secrets, and the App Store
   Connect API key it used. Then revoke the old Apple Distribution certificate.

**Going back**, any time before step 8: enable both workflows again and remove the required check. The next
merge into `development` starts `testflight.yml`. It needs the Firebase values in its secret
`PROD_SECRETS_XCCONFIG` too. Its build numbers are its own count (`3.1`, `4.1`), so raise
`MARKETING_VERSION` in that merge if Xcode Cloud has already uploaded higher ones for the version.
