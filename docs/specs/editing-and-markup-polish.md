# editing-and-markup-polish

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T03-editing-and-markup-polish.md` (`R06`, `R07`, `R08`, `R15`).

## Goal
Move native QuickLook Markup into `DocumentEditorView`, compose Markup cleanly with non-destructive Rotate/Crop/Filter edits while preserving `originalRelativePath` for Reset, simplify Document Detail's preview action bar to `Edit` | `Add`, and handle missing source pages gracefully in `DocumentEditorView`.

## Acceptance criteria
- [ ] Document Detail preview action bar has 2 uniform buttons (`Edit` | `Add`), and tapping the preview image opens read-only QuickLook preview with a top-left `Done` button and disabled swipe-down.
- [ ] `DocumentEditorView` includes a **Markup** button that launches native QuickLook Markup on the active page (with `Done` button and disabled swipe-down) and updates the editor draft preview immediately.
- [ ] Annotating via Markup and then rotating, cropping, or filtering in `DocumentEditorView` preserves the markup; saving persists `markupRelativePath` and rendered output while keeping `originalRelativePath` untouched.
- [ ] Tapping **Reset** and saving removes both `markupRelativePath` and `edited-*` files and restores `originalRelativePath`.
- [ ] Canceling `DocumentEditorView` after Markup leaves the saved document unchanged on disk.
- [ ] Legacy `library.json` snapshots without `markupRelativePath` decode cleanly with `markupRelativePath == nil`.
- [ ] Opening `DocumentEditorView` when a source page file is missing on disk displays a clear missing-file placeholder instead of an infinite loading spinner.
- [ ] `./scripts/check.sh` and Release `iphoneos` build pass with zero compiler warnings.

## Scope-out
- Custom drawing/signature engine (native QuickLook Markup is used).
- Expanded unit/UI test suites (`T04`, `T05`).
