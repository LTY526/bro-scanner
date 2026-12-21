# async-processing-and-storage-hardening

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T02-async-processing-and-storage-hardening.md` (`R04`, `R05`, `R08`, `R09`, `R10`, `R15`).

## Goal
Move image processing, PDF rendering, and disk enumeration off `@MainActor`, cache thumbnails in memory, bound directory-watcher file descriptors to a constant count, harden storage against partial writes and corrupted metadata, and rename existing available export files when a document is renamed.

## Acceptance criteria
- [ ] `addDocument`, `importPickedFiles`, `appendPages`, `savePageEdits`, `saveNativeMarkupEdit`, `convert`, and `updateMetadata` execute heavy file I/O and image/PDF encoding off `@MainActor`.
- [ ] `DocumentLibraryStore.storageSummary` is cached and refreshed asynchronously instead of walking disk synchronously inside SwiftUI `body`.
- [ ] `DocumentThumbnailView` uses a bounded `NSCache` keyed by path + revision so repeated renders and List/Grid switches serve cached thumbnails immediately without flicker.
- [ ] Folder watching opens at most 3 descriptors (`Scans/` + active document's `Pages/` and `Exports/`) regardless of library size, while foreground/onAppear/pull-to-refresh checks keep the full library synced.
- [ ] An unreadable/corrupted `library.json` is quarantined to `library.corrupted-<timestamp>.json` and surfaced via `loadRecoveryMessage` rather than silently overwritten.
- [ ] Failed multi-page document creation or conversion cleans up partial files without disturbing existing valid artifacts of other quality tiers.
- [ ] Renaming a document renames existing available files in `Exports/` on disk to match the new title and updates `StoredFileRef` entries while keeping `folderRelativePath` stable and leaving missing records untouched.
- [ ] `./scripts/check.sh` and Release `iphoneos` build pass with zero compiler warnings.

## Scope-out
- QuickLook Markup + Edit composition and Document Detail button layout (`T03`).
- Full unit/UI test suite expansion (`T04`, `T05`).
