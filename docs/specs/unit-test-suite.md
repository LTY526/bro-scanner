# unit-test-suite

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T04-unit-test-suite.md` (`R02`, `R04`, `R05`, `R07`, `R08`, `R10`, `R12`, `R15`).

## Goal
Extract pure search/sort query helpers and expand `BroScannerTests` into comprehensive, isolated Swift Testing suites covering storage, per-quality formats, migrations, corruption quarantine, disk rename, non-destructive editing + Markup composition, and library search/sort.

## Acceptance criteria
- [ ] Every test uses an isolated temporary store and cleans up after itself.
- [ ] Unit tests verify independent High, Standard, and Compact JPEG + PDF files, zero PNG/HEIC output formats, and legacy `library.json` migration (`"balanced"` -> `.standard`, unknown formats dropped, missing `markupRelativePath` -> `nil`).
- [ ] Unit tests verify external deletion detection, partial missing state, restore, corrupted-JSON quarantine, rename-on-disk for available exports, constant-FD watched directory list, and path traversal rejection.
- [ ] Unit tests verify non-destructive rotate/crop/filter/reorder/delete, QuickLook Markup + subsequent transform composition, Reset restoring original and cleaning up derived files, and outdated export detection.
- [ ] Unit tests verify search filtering (title, notes, format names) and sorting (Date/Name, Ascending/Descending).
- [ ] `./scripts/check.sh -only-testing:BroScannerTests` exits `0` with 100% passing tests across two consecutive runs and zero compiler warnings.

## Scope-out
- XCUITest UI automation (`T05`).
- Physical camera / VisionKit hardware capture (`T06`).
