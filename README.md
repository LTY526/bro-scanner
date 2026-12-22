<h1 align="center">
  <br>
  <a href="https://github.com/LTY526/bro-scanner">
    <img src="src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-scanner.png" alt="bro-scanner" width="180">
  </a>
  <br>
  bro-scanner
  <br>
</h1>

<h4 align="center">A local-first document scanner, non-destructive editor, and JPEG/PDF exporter for iPhone, built natively with <a href="https://developer.apple.com/xcode/swiftui/" target="_blank">SwiftUI</a> & <a href="https://developer.apple.com/documentation/visionkit" target="_blank">VisionKit</a>.</h4>

<p align="center">
  <a href="#key-features">Key Features</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#download">Download</a> •
  <a href="#documentation">Documentation</a> •
  <a href="#how-to-contribute">Contributing</a> •
  <a href="#credits">Credits</a>
</p>

<div align="center">

  [![GitHub Release](https://img.shields.io/badge/SideStore-Bro%20Apps%20Repo-4338CA?logo=apple&logoColor=white)](https://github.com/LTY526/bro-apps-repo)
  [![Platform](https://img.shields.io/badge/iOS-26%2B-007AFF?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
  [![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
  [![Local-First](https://img.shields.io/badge/Storage-100%25%20Local--First-4338CA)](docs/decisions/0002-async-storage-and-watcher-architecture.md)

</div>

## Key Features

* **Native iPhone document scanning & lossless imports** – Built on Apple's VisionKit (`VNDocumentCameraViewController`) with auto edge detection, perspective correction, multi-page capture, camera photo, Photos library import (converts images to JPEG), and Files import that keeps imported **PDFs** intact (exact bytes, selectable text, vector clarity) and **images** as JPEG while rejecting unsupported files
* **Clean Documents library with folders & drag-and-drop** – Indigo editorial theme with System / Light / Dark modes, compact storage summary, virtual folders with 2×2 cover-page previews, List and uniform 1:1 Grid views, unified multi-select across folders and documents, native iOS two-finger drag flocking into folders (and floating ungroup banner inside folders), Sort (Date or Name, Asc/Desc), and dedicated sectioned List/Grid Search across all folders
* **Batch export (Individual Files or ZIP Archive)** – Select multiple folders and documents to export in one go with global defaults (**Original** / **PDF** / **JPEG** and **High** / **Standard** / **Compact**), one-tap per-document format/quality overrides, and delivery as individual files or a folder-organized `.zip` archive without cluttering each document's saved formats
* **Independent per-quality JPEG & PDF exports** – Generate and keep separate **High**, **Standard** (default), and **Compact** files for both **JPEG** and **PDF**, preview with QuickLook, and export one or multiple formats via the native iOS Share Sheet
* **Hybrid non-destructive editing** – Original captured/imported pages stay untouched on disk; combine 90° rotation, interactive crop, document filters (`Original`, `Enhanced`, `Grayscale`, `B&W Doc`), page reorder/delete, native iOS **QuickLook Markup** (annotations, highlights, signatures) inside **Edit**, and one-tap **Reset**
* **Files-visible storage with automatic sync** – All scans and exports live in `Files › On My iPhone › bro-scanner › Scans/` while metadata is tracked separately in `Application Support/bro-scanner/library.json`; externally deleted files are automatically flagged and restorable with one tap
* **Responsive & resilient architecture** – Unified format handler & import/export pipelines, off-main-thread encoding, bounded thumbnail caching, constant-descriptor folder watching, staged rollback on partial writes, automatic export filename updates on rename, and corrupted-metadata quarantine

## Screenshots

<details open>
  <summary>Dark Mode</summary>
  <br>
  <table>
    <tr>
      <td align="center"><img src="docs/screenshots/dark-documents-list.png" alt="Documents List (Dark)" width="220"><br><sub>Documents (List)</sub></td>
      <td align="center"><img src="docs/screenshots/dark-documents-grid.png" alt="Documents Grid (Dark)" width="220"><br><sub>Documents (Grid)</sub></td>
      <td align="center"><img src="docs/screenshots/dark-document-detail.png" alt="Document Detail (Dark)" width="220"><br><sub>Document Detail</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="docs/screenshots/dark-batch-export.png" alt="Batch Export (Dark)" width="220"><br><sub>Batch Export &amp; ZIP</sub></td>
      <td align="center"><img src="docs/screenshots/dark-editor.png" alt="Document Editor (Dark)" width="220"><br><sub>Editor &amp; Markup</sub></td>
      <td align="center"><img src="docs/screenshots/dark-settings.png" alt="Settings (Dark)" width="220"><br><sub>Settings</sub></td>
    </tr>
  </table>
</details>

<details>
  <summary>Light Mode</summary>
  <br>
  <table>
    <tr>
      <td align="center"><img src="docs/screenshots/light-documents-list.png" alt="Documents List (Light)" width="220"><br><sub>Documents (List)</sub></td>
      <td align="center"><img src="docs/screenshots/light-documents-grid.png" alt="Documents Grid (Light)" width="220"><br><sub>Documents (Grid)</sub></td>
      <td align="center"><img src="docs/screenshots/light-document-detail.png" alt="Document Detail (Light)" width="220"><br><sub>Document Detail</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="docs/screenshots/light-batch-export.png" alt="Batch Export (Light)" width="220"><br><sub>Batch Export &amp; ZIP</sub></td>
      <td align="center"><img src="docs/screenshots/light-editor.png" alt="Document Editor (Light)" width="220"><br><sub>Editor &amp; Markup</sub></td>
      <td align="center"><img src="docs/screenshots/light-settings.png" alt="Settings (Light)" width="220"><br><sub>Settings</sub></td>
    </tr>
  </table>
</details>

## Download

### SideStore / AltStore (Recommended)

Add the **Bro Apps** source URL in **SideStore → Sources → `+`** (or **AltStore → Browse → Sources → `+`**):

```text
https://raw.githubusercontent.com/LTY526/bro-apps-repo/main/source.json
```

### Build from Source

Regenerate the project if needed (`xcodegen generate`), open `bro-scanner.xcodeproj` in Xcode (Swift 6.0+ / iOS 26 SDK+), select your development team under **Signing & Capabilities**, and press **Run**.

To build an unsigned Release `.ipa` locally:

```bash
./scripts/build-ipa.sh
```

> [!NOTE]
> bro-scanner is 100% local-first with no cloud sync or backend server. Your scans and converted JPEG/PDF exports live directly in `Files › On My iPhone › bro-scanner › Scans/`.

## Documentation

| Document | Description |
| --- | --- |
| [ADR 0001 — Repo & Workflow Bootstrap](docs/decisions/0001-repo-and-workflow-bootstrap.md) | Repository layout, `scripts/check.sh`, and Debug-only sample data gating |
| [ADR 0002 — Async Storage & Disk Sync](docs/decisions/0002-async-storage-and-watcher-architecture.md) | Off-main-thread encoding, thumbnail caching, constant-FD watching, and rename-on-disk |
| [ADR 0003 — Hybrid Editing & Markup](docs/decisions/0003-hybrid-markup-and-edit-composition.md) | Non-destructive original retention, QuickLook Markup inside Edit, and transform composition |
| [ADR 0004 — Virtual Folders & Drag Flocking](docs/decisions/0004-virtual-folders-and-collection-drag-drop.md) | Virtual folders in `library.json`, `UICollectionView` + `UIHostingConfiguration` drag flocking, and sectioned search |
| [ADR 0005 — Format Handlers & Batch Export](docs/decisions/0005-format-handlers-and-batch-export.md) | Unified `DocumentFormatHandler` / `DocumentFormatRegistry`, lossless PDF import, and folder-aware ZIP batch export |
| [Feature Specs](docs/specs/) | Reviewed acceptance specs for every engineered milestone |

## How to Contribute

Interested in contributing? Here are a couple of ways you can help:

### 🐛 Reporting Bugs
- Check existing issues before opening a new one.
- Include your iOS version, app version, and clear reproduction steps.

### 🚀 Submitting Pull Requests
- Keep pull requests focused on a single feature or fix.
- Run `./scripts/check.sh` to verify both `BroScannerTests` and `BroScannerUITests` pass before opening a PR.

## Credits

bro-scanner is built with:
- [SwiftUI](https://developer.apple.com/xcode/swiftui/), [VisionKit](https://developer.apple.com/documentation/visionkit), [PDFKit](https://developer.apple.com/documentation/pdfkit), & [QuickLook](https://developer.apple.com/documentation/quicklook)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
