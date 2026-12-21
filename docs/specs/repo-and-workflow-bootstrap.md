# repo-and-workflow-bootstrap

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T01-repo-and-workflow-bootstrap.md` (`R03`, `R11`, `R15`).

## Goal
Add project documentation (`README.md`), a single-command simulator verification script (`scripts/check.sh`), and `#if DEBUG` gating for sample-scan UI/helpers so Release builds never expose prototype controls.

## Acceptance criteria
- [ ] `README.md` documents project structure, XcodeGen regeneration, `./scripts/check.sh`, and Files storage layout.
- [ ] `scripts/check.sh` is executable, auto-selects an available iOS 26+ iPhone simulator, and runs `xcodebuild test` cleanly.
- [ ] `Create Sample Scan` UI and sample-page generation in `HomeView.swift` / `DocumentImageProcessor.swift` are gated behind `#if DEBUG` so Release builds contain zero prototype sample controls.
- [ ] `./scripts/check.sh` exits `0` with all existing `BroScannerTests` passing and zero compiler warnings.
- [ ] Release `iphoneos` build (`CODE_SIGNING_ALLOWED=NO`) exits `0` with zero compiler warnings.

## Scope-out
- Async storage refactoring (`T02`).
- Editing/markup composition fixes (`T03`).
- Expanded unit/UI test suites (`T04`, `T05`) and app icon/SideStore scripts (`T06`).
