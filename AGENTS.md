# Repository Guidelines

## Project Structure & Module Organization
- `Packages/OurHoursCore/` – Shared Swift Package (`OurHoursCore` + `OurHoursWidgetShared`) containing BLE, encryption/sync, persistence, location matching, and domain models.
- `Apps/OurHoursiOS/` – Main iOS SwiftUI app (deployment target iOS 26.0+, Release Bundle ID `io.github.inazumimakoto.OurHours`, Debug Bundle ID `io.github.inazumimakoto.OurHours.dev`).
- `Apps/OurHoursWidget/` – Home Screen / Lock Screen Widget extension (Release Bundle ID `io.github.inazumimakoto.OurHours.widget`).
- `Apps/OurHoursiOSTests/` – Swift Testing suite for the iOS app.
- `Apps/OurHoursMacPeer/` – macOS development peer app (versioned independently from iOS releases).
- `AppStoreAssets/` – App Store metadata (`metadata/app-info/{ja,en-US,zh-Hant}.json`, `metadata/version/<X.Y.Z>/{ja,en-US,zh-Hant}.json`), Plus copy, and localized screenshots.
- `docs/` – Specifications, GitHub Pages site (`docs/index.html`, `docs/zh-Hant/`), App Store metadata docs, and release notes (`docs/release-notes-vX.Y.Z.md`).
- `scripts/` – Metadata sync (`scripts/asc_sync_metadata.sh`) and screenshot rendering helpers.

## Build, Test, and Development Commands
- `swift test --package-path Packages/OurHoursCore` – Runs the core package unit test suite.
- `xcodebuild test -project OurHours.xcodeproj -scheme OurHoursiOS -destination 'platform=iOS Simulator,id=<iOS26+ Simulator UDID>' CODE_SIGNING_ALLOWED=NO` – Runs `OurHoursiOSTests` on an available iOS 26+ Simulator (discover UDID via `xcodebuild -project OurHours.xcodeproj -scheme OurHoursiOS -showdestinations`).
- `xcodebuild build -project OurHours.xcodeproj -scheme OurHoursiOS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO` – Fast unsigned device build check.

## Coding Style & Localization Guidelines
- Follow Swift 6 concurrency and Swift API Design Guidelines. Use `OHText(ja, zhHant)` for all user-facing strings in `OurHoursiOS` and `OurHoursWidget`.
- `OurHours` ships in **Japanese (`ja`)** and **Traditional Chinese (`zh-Hant`)** in-app, and maintains **three App Store Connect locales**: `ja`, `en-US`, and `zh-Hant`.
- Never store or expose unencrypted user records or media in CloudKit; maintain compatibility with `PairSpaceCrypto` wire formats and existing persisted data.

## Commit & Push Guidelines
- Use concise, clear commit summaries describing the actual user-visible or technical changes.
- Before pushing, fetch and reconcile with `origin/main` so local history does not diverge.
- Never commit temporary build outputs (`.xcarchive`, `.ipa`, `/tmp` staging directories) into the repository.

## Release Workflow (Commit, Tag, Push & App Store Connect Submission)
Treat requests such as 「タグつけてコミットプッシュして」「タグつけてコミットプッシュしといて」 as the **end-to-end iOS release workflow**:
1. Determine version/build and update `OurHours.xcodeproj/project.pbxproj`.
2. Draft user-facing update notes and update 3-locale App Store metadata (`ja`, `en-US`, `zh-Hant`).
3. Commit, create an annotated tag `vX.Y.Z`, and push `origin/main` and that tag only.
4. Build, upload, validate, and submit the iOS release to App Store Connect via `asc` CLI (`App ID: 6837734308`, `DEVELOPMENT_TEAM: V7XG8HDQL4`, release type `AFTER_APPROVAL`).

An ordinary commit/push request (without mentioning tag/release) does **not** trigger a version bump, tag, or App Store Connect submission.

### 1. Comparison Baseline & Version Selection
- Fetch remote branch and tags (`git fetch origin --tags`) and inspect App Store Connect state (`asc versions list --app 6837734308 --output table`, `asc builds list --app 6837734308 --limit 5 --output table`).
- Record the previous `vX.Y.Z` tag in the branch's history as the comparison baseline, regardless of whether that tag was published on the App Store. (Only if no previous `vX.Y.Z` tag exists yet, use the latest `READY_FOR_DISTRIBUTION` App Store version's shipped scope as the user-facing baseline and disclose it explicitly.)
- When resuming a release whose tag already exists, reuse the comparison baseline recorded in that release's `docs/release-notes-vX.Y.Z.md`; never treat the target release tag itself as the baseline.
- Review the cumulative code diff from the baseline to the final release contents, including uncommitted changes intended for the release. Use commit history and docs as supporting context rather than copying commit subjects.
- Unless the user specifies a version:
  - Increment the **minor** version and reset patch to `0` when adding new user-facing features (e.g., `1.4.0` → `1.5.0`).
  - Increment the **patch** version for fixes, performance improvements, and UI refinements without major new features (e.g., `1.4.0` → `1.4.1`).
  - Increment `CURRENT_PROJECT_VERSION` by `+1` monotonically above the highest uploaded build in App Store Connect (and local `project.pbxproj`). Do not re-increment an already-advanced version/build on a retry.
- Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` consistently across **both Debug and Release** for `OurHoursiOS`, `OurHoursWidget`, and `OurHoursiOSTests` in `OurHours.xcodeproj/project.pbxproj` (leave `OurHoursMacPeer` untouched).

### 2. Release Notes & App Store Metadata (`ja`, `en-US`, `zh-Hant`)
- Classify changes relative to the comparison baseline:
  - If a feature was first introduced after the baseline, combine all subsequent fixes, refinements, and UI adjustments to it into one feature item describing its final capabilities (do not separately list bugs users never encountered).
  - Improvements and fixes to features already shipped at the baseline belong under improvements.
  - Include user-visible feature removals and availability/condition changes.
- Omit reverted changes, features unavailable in the Release configuration, internal refactors, tests, debug presets, and development-only settings. Do not use emoji, technical jargon, duplicate items, or filler phrases like 「その他の軽微な修正」. Keep all claims grounded in implemented behavior.
- Group items clearly by user-visible theme (concise `■` sections matching `AppStoreAssets/metadata/version/` style). Omit empty headings.
- Create `AppStoreAssets/metadata/version/<X.Y.Z>/{ja,en-US,zh-Hant}.json` by carrying forward unchanged listing fields (`description`, `keywords`, `marketingUrl`, `promotionalText`, `supportUrl`) from the previous version and updating `whatsNew` accurately in all three locales (ensure no Japanese kana leaks into `zh-Hant`).
- Validate metadata locally before committing:
  ```bash
  asc metadata validate --dir AppStoreAssets/metadata --version <X.Y.Z> --subscription-app --check-urls --output table
  ```
- Save `docs/release-notes-v<X.Y.Z>.md` with the target version/build and comparison baseline outside copyable blocks, followed by separate copyable text blocks for `ja`, `en-US`, and `zh-Hant`. Keep validation details and operational caveats outside the user-facing text blocks.

### 3. Validation, Commit, Tag & Push
- Reuse existing build/test results when they apply to the code being released; version/build bumps, `AGENTS.md`, and release-note/metadata edits alone do not require rerunning full test suites. If executable code or build-affecting settings changed after the last validation, run only the relevant checks needed.
- Reconcile with `origin/main` before committing/tagging.
- Commit all intended release changes (including `project.pbxproj`, `AppStoreAssets/metadata/version/<X.Y.Z>/`, and `docs/release-notes-v<X.Y.Z>.md`), create an annotated tag `v<X.Y.Z>` (`git tag -a v<X.Y.Z> -m "Release v<X.Y.Z>"`), and push the branch and **only that tag**:
  ```bash
  git push origin main
  git push origin v<X.Y.Z>
  ```
- Never run `git push --tags`, and never move or overwrite an existing tag. If the requested tag already exists, verify its commit and remote state before resuming any incomplete push or App Store submission.

### 4. Build, Upload & Submit via `asc` CLI
- Always place temporary `.xcarchive` and `.ipa` outputs outside the repository (e.g., `work=$(mktemp -d)` with cleanup on exit) so the working tree stays clean.
- Verify `asc` authentication first (`asc auth status --output json`).
- Ensure the target App Store version exists with automatic release after approval (`AFTER_APPROVAL`):
  ```bash
  asc versions create \
    --app 6837734308 \
    --version <X.Y.Z> \
    --platform IOS \
    --release-type AFTER_APPROVAL \
    --if-exists update \
    --output table
  ```
- Sync localized metadata (skip screenshots unless screenshots were intentionally updated for this release; if screenshots changed, omit `--skip-screenshots` and pass `--include-61`):
  ```bash
  bash scripts/asc_sync_metadata.sh --version <X.Y.Z> --skip-screenshots
  ```
- Archive, export signed Release IPA, upload, wait for build processing, attach the build, validate, and submit for App Store review:
  ```bash
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  asc publish appstore \
    --app 6837734308 \
    --project OurHours.xcodeproj \
    --scheme OurHoursiOS \
    --configuration Release \
    --signing-style automatic \
    --team-id V7XG8HDQL4 \
    --archive-path "$work/OurHoursiOS.xcarchive" \
    --ipa-path "$work/OurHoursiOS.ipa" \
    --version <X.Y.Z> \
    --build-number <BUILD_NUMBER> \
    --metadata-dir AppStoreAssets/metadata \
    --wait \
    --submit \
    --confirm \
    --timeout 30m \
    --poll-interval 15s \
    --output json
  ```
  - If `asc publish appstore` reports a pre-submission issue (e.g., encryption/export compliance or missing metadata), run `asc validate --app 6837734308 --version <X.Y.Z>` and resolve any blocking issue rather than silently skipping submission.
  - After submission, verify:
    1. Build state (`VALID`) via `asc builds list --app 6837734308 --limit 3 --output table`
    2. Version state (`WAITING_FOR_REVIEW`) and `releaseType` (`AFTER_APPROVAL`) via `asc versions list --app 6837734308 --version <X.Y.Z> --output json`
    3. Temporary archive/IPA directory is removed and `git status` is clean.

### 5. Final Response Reporting
- Provide the Japanese `whatsNew` text in a copyable block and link to `docs/release-notes-v<X.Y.Z>.md`.
- Separately report: version/build, comparison baseline, commit SHA, pushed branch/tag, validation status (distinguishing reused vs newly run checks), and exact App Store Connect submission state (build ID/number, build state, version state, release type). Never claim submission succeeded unless confirmed by `asc` output.
