# Design principles

Last reviewed: 2026-12-31

## Conflict priority

When two principles pull in opposite directions, resolve in this order:
1. Source fidelity and storage safety (`DP-01`, `DP-02`)
2. Sideload-ready local-first ownership (`DP-03`)
3. Responsive off-main-thread UX and bounded resources (`DP-04`)
4. Native Apple foundation and Bro Apps alignment (`DP-05`)

If two principles in the same tier conflict, or a proposed change requires breaking a principle outside its escape hatch, stop and escalate to the user as an explicit decision.

## Principles

### DP-01. Preserve original document fidelity over disk compactness or simpler overwrites
- **Tradeoff:** Prefer non-destructive source retention—keeping untouched original captures, byte-exact imported PDFs (`Pages/source.pdf`), and composable Markup layers (`markupRelativePath`)—over flattening edits in place or rasterizing imports to save disk space.
- **Why:** Once a scan or vector PDF is flattened or rasterized, selectable text, vector sharpness, and clean `Reset` recovery are permanently lost. On-device storage is far cheaper than re-scanning or re-acquiring lost originals.
- **Except when:** The user explicitly exports a lower-quality derivative (`Standard` / `Compact` JPEG or PDF), edits pages of an imported PDF (producing an edited export while preserving original source bytes for `Reset`), or invokes a future explicit user-triggered compact/flatten action.
- **Anti-example:** Rasterizing imported PDFs to JPEG on import and discarding `source.pdf`, overwriting `originalRelativePath` when saving QuickLook Markup, or writing temporary batch-export files into a document's persistent `Exports/` directory.
- **Status:** active

### DP-02. Protect live library integrity and disk-sync resilience over storage simplicity
- **Tradeoff:** Prefer atomic metadata saves, backward-compatible `library.json` decoding, corrupt-metadata quarantine, staged rollback on partial writes, and graceful missing-file recovery over simple direct writes or breaking schema resets.
- **Why:** `bro-scanner` exposes scans and exports directly in `Files › On My iPhone › bro-scanner › Scans/`, where external edits or deletions happen outside the app, and maintains no cloud server to recover lost metadata. Any future physical Files.app folder mirroring must uphold these same atomic rollback and sync guarantees.
- **Except when:** The data is strictly ephemeral temporary export staging (cleaned up after sharing), regenerable thumbnail caches, or isolated test storage under `BRO_SCANNER_TEST_STORE`.
- **Anti-example:** Silently overwriting a corrupted `library.json` with an empty library instead of quarantining it, dropping v1 `library.json` decode support when adding new fields, leaving partial files on disk after a failed import/rename, or hanging on an infinite loading spinner when a source page was deleted in Files.
- **Status:** active

### DP-03. Keep core flows local, offline, and sideload-ready by default over cloud or paid entitlements
- **Tradeoff:** Prefer 100% offline, zero-entitlement local execution and clean unsigned sideload packaging over cloud sync, hosted backends, or paid Apple Developer entitlements.
- **Why:** `bro-scanner` is a single-user personal utility distributed via free-cert sideload (with separate Debug/Release bundle IDs for safe side-by-side testing), where paid entitlements (CloudKit, iCloud Drive containers, push) break sideloaded builds and unasked-for network traffic violates its private-by-design intent.
- **Except when:** The user explicitly adopts a paid Apple Developer account for a specific capability, or explicitly approves an opt-in, off-by-default external integration.
- **Anti-example:** Requiring CloudKit or iCloud Drive entitlements for library storage or backup, making outbound network requests during scan/import/export, or exposing prototype sample-scan controls outside `#if DEBUG`.
- **Status:** active

### DP-04. Keep heavy media I/O off the main thread and system resources bounded over synchronous simplicity
- **Tradeoff:** Prefer async off-main-thread image/PDF encoding and disk enumeration, bounded thumbnail caches, and constant file-descriptor folder watching over simpler synchronous main-actor implementations.
- **Why:** Multi-page scans, PDF merges, ZIP batch exports, and growing `Scans/` trees quickly stall SwiftUI scrolling, spike memory, or exhaust iOS file descriptors if executed synchronously or without bounds.
- **Except when:** A tiny metadata-only calculation or pure in-memory query (`DocumentLibraryQuery`) executes in sub-millisecond time without touching disk or decoding full-resolution bitmaps.
- **Anti-example:** Running `FileManager.enumerator`, JPEG/PDF encoding, or ZIP compression on `@MainActor` (or inside SwiftUI `body`), caching full-resolution page images unboundedly instead of using a bounded `NSCache`, or opening one `DispatchSourceFileSystemObject` watcher per document instead of bounding watchers (`<= 3` FDs).
- **Status:** active

### DP-05. Build on native Apple frameworks and Bro Apps-aligned primitives over third-party dependencies or ad-hoc forks
- **Tradeoff:** Prefer Apple's native iOS 26 frameworks (`SwiftUI`, `VisionKit`, `PDFKit`, `QuickLook`, `Compression`, `zlib`)—bridging UIKit where SwiftUI lacks native fidelity and converging on shared Bro Apps design primitives and unified format registries—over third-party runtime dependencies or scattered screen/format forks.
- **Why:** System frameworks keep sideloaded builds lean and resilient, targeted UIKit bridges (`UICollectionView` + `UIHostingConfiguration`) unlock native gestures like two-finger drag flocking, unified registries (`DocumentFormatHandler` / `DocumentFormatRegistry`) eliminate format duplication, and aligning UI primitives with `bro-finance` (and `bro-watch-ios`) builds cross-app visual consistency.
- **Except when:** Native Apple APIs lack a required capability entirely (justifying a vetted minimal dependency), or stock iOS controls are too oversized or rigid for dense workflows (justifying a reusable shared Bro Apps primitive rather than a one-off fork).
- **Anti-example:** Pulling in a third-party SPM library for ZIP archiving or PDF merging when `Compression`/`zlib`/`PDFKit` already covers it, duplicating `switch format` branches across import/convert/batch-export instead of implementing `DocumentFormatHandler`, inventing screen-specific card/surface styles that diverge further from the Bro Apps visual system, or enabling `.tabBarMinimizeBehavior(.onScrollDown)` on a `TabView` hosting a bottom-right floating `+` FAB (iOS 26 exposes no public collapse animation progress, causing hardware `hitTest` lag and desync).
- **Status:** active
