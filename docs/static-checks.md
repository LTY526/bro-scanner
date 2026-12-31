# Static checks

Last reviewed: 2026-12-31
Entrypoint: `scripts/check.sh` (fast static checks only: `./scripts/check.sh --static-only`)

## Standard strict tooling

| Stack | Tool | Config | Mode |
| --- | --- | --- | --- |
| Swift 6 / iOS 26 | Xcode / Swift compiler | `project.yml` (`SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`) | Warnings as errors |
| Swift (production `src/`) | SwiftLint | `.swiftlint.yml` | `--strict` error-only safety rules (zero style nitpicks) |
| Shell scripts | `bash -n` | `scripts/check.sh` | Error-only syntax check |

## Custom invariant rules (`scripts/check-invariants.mjs`)

| ID | Rule (plain English) | Linked principle / goal | Status |
| --- | --- | --- | --- |
| SC-01 | Block UI design-token drift and hand-editing vendored `BroDesign` files | `DP-05`, `SG-library-ui-and-navigation-02` | active |
| SC-02 | Keep sideload packaging safe (no paid entitlements, cloud/push APIs, or shared Debug/Release bundle IDs) | `DP-03`, `PG-03`, `NG-01`, `NG-02` | active |
| SC-03 | Keep sample-scan generators and UI-test fixture seeding gated behind `#if DEBUG` | `DP-03`, `SG-library-ui-and-navigation-02` | active |
| SC-04 | Block skipped or disabled tests without an explicit opt-in or tracked reason | Test hygiene | active |
| SC-05 | Block `Mock*`, `Stub*`, `Fake*`, and `URLProtocol` test doubles in `tests/` | Test hygiene | active |
| SC-06 | Block `.tabBarMinimizeBehavior(.onScrollDown)` on FAB-bearing `TabView` shells | `DP-05`, `SG-library-ui-and-navigation-02` | active |

### SC-01. Block UI design-token drift and hand-editing vendored `BroDesign` files
- **Why:** Keeps screens aligned with `bro-design` tokens and ensures vendored design files are always updated cleanly through `bro-design/scripts/sync.mjs`.
- **Bad:** `.foregroundStyle(.blue)` in a SwiftUI view, or manually editing `src/App/Shared/BroDesign/BroTokens.swift` so its SHA-256 differs from `bro-design.lock.json`.
- **Good:** `.foregroundStyle(BroColor.accent)`, and syncing `BroDesign` through `bro-design/scripts/sync.mjs`.
- **Enforced by:** `scripts/check-invariants.mjs` (verifies `bro-design.lock.json` hashes and invokes sibling `bro-design/scripts/audit-drift.mjs` when present)
- **Added from:** Initial bootstrap (`DP-05`, `SG-library-ui-and-navigation-02`)
- **Status:** active

### SC-02. Keep sideload packaging safe (no paid entitlements, cloud/push APIs, or shared Debug/Release bundle IDs)
- **Why:** Paid entitlements (`CloudKit`, `iCloud`, `aps-environment`, App Groups) break free-certificate sideloading, and sharing a bundle ID across Debug and Release risks overwriting the live library during testing.
- **Bad:** `import CloudKit`, `registerForRemoteNotifications()`, adding `aps-environment` / iCloud / App Group keys to `project.yml` or `.entitlements`, or removing the Debug `PRODUCT_BUNDLE_IDENTIFIER` override in `project.yml`.
- **Good:** Zero-entitlement local storage under `Scans/` and distinct `local.bro-scanner.ios` / `local.bro-scanner.ios.debug` bundle IDs.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-03`, `PG-03`, `NG-01`, `NG-02`)
- **Status:** active

### SC-03. Keep sample-scan generators and UI-test fixture seeding gated behind `#if DEBUG`
- **Why:** Prototype sample-scan controls and UI-test seeding hooks must never ship inside Release IPAs.
- **Bad:** Calling `DocumentImageProcessor.generateSamplePages()` or checking `BRO_SCANNER_UI_TEST_SEED` outside an active `#if DEBUG` block.
- **Good:** Wrapping sample-scan generators, buttons, and `seedUITestFixtures` inside `#if DEBUG ... #endif`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-03`, `SG-library-ui-and-navigation-02`)
- **Status:** active

### SC-04. Block skipped or disabled tests without an explicit opt-in or tracked reason
- **Why:** Prevents silently skipping failing or inconvenient tests while still permitting opt-in README screenshot capture tests.
- **Bad:** `@Test(.disabled()) func testImport()` or `throw XCTSkip("flaky")` in `tests/`.
- **Good:** Running all tests unconditionally, or opt-in screenshot capture gated on `BRO_SCANNER_CAPTURE_SCREENSHOTS` (or an explicit `// tracked-skip: <reason>` comment).
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (test hygiene)
- **Status:** active

### SC-05. Block `Mock*`, `Stub*`, `Fake*`, and `URLProtocol` test doubles in `tests/`
- **Why:** `bro-scanner` is 100% local and offline; running real stores and processors against isolated temporary directories avoids brittle mock-only tests.
- **Bad:** Defining `final class MockDocumentFileStore` or a `URLProtocol` subclass inside `tests/`.
- **Good:** Exercising real `DocumentFileStore`, `DocumentLibraryStore`, and `BatchExportEngine` against temporary directories (`BRO_SCANNER_TEST_STORE`).
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (test hygiene)
- **Status:** active

### SC-06. Block `.tabBarMinimizeBehavior(.onScrollDown)` on FAB-bearing `TabView` shells
- **Why:** On iOS 26 hardware, `.tabBarMinimizeBehavior(.onScrollDown)` exposes no public collapse animation progress (causing ~1 s `UITabBar.hitTest` lag and stuck-collapsed desync against the bottom-right floating `+` capture Menu FAB).
- **Bad:** Applying `.tabBarMinimizeBehavior(.onScrollDown)` on `AppShell`'s `TabView`.
- **Good:** Keeping the always-visible native `TabView` with the `56×56 pt` `captureFloatingMenu` FAB positioned cleanly above it.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Harvest from `bro-design v0.1.7` hotfix revert (`D08`, `DP-05`)
- **Status:** active
