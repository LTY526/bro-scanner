# Project goals

Last reviewed: 2026-12-29

## Project goals

### PG-01. Fast, effortless capture-to-share workflow on iPhone
- **Outcome:** Scanning, importing, editing/marking up, organizing into folders, searching, and single/batch exporting documents stays fast, intuitive, and visually clean across Dark and Light modes on iOS 26+ iPhones, even as the library grows.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroScannerUITests` (Debug & Release sequential UI flows on `iPhone 18 Pro`)
  2. Dark & Light Release visual audit on `iPhone 18 Pro` / physical iPhone for new or modified screens
  3. Named human/device check on a large multi-document library: cold launch, List/Grid scrolling, two-finger drag flocking, Search, multi-page editor, and batch ZIP export with no perceptible hitching
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`; last recorded pre-v0.1.3 run was `5/5` UI tests green on `v0.1.1`, `2026-12-22`, MemPalace `bro_scanner/folders-and-drag-flocking`); large-library responsiveness check `unmeasured`
- **Target:** `100% BroScannerUITests` pass in Debug & Release, zero clipped/overlapping controls in Dark & Light audits, and smooth interactive responsiveness recorded on a large multi-document library.
- **Status:** active

### PG-02. Lossless document fidelity and resilient local storage
- **Outcome:** Captured pages, untouched originals, QuickLook Markup layers, and byte-exact imported PDFs never degrade silently; metadata updates, renames, disk-sync missing-file recovery, and corrupt-snapshot quarantine stay reliable and backward-compatible.
- **Measured by:** `./scripts/check.sh -only-testing:BroScannerTests` (Debug & Release across all 6 Swift Testing suites)
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`; last recorded pre-v0.1.3 run was `22/22` unit tests green on `v0.1.1`, `2026-12-22`, MemPalace `bro_scanner/folders-and-drag-flocking`, prior to `BatchExportTests` and `DocumentMigrationAndImportTests`)
- **Target:** `100% BroScannerTests` pass in Debug & Release with every new format handler, import/export path, or storage mutation backed by deterministic unit tests.
- **Status:** active

### PG-03. Zero-loss sideload durability and release readiness
- **Outcome:** Unsigned `arm64` Release builds package and install cleanly via sideload, keep Debug (`local.bro-scanner.ios.debug`) and Release (`local.bro-scanner.ios`) safely isolated side-by-side, and upgrade live `library.json` libraries without losing documents or exports.
- **Measured by:**
  1. `./scripts/check.sh -configuration Release` (full Release unit + UI suite)
  2. `./scripts/build-ipa.sh` unsigned `arm64` IPA packaging & manifest check (`MinimumOSVersion = 26.0`, `UIFileSharingEnabled = true`, zero paid-only entitlements)
  3. Named human/device check: pre-release upgrade smoke test against an existing live `Scans/` + `library.json` library
- **Current baseline:** `dist/bro-scanner-0.1.3-unsigned.ipa` built (`1.49 MB`, `2026-12-22`, `e3fcd8f`); Release test run and live-library upgrade smoke check `unmeasured` on `v0.1.3` (`e3fcd8f`)
- **Target:** Every release produces a verified unsigned `arm64` IPA with `100%` Release test pass and a verified zero-loss upgrade check on an existing library.
- **Status:** active

## Subsystem goals

### Subsystem: capture-and-editing
Covers VisionKit capture, `DocumentImportPipeline`, `DocumentFormatHandler` import validation, `DocumentEditorView`, `DocumentImageProcessor`, and QuickLook Markup composition.

#### SG-capture-and-editing-01. Lossless import validation and PDF preservation
- **Outcome:** Files and Photos imports keep imported PDFs byte-for-byte intact (`Pages/source.pdf`, preserving selectable text and vectors), store imported images as JPEG, and strictly reject unsupported or corrupt files without leaving partial artifacts.
- **Measured by:** `./scripts/check.sh -only-testing:BroScannerTests/DocumentMigrationAndImportTests`
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`)
- **Target:** `100%` pass across single/multi-PDF lossless import, mixed PDF+image import, unsupported-file rejection, and staged failure cleanup tests in Debug & Release.
- **Non-regression bar:** Unmodified imported PDFs are never silently rasterized; unsupported or corrupt files fail cleanly with zero orphaned files under `Scans/`; all import classification flows through `DocumentImportPipeline` and `DocumentFormatRegistry`.
- **Status:** active

