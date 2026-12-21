import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import BroScanner

@Suite("Legacy Migration, Corruption Recovery & Imports")
struct DocumentMigrationAndImportTests {
    private func makeIsolatedStore() -> (store: DocumentFileStore, tempDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "bro-scanner-mig-\(UUID().uuidString)", directoryHint: .isDirectory)
        let meta = dir.appending(path: "library.json")
        return (DocumentFileStore(rootDirectory: dir, metadataFileURL: meta, isIsolated: true), dir)
    }

    private func makePNGData(width: Int = 200, height: Int = 150) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.pngData())
    }

    @Test("Legacy library.json decodes balanced as standard, drops png/heic, and defaults markupRelativePath to nil")
    func legacySnapshotMigration() throws {
        let docID = UUID()
        let pageID = UUID()
        let jpegArtID = UUID()
        let pngArtID = UUID()
        let heicArtID = UUID()

        let legacyJSON = """
        {
          "version": 1,
          "documents": [
            {
              "id": "\(docID.uuidString)",
              "folderRelativePath": "Scans/2026/12/20261221-legacy",
              "title": "Legacy Scan",
              "notes": "From v0.1",
              "createdAt": "2026-12-21T10:00:00Z",
              "updatedAt": "2026-12-21T10:00:00Z",
              "revision": 1,
              "pages": [
                {
                  "id": "\(pageID.uuidString)",
                  "originalRelativePath": "Scans/2026/12/20261221-legacy/Pages/page-001.jpg",
                  "renderedRelativePath": "Scans/2026/12/20261221-legacy/Pages/page-001.jpg",
                  "edit": { "rotationSteps": 0, "filter": "original" },
                  "byteSize": 1024,
                  "pixelWidth": 200,
                  "pixelHeight": 300
                }
              ],
              "conversions": [
                {
                  "id": "\(jpegArtID.uuidString)",
                  "format": "jpeg",
                  "quality": "balanced",
                  "files": [{ "id": "\(UUID().uuidString)", "relativePath": "Scans/2026/12/20261221-legacy/Exports/a.jpg", "fileName": "a.jpg", "byteSize": 500 }],
                  "createdAt": "2026-12-21T10:00:00Z",
                  "sourceRevision": 1
                },
                {
                  "id": "\(pngArtID.uuidString)",
                  "format": "png",
                  "quality": "high",
                  "files": [],
                  "createdAt": "2026-12-21T10:00:00Z",
                  "sourceRevision": 1
                },
                {
                  "id": "\(heicArtID.uuidString)",
                  "format": "heic",
                  "quality": "compact",
                  "files": [],
                  "createdAt": "2026-12-21T10:00:00Z",
                  "sourceRevision": 1
                }
              ]
            }
          ]
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(DocumentLibrarySnapshot.self, from: Data(legacyJSON.utf8))
        let doc = try #require(snapshot.documents.first)

        #expect(doc.pages.first?.markupRelativePath == nil)
        #expect(doc.conversions.count == 1)
        #expect(doc.conversions.first?.format == .jpeg)
        #expect(doc.conversions.first?.quality == .standard)
    }

    @Test("Corrupted library.json is quarantined to a timestamped backup and surfaced via recovery warning")
    @MainActor
    func corruptedSnapshotQuarantine() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data("{ invalid json".utf8).write(to: store.metadataFileURL)

        let library = DocumentLibraryStore(fileStore: store)
        #expect(library.documents.isEmpty)
        #expect(library.loadRecoveryMessage != nil)
        #expect(!FileManager.default.fileExists(atPath: store.metadataFileURL.path))

        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        #expect(files.contains { $0.hasPrefix("library.corrupted-") && $0.hasSuffix(".json") })
    }

    @Test("Imported PNG image and multi-page PDF normalize to JPEG source pages and Standard JPEG default")
    @MainActor
    func importPickedFilesNormalization() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let pngData = try makePNGData()
        let pickedImage = PickedDocumentFile(data: pngData, fileName: "receipt-photo.png", contentType: .png)
        let imageDoc = try await library.importPickedFiles([pickedImage])

        #expect(imageDoc.title == "receipt-photo")
        #expect(imageDoc.pages.count == 1)
        #expect(imageDoc.pages[0].originalRelativePath.hasSuffix(".jpg"))
        let defaultArtifact = try #require(imageDoc.conversion(for: .jpeg, quality: .standard))
        #expect(defaultArtifact.files[0].fileName.hasSuffix(".jpg"))

        let pageImages = [try #require(UIImage(data: pngData)), try #require(UIImage(data: pngData))]
        let pdfData = try DocumentImageProcessor.renderPDF(images: pageImages, quality: .standard)
        let pickedPDF = PickedDocumentFile(data: pdfData, fileName: "contract.pdf", contentType: .pdf)
        let pdfDoc = try await library.importPickedFiles([pickedPDF])

        #expect(pdfDoc.title == "contract")
        #expect(pdfDoc.pages.count == 2)
        for page in pdfDoc.pages {
            #expect(page.originalRelativePath.hasSuffix(".jpg"))
        }

        let bogus = PickedDocumentFile(data: Data("not an image".utf8), fileName: "notes.txt", contentType: .plainText)
        await #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try await library.importPickedFiles([bogus])
        }
    }
}
