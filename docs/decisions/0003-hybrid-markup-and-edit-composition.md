# 0003: Hybrid Editing Composition & Markup Inside Editor

## Decision
Simplify Document Detail's preview action bar to 2 buttons (`Edit` | `Add`), keep tapping the Document Detail preview as a clean read-only QuickLook preview (with explicit `Done` button and disabled swipe-down), and move native QuickLook **Markup** inside `DocumentEditorView` alongside Rotate, Crop, Filters, Pages, and Reset (per `D04`). Add an optional `markupRelativePath: String?` on `ScannedPage` so Markup and non-destructive transforms compose cleanly while `originalRelativePath` remains untouched for Reset.

## Why
Keeping a separate `Markup` button on Document Detail split editing across two places, and saving QuickLook Markup directly to `edited-<id>.jpg` caused subsequent Rotate/Crop/Filter edits to overwrite and silently discard the markup. Additionally, `DocumentEditorView` showed an infinite loading spinner when a source page file was missing on disk.

## Alternatives considered
- **Keep 3 buttons (`Edit` | `Markup` | `Add`) on Document Detail** — rejected per `D04`.
- **Replace `originalRelativePath` on Markup save** — rejected because Reset must always restore the untouched original capture/photo.

## Consequences
- All page modifications (Rotate, Crop, Filter, Markup, Reorder, Delete, Reset) happen in one unified `DocumentEditorView` with Cancel/Save semantics.
- Existing `library.json` snapshots without `markupRelativePath` decode cleanly with `markupRelativePath == nil`.
- Missing source pages render an explicit error state in `DocumentEditorView`.