#### SG-capture-and-editing-02. Non-destructive editing and QuickLook Markup composition
- **Outcome:** Rotate, Crop, Filters, Page Reorder/Delete, and QuickLook Markup compose cleanly inside one `DocumentEditorView` with Cancel/Save semantics and full `Reset` back to untouched originals.
- **Measured by:** `./scripts/check.sh -only-testing:BroScannerTests/DocumentEditingTests`
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`; included in `22/22` unit tests on `v0.1.1`, `2026-12-22`)
- **Target:** `100%` pass across transform + `markupRelativePath` composition, `Reset` recovery, and missing-source error-state tests in Debug & Release.
- **Non-regression bar:** `originalRelativePath` is never overwritten by edits or Markup; applying Rotate/Crop/Filter never discards saved Markup; missing source pages render an explicit error state rather than an infinite spinner.
- **Status:** active

### Subsystem: storage-and-export
Covers `DocumentFileStore`, `DocumentLibraryStore`, `DocumentFormatRegistry`, `BatchExportEngine`, `ZipArchiveWriter`, disk-sync folder watching, and `library.json` persistence.

#### SG-storage-and-export-01. Atomic disk sync, metadata safety, and bounded I/O
- **Outcome:** Heavy media/disk work stays off `@MainActor`, folder watching stays constant-FD (`<= 3`), renames update available export filenames cleanly, externally deleted files are flagged and restorable, and corrupted `library.json` snapshots are quarantined rather than overwritten.
- **Measured by:** `./scripts/check.sh -only-testing:BroScannerTests/DocumentFileStoreTests -only-testing:BroScannerTests/DocumentMigrationAndImportTests`
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`; `DocumentFileStoreTests` included in `22/22` unit tests on `v0.1.1`, `2026-12-22`)
- **Target:** `100%` pass across v1/v2 `library.json` decoding, corrupt-snapshot quarantine, staged rollback, export rename-on-disk, missing-file flagging/re-export, and off-main-thread storage summary updates (preserving these guarantees if virtual folders later add physical Files.app mirroring).
- **Non-regression bar:** Corrupted `library.json` is never silently replaced with an empty library; folder watchers never scale linearly with document count (`<= 3` FDs); `FileManager.enumerator` and image/PDF encoding never run synchronously on `@MainActor`.
- **Status:** active

#### SG-storage-and-export-02. Unified format export and clutter-free batch ZIP packaging
- **Outcome:** Single-document conversions and multi-folder/document batch exports (individual files or folder-structured `.zip`) share one format pipeline, resolve filename/folder collisions deterministically, and clean up temporary staging after sharing.
- **Measured by:** `./scripts/check.sh -only-testing:BroScannerTests/BatchExportTests`
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`)
- **Target:** `100%` pass across `Original`/`PDF`/`JPEG` global + per-document overrides, filename/folder deduplication, pure-Swift `ZipArchiveWriter` CRC-32/DEFLATE/STORE integrity, and temp-directory cleanup tests in Debug & Release.
- **Non-regression bar:** Batch exports never pollute per-document saved `Exports/` records; `ZipArchiveWriter` stays zero-dependency (`Compression` + `zlib`); temporary staging directories are cleaned up after export/cancel.
- **Status:** active

### Subsystem: library-ui-and-navigation
Covers `LibraryCollectionView` (`UICollectionView` + `UIHostingConfiguration`), virtual folders, multi-select, drag flocking, `DocumentLibraryQuery`, `ThumbnailCache`, and Dark/Light Indigo theming.

#### SG-library-ui-and-navigation-01. Reliable folder organization, sectioned search, and drag flocking
- **Outcome:** Virtual folders, List/Grid toggling, unified folder+document multi-select, two-finger drag flocking with ungroup banner, and sectioned Search stay consistent and free of orphaned references or gesture conflicts.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroScannerTests/DocumentFolderTests -only-testing:BroScannerTests/DocumentLibraryQueryTests`
  2. `./scripts/check.sh -only-testing:BroScannerUITests` (Debug & Release on `iPhone 18 Pro`)
- **Current baseline:** `unmeasured` on `v0.1.3` (`e3fcd8f`; `DocumentFolderTests`, `DocumentLibraryQueryTests`, and `5/5` UI tests green on `v0.1.1`, `2026-12-22`)
- **Target:** `100%` unit and sequential UI test pass in Debug & Release covering folder lifecycle, ungroup/delete confirmation, duplicate/cyclic ID sanitization, and sectioned search across folders and root documents.
- **Non-regression bar:** Orphaned or cyclic `folderID`/`parentID` values are sanitized on load; deleting a non-empty folder always prompts between ungrouping and deleting documents; `BRO_SCANNER_TEST_STORE` keeps UI tests isolated from live library storage.
- **Status:** active

#### SG-library-ui-and-navigation-02. Dark/Light visual integrity and large-library smoothness
- **Outcome:** List/Grid thumbnails stay crisp and bounded in memory without overflow or clipping across Dark and Light modes, and UI primitives progressively align with the Bro Apps visual system.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroScannerUITests`
  2. Named human/device check: Dark & Light Release visual audit of modified screens + large multi-document library scroll/drag/search responsiveness check
- **Current baseline:** Large-library responsiveness check `unmeasured`; Dark/Light Release screenshots captured on `v0.1.3` (`2026-12-22`, `docs/screenshots/`)
- **Target:** Zero thumbnail overflow, label truncation, or gesture lag in Dark & Light audits, and recorded smooth responsiveness on a large multi-document library.
- **Non-regression bar:** Thumbnail decoding always uses bounded `NSCache`; prototype sample-scan controls stay gated behind `#if DEBUG`; List/Grid thumbnails never clip or distort outside their frame.
- **Status:** active

## Explicit non-goals

### NG-01. Cloud sync, hosted backends, and multi-user collaboration
- **Why not now:** `bro-scanner` is intentionally a single-user, local-first utility; building a sync engine, backend server, or multi-user permission model adds major complexity, hosting overhead, and privacy exposure for zero current benefit.
- **Revisit when:** The owner needs real-time sync across multiple personal devices or explicitly decides to turn `bro-scanner` into a shared/multi-user product.
- **Status:** active

### NG-02. Paid Apple Developer entitlements and App Store distribution
- **Why not now:** The app is tested and installed via free developer certificates and unsigned sideload IPAs with no plan to buy a paid Apple Developer membership; capabilities requiring paid entitlements (CloudKit, iCloud Drive containers, Push Notifications, App Store review workflows) break sideloaded builds.
- **Revisit when:** The owner explicitly adopts a paid Apple Developer account and authorizes entitlement-gated capabilities.
- **Status:** active
