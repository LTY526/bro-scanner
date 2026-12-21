# bro-scanner

Local-first iOS document scanner, non-destructive editor, and JPEG/PDF exporter built with SwiftUI, VisionKit, PDFKit, and QuickLook.

## Features

- **Document Capture:** Apple VisionKit scanner (`VNDocumentCameraViewController`), camera photo, Photos library (converts HEIC/images to JPEG), and Files import (images + multi-page PDFs).
- **Documents Library:** Indigo light/dark/system theme, compact library summary, List (square center-cropped thumbnails) and Grid (uniform 1:1 tiles) views, Sort (Date/Name, Asc/Desc), and collapsible top-right Search.
- **Per-Quality Exports:** Independent **High**, **Standard**, and **Compact** files for both **JPEG** and **PDF**, exported via the native iOS Share Sheet.
- **Hybrid Non-Destructive Editing:** Retains original captured/imported pages untouched; combines rotate, crop, document filters (`Original`, `Enhanced`, `Grayscale`, `B&W Doc`), page reorder/delete, Reset, and native iOS QuickLook Markup.
- **Automatic Files Sync:** Scans and exports live in `On My iPhone › bro-scanner › Scans/`, tracked separately in `Application Support/bro-scanner/library.json` so externally deleted files are automatically detected and restorable.

## Project Structure

```text
project.yml                  XcodeGen spec (iOS 26.0, Swift 6.0)
scripts/check.sh             Runs BroScannerTests (and UI tests) on an iOS 26+ simulator
docs/decisions/              Architecture Decision Records (ADRs)
docs/specs/                  Reviewed feature specifications
src/App/
  Layout/                    AppShell (Documents & Settings tabs)
  Models/                    ScannedDocument, DocumentLibraryStore
  Storage/                   DocumentFileStore, DocumentImageProcessor
  Capture/                   VisionKit scanner, Camera, Files importer, QuickLook, Share sheet
  Pages/                     Home (Documents), Detail, Editor, Settings
  Shared/                    Indigo theme, thumbnails, appearance store, editorial components
tests/
  BroScannerTests/           Swift Testing unit test suite
```

## Development

Regenerate the Xcode project after changing `project.yml` or adding/removing files:

```bash
xcodegen generate
```

Run tests on an iOS 26+ simulator:

```bash
./scripts/check.sh
```
