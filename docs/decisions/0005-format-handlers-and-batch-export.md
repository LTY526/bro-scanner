# 0005: Unified Format Handlers, Lossless PDF Import & Batch Export

## Decision
Introduce a protocol-based format codec layer (`DocumentFormatHandler` + `DocumentFormatRegistry`), a unified `DocumentImportPipeline`, and a temporary-staging `BatchExportEngine` backed by a zero-dependency pure-Swift PKZIP writer (`ZipArchiveWriter`). Split `DocumentFileStore` into core storage (`DocumentFileStore.swift`) and document lifecycle operations (`DocumentFileStore+Operations.swift`).

## Why
1. **Exact PDF preservation**: Previously, importing a PDF rasterized its pages to JPEG and defaulted to `.jpeg`, so converting back to PDF produced a rasterized image-PDF without selectable text or vector fidelity. Storing `Pages/source.pdf` alongside rendered preview pages lets unmodified PDFs stay byte-for-byte identical across import, QuickLook preview, rename, restore, and export.
2. **Eliminating format duplication**: Single-document `convert`, `BatchExportEngine`, and file/photo import flows previously duplicated `switch format` branches, `loadPageImages(for:)`, and `PhotosPickerItem` loading loops.
3. **Batch exports without library clutter**: Users selecting multiple folders and documents need to export in one go (either individual files or a folder-structured ZIP archive) with global defaults (`Original` / `PDF` / `JPEG` and `High` / `Standard` / `Compact`) plus per-document overrides, without polluting each document's saved `Exports/` folder.

## Key Abstractions
- `DocumentFormatHandler` (`PDFDocumentHandler`, `JPEGDocumentHandler`) and `DocumentFormatRegistry`: single source of truth for format detection, validation, and export payload generation.
- `DocumentImportPipeline`: classifies picked files strictly (rejecting unsupported/corrupt types), losslessly merges multi-PDF/mixed imports via `PDFDocument`, and shares async `PhotosPickerItem` loading across `HomeView` and `DocumentDetailView`.
- `DocumentFileStore.resolveExportPayloads(for:format:quality:reuseExisting:)`: shared export path used by both persistent `convert` and temporary `BatchExportEngine.execute`.
- `BatchExportEngine` + `ZipArchiveWriter`: expands selected folders and documents, deduplicates colliding filenames and folder/root collisions, writes UTF-8 PKZIP archives (STORE for JPEGs, raw RFC 1951 DEFLATE for PDFs via `Compression` + `zlib` CRC-32), and cleans up temporary staging directories after sharing completes.

## Consequences
- Adding future formats (e.g., PNG, HEIC, TIFF) requires implementing and registering a single `DocumentFormatHandler` rather than editing switches across multiple layers.
- Legacy `library.json` snapshots without `sourcePDFRelativePath` or `sourcePDFPageIDs` decode cleanly with `nil`.
- Unified selection mode supports selecting both folders and documents (disabling Move when any folder is selected, and confirming folder-document ungrouping or deletion on Delete).
