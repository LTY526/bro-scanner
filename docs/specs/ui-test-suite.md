# ui-test-suite

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T05-ui-test-suite.md` (`R01`, `R02`, `R03`, `R05`, `R06`, `R07`, `R08`, `R13`, `R15`).

## Goal
Add the `BroScannerUITests` target to `project.yml` and `scripts/check.sh`, wire deterministic `#if DEBUG` test fixture seeding isolated under `BRO_SCANNER_TEST_STORE`, and verify end-to-end Documents, Document Detail, Editor, QuickLook, and Settings flows on iOS Simulator.

## Acceptance criteria
- [ ] `BroScannerUITests` target is defined in `project.yml`, generated into `bro-scanner.xcodeproj`, and executed by `./scripts/check.sh`.
- [ ] `#if DEBUG` seeding hook runs only when `BRO_SCANNER_TEST_STORE` and `BRO_SCANNER_UI_TEST_SEED` are set; Release builds exclude all test seeding code.
- [ ] UI tests verify Documents empty-state & floating `+` capture menu parity, compact hero card (no Scan/pages/formats), List/Grid toggle with mixed portrait + landscape fixtures, Sort menu, and collapsible Search bar.
- [ ] UI tests verify Document Detail 2-button (`Edit` | `Add`) action row, Markup button inside `DocumentEditorView`, per-quality High/Standard/Compact conversion & Export state, QuickLook `Done` button dismissal, and top-right Delete confirmation.
- [ ] UI tests verify Settings appearance tiles (`Light` / `Dark` / `System`) and absence of any manual `Verify Files on Disk` button.
- [ ] `./scripts/check.sh` passes both `BroScannerTests` and `BroScannerUITests` with zero failures and zero compiler warnings.

## Scope-out
- Physical camera and VisionKit live viewfinder tests (`T06` device smoke checklist).
