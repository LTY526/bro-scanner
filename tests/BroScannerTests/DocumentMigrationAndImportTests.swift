import Foundation
import PDFKit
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

    private func makeVectorTextPDFData(pageTexts: [String]) throws -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { context in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24),
                .foregroundColor: UIColor.black
            ]
            for text in pageTexts {
                context.beginPage()
                NSString(string: text).draw(at: CGPoint(x: 48, y: 72), withAttributes: attrs)
            }
        }
        #expect(!data.isEmpty)
        return data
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
        #expect(doc.sourcePDFRelativePath == nil)
        #expect(doc.sourcePDFPageIDs == nil)
        #expect(!doc.hasUnmodifiedSourcePDF)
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

    @Test("Imported images stay JPEG, imported PDFs stay exact PDF, and unsupported files are rejected")
    @MainActor
    func importPickedFilesPreservesFormatAndRejectsUnsupported() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)

        // 1. Image import -> stays JPEG (no PDF created automatically)
        let pngData = try makePNGData()
        let pickedImage = PickedDocumentFile(data: pngData, fileName: "receipt-photo.png", contentType: .png)
        let imageDoc = try await library.importPickedFiles([pickedImage])

        #expect(imageDoc.title == "receipt-photo")
        #expect(imageDoc.pages.count == 1)
        #expect(imageDoc.pages[0].originalRelativePath.hasSuffix(".jpg"))
        #expect(!imageDoc.hasUnmodifiedSourcePDF)
        let defaultJPEG = try #require(imageDoc.conversion(for: .jpeg, quality: .standard))
        #expect(defaultJPEG.files[0].fileName.hasSuffix(".jpg"))
        #expect(imageDoc.conversions(for: .pdf).isEmpty)

        // 2. PDF import -> stays PDF (no JPEG created automatically) and preserves exact original bytes & selectable text
        let originalPDFData = try makeVectorTextPDFData(pageTexts: [
            "Invoice Alpha Page One",
            "Terms Beta Page Two"
        ])
        let pickedPDF = PickedDocumentFile(data: originalPDFData, fileName: "contract.pdf", contentType: .pdf)
        let pdfDoc = try await library.importPickedFiles([pickedPDF])

        #expect(pdfDoc.title == "contract")
        #expect(pdfDoc.pages.count == 2)
        #expect(pdfDoc.hasUnmodifiedSourcePDF)
        #expect(pdfDoc.conversions(for: .jpeg).isEmpty)

        let defaultPDF = try #require(pdfDoc.conversion(for: .pdf, quality: .standard))
        #expect(defaultPDF.files.count == 1)
        #expect(defaultPDF.files[0].fileName.hasSuffix(".pdf"))
        let exportedPDFURL = try #require(store.url(for: defaultPDF.files[0].relativePath))
        let exportedPDFBytes = try Data(contentsOf: exportedPDFURL)
        #expect(exportedPDFBytes == originalPDFData)

        let exportedPDFDoc = try #require(PDFDocument(url: exportedPDFURL))
        #expect(exportedPDFDoc.pageCount == 2)
        let extractedText = try #require(exportedPDFDoc.string)
        #expect(extractedText.contains("Invoice Alpha Page One"))
        #expect(extractedText.contains("Terms Beta Page Two"))

        // 3. Unsupported files (standalone or mixed with valid files) are rejected
        let bogusText = PickedDocumentFile(data: Data("not an image".utf8), fileName: "notes.txt", contentType: .plainText)
        await #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try await library.importPickedFiles([bogusText])
        }

        let corruptPDF = PickedDocumentFile(data: Data("%PDF-corrupted".utf8), fileName: "broken.pdf", contentType: .pdf)
        await #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try await library.importPickedFiles([corruptPDF])
        }

        await #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try await library.importPickedFiles([pickedImage, bogusText])
        }
    }

    @Test("Imported PDF preserves exact bytes across restore, rename, JPEG export, and edit/reset cycles")
    @MainActor
    func importedPDFPreservationAcrossLifecycle() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let originalPDFData = try makeVectorTextPDFData(pageTexts: ["Exact Vector PDF Content"])
        let pickedPDF = PickedDocumentFile(data: originalPDFData, fileName: "lease.pdf", contentType: .pdf)
        let doc = try await library.importPickedFiles([pickedPDF])

        // Deleting exported PDF in Files and restoring brings back exact original PDF bytes
        let standardPDF = try #require(doc.conversion(for: .pdf, quality: .standard))
        let standardPDFURL = try #require(store.url(for: standardPDF.files[0].relativePath))
        try FileManager.default.removeItem(at: standardPDFURL)
        library.verifyFilesOnDisk()
        #expect(library.fileStatus(for: standardPDF) == .missing)

        let restoredPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let restoredURL = try #require(store.url(for: restoredPDF.files[0].relativePath))
        #expect(try Data(contentsOf: restoredURL) == originalPDFData)

        // Converting imported PDF to JPEG works on demand without altering original PDF
        let jpegArtifact = try #require(try await library.convert(documentID: doc.id, to: .jpeg, quality: .standard))
        #expect(jpegArtifact.files.count == 1)
        #expect(store.fileExists(at: jpegArtifact.files[0].relativePath))

        // Renaming preserves exact PDF bytes
        try await library.updateMetadata(documentID: doc.id, title: "Signed Lease", notes: "")
        let renamed = try #require(library.document(id: doc.id))
        let renamedPDF = try #require(renamed.conversion(for: .pdf, quality: .standard))
        #expect(renamedPDF.files[0].fileName == "Signed-Lease-standard.pdf")
        let renamedPDFURL = try #require(store.url(for: renamedPDF.files[0].relativePath))
        #expect(try Data(contentsOf: renamedPDFURL) == originalPDFData)

        // Editing a page invalidates unmodified source PDF and regenerates an edited PDF on Update
        var editedPage = try #require(renamed.pages.first)
        editedPage.edit = PageEditSpec(rotationSteps: 1, filter: .grayscale, cropRect: nil)
        try await library.savePageEdits([editedPage], for: doc.id)

        let afterEdit = try #require(library.document(id: doc.id))
        #expect(!afterEdit.hasUnmodifiedSourcePDF)
        let updatedEditedPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let editedPDFURL = try #require(store.url(for: updatedEditedPDF.files[0].relativePath))
        #expect(try Data(contentsOf: editedPDFURL) != originalPDFData)

        // Resetting back to original restores exact original PDF on Update
        try await library.resetPageToOriginal(pageID: editedPage.id, in: doc.id)
        let afterReset = try #require(library.document(id: doc.id))
        #expect(afterReset.hasUnmodifiedSourcePDF)
        let reRestoredPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let reRestoredURL = try #require(store.url(for: reRestoredPDF.files[0].relativePath))
        #expect(try Data(contentsOf: reRestoredURL) == originalPDFData)
    }

    @Test("Importing and appending multiple PDFs keeps format as PDF with vector text preserved")
    @MainActor
    func multiPDFImportAndAppendPreservesVectorText() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let pdf1 = try makeVectorTextPDFData(pageTexts: ["First Document Heading"])
        let pdf2 = try makeVectorTextPDFData(pageTexts: ["Second Document Heading"])
        let pdf3 = try makeVectorTextPDFData(pageTexts: ["Appended Third Document"])

        let mergedDoc = try await library.importPickedFiles([
            PickedDocumentFile(data: pdf1, fileName: "part1.pdf", contentType: .pdf),
            PickedDocumentFile(data: pdf2, fileName: "part2.pdf", contentType: .pdf)
        ])

        #expect(mergedDoc.pages.count == 2)
        #expect(mergedDoc.conversions(for: .jpeg).isEmpty)
        let initialPDF = try #require(mergedDoc.conversion(for: .pdf, quality: .standard))
        let initialURL = try #require(store.url(for: initialPDF.files[0].relativePath))
        let initialText = try #require(PDFDocument(url: initialURL)?.string)
        #expect(initialText.contains("First Document Heading"))
        #expect(initialText.contains("Second Document Heading"))

        // Append another PDF and verify combined PDF preserves selectable text from all 3 pages
        try await library.appendPickedFiles(
            [PickedDocumentFile(data: pdf3, fileName: "part3.pdf", contentType: .pdf)],
            to: mergedDoc.id
        )
        let afterAppend = try #require(library.document(id: mergedDoc.id))
        #expect(afterAppend.pages.count == 3)
        #expect(afterAppend.hasUnmodifiedSourcePDF)

        let updatedPDF = try #require(try await library.convert(documentID: mergedDoc.id, to: .pdf, quality: .standard))
        let updatedURL = try #require(store.url(for: updatedPDF.files[0].relativePath))
        let updatedText = try #require(PDFDocument(url: updatedURL)?.string)
        #expect(updatedText.contains("First Document Heading"))
        #expect(updatedText.contains("Second Document Heading"))
        #expect(updatedText.contains("Appended Third Document"))

        // Appending unsupported file fails without modifying document
        await #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try await library.appendPickedFiles(
                [PickedDocumentFile(data: Data("plain text".utf8), fileName: "bad.txt", contentType: .plainText)],
                to: mergedDoc.id
            )
        }
        #expect(library.document(id: mergedDoc.id)?.pages.count == 3)
    }
}
