# 0002: Off-Main-Thread Processing, Thumbnail Cache & Scalable Disk Sync

## Decision
Keep `bro-scanner` as a single layered iOS app target (`src/App/...`, per `D02`), offload all `DocumentFileStore` / `DocumentImageProcessor` image encoding, PDF rendering, and disk-usage enumeration off `@MainActor`, cache `DocumentStorageSummary` asynchronously, add a bounded `NSCache` for `DocumentThumbnailView`, bound live folder watching to `Scans/` plus the currently opened document (<= 3 file descriptors), quarantine corrupted `library.json` snapshots instead of overwriting them, and rename existing available export files inside `Exports/` on disk when a document's title changes (per `D03`).

## Why
The prototype ran heavy image/PDF encoding and `FileManager.enumerator` walks synchronously on `@MainActor` (including inside SwiftUI `body`), re-decoded thumbnails without caching on every List/Grid switch, capped `DispatchSourceFileSystemObject` watchers at 48 descriptors (dropping live updates beyond ~15 documents), and left stale filenames in `Exports/` after renaming a scan.

## Alternatives considered
- **Split into a local Swift Package (`Package.swift`)** — rejected per `D02` because the codebase is small and tightly integrated with UIKit/CoreImage/PDFKit/VisionKit.
- **Keep old export filenames on disk after renaming a document** — rejected per `D03` because shared PDFs/JPEGs should match the renamed document title.

## Consequences
- `DocumentLibraryStore` heavy mutations become `async throws`, keeping loading spinners and UI transitions smooth on multi-page scans/imports.
- `storageSummary` updates asynchronously after mutations and disk refreshes rather than blocking SwiftUI `body`.
- Renaming a document updates available files in `Exports/` while keeping `folderRelativePath` stable and leaving missing file records untouched.
