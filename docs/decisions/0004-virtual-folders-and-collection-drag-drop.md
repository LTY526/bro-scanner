# 0004: Virtual Document Folders, Dedicated Search Results & Hybrid Collection Drag Flocking

## Decision
Add virtual document folders (`DocumentFolder` + optional `ScannedDocument.folderID`) to `library.json` (`DocumentLibrarySnapshot` v2, backward-compatible with v1), keep on-disk scan bundles under `Documents/Scans/YYYY/MM/...`, replace the Documents page scroll list/grid with a `UICollectionView` + `UIHostingConfiguration` hybrid (`LibraryCollectionView`) to support native iOS multi-item drag flocking (`itemsForAddingToSession`) and Files.app-style drop-onto-folder targeting, add explicit Multi-Select mode (batch move & delete), and render a dedicated sectioned List/Grid search-results mode when a search query is active.

## Why
- Keeping folder membership in `library.json` makes folder creation, renaming, moving, and ungrouping instant atomic metadata saves with zero disk moves, no relative-path rewrites, no watcher churn, and clean backward compatibility.
- Reserving `DocumentFolder.parentID: UUID?` in the model keeps single-level folders simple in the UI while leaving a clean upgrade path to nested folders later.
- Pure SwiftUI `.draggable()` cannot perform iOS's native mid-drag two-finger flocking (`itemsForAddingToSession` stacked badge). Wrapping `UICollectionView` with `UIHostingConfiguration` preserves our SwiftUI `RegistryTheme` rows/cards while unlocking native drag flocking, drop highlighting, and gesture arbitration with long-press context menus.
- Separating active search into a dedicated sectioned layout (hiding the hero summary card, showing `Folders` and `Documents` sections with location badges, respecting the List/Grid toggle, and disabling drag-and-drop) avoids cluttered browse/search overlap.

## Alternatives considered
- **Physical folders in `Documents/Scans/<Folder>/...`** — rejected for now to avoid multi-file directory moves, collision handling, rollback paths, and `Exports/`/`Pages/` relative path rewrites.
- **Pure SwiftUI `.draggable` / `.dropDestination`** — rejected because it cannot replicate the iOS Home Screen / Files.app two-finger drag flocking gesture.
- **Auto-creating folders when dropping a document onto another document** — rejected in favor of Files.app-style explicit folder targets to prevent accidental folder creation while dragging.

## Consequences
- Existing v1 `library.json` files decode cleanly with `folders = []` and `folderID = nil`; orphaned `folderID`s are sanitized on load.
- Deleting a non-empty folder prompts the user to choose between ungrouping documents back to root or deleting the folder and its documents from disk.
- New scans and imports triggered from inside a folder are filed directly into that folder.
