import Foundation
import PDFKit
import Testing
import UIKit
@testable import BroScanner

@Suite("DocumentFileStore & Metadata Tracking")
struct DocumentFileStoreTests {
    private func makeIsolatedStore() -> (store: DocumentFileStore, tempDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "bro-scanner-unit-\(UUID().uuidString)", directoryHint: .isDirectory)
        let meta = dir.appending(path: "library.json")
        return (DocumentFileStore(rootDirectory: dir, metadataFileURL: meta, isIsolated: true), dir)
    }

    private func makeTestImage(width: Int = 300, height: Int = 400, color: UIColor = .systemIndigo) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test("Creates document as JPEG, saves JSON metadata, and detects externally deleted JPEG for reconversion")
    @MainActor
    func missingFormatDetectionAndReconversion() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let doc = try await library.addDocument(
            images: [makeTestImage(color: .systemTeal), makeTestImage(color: .systemIndigo)],
            title: "Tax Receipt 2026"
        )

        let jpegArtifact = try #require(doc.conversion(for: .jpeg, quality: .standard))
        let pdfArtifact = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let highJPEGArtifact = try #require(try await library.convert(documentID: doc.id, to: .jpeg, quality: .high))

        #expect(jpegArtifact.files.count == 2)
        #expect(pdfArtifact.files.count == 1)
        #expect(highJPEGArtifact.files.count == 2)
        #expect(jpegArtifact.files[0].relativePath != highJPEGArtifact.files[0].relativePath)
        #expect(library.fileStatus(for: jpegArtifact) == .available)
        #expect(library.fileStatus(for: pdfArtifact) == .available)
        #expect(library.fileStatus(for: highJPEGArtifact) == .available)

        let firstJPEGURL = try #require(store.url(for: jpegArtifact.files[0].relativePath))
        try FileManager.default.removeItem(at: firstJPEGURL)
        library.verifyFilesOnDisk()
        #expect(library.fileStatus(for: jpegArtifact) == .partiallyMissing(existing: 1, total: 2))

        let secondJPEGURL = try #require(store.url(for: jpegArtifact.files[1].relativePath))
        try FileManager.default.removeItem(at: secondJPEGURL)
        library.verifyFilesOnDisk()
        #expect(library.fileStatus(for: jpegArtifact) == .missing)
        #expect(library.missingConversionCount(for: try #require(library.document(id: doc.id))) == 1)

        let reloaded = DocumentLibraryStore(fileStore: store)
        let reloadedDoc = try #require(reloaded.document(id: doc.id))
        let trackedJPEG = try #require(reloadedDoc.conversion(for: .jpeg, quality: .standard))
        #expect(reloaded.fileStatus(for: trackedJPEG) == .missing)

        let reconverted = try #require(try await reloaded.convert(documentID: doc.id, to: .jpeg, quality: .standard))
        #expect(reloaded.fileStatus(for: reconverted) == .available)
        for file in reconverted.files {
            #expect(store.fileExists(at: file.relativePath))
        }
    }

    @Test("PDF conversion produces a valid multi-page PDF document")
    func multiPagePDFConversion() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(
            images: [makeTestImage(width: 400, height: 600), makeTestImage(width: 600, height: 400)],
            title: "Lease Contract",
            initialFormat: .pdf
        )

        let pdfArtifact = try #require(doc.conversion(for: .pdf, quality: .standard))
        #expect(pdfArtifact.files.count == 1)
        let pdfURL = try #require(store.url(for: pdfArtifact.files[0].relativePath))
        let pdf = try #require(PDFDocument(url: pdfURL))
        #expect(pdf.pageCount == 2)
    }

    @Test("Non-destructive page editing rotates, crops, filters, marks prior exports outdated, and resets cleanly")
    func nonDestructivePageEdits() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(
            images: [makeTestImage(width: 200, height: 400)],
            title: "ID Card",
            initialFormat: .jpeg
        )
        let originalPage = try #require(doc.pages.first)
        #expect(originalPage.pixelWidth == 200)
        #expect(originalPage.pixelHeight == 400)

        var editedPage = originalPage
        editedPage.edit = PageEditSpec(
            rotationSteps: 1,
            filter: .blackAndWhite,
            cropRect: NormalizedCropRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        )

        let updatedDoc = try store.applyPageEdits([editedPage], to: doc)
        let savedEdited = try #require(updatedDoc.pages.first)
        #expect(savedEdited.pixelWidth == 200)
        #expect(savedEdited.pixelHeight == 100)
        #expect(savedEdited.renderedRelativePath != savedEdited.originalRelativePath)
        #expect(store.fileExists(at: savedEdited.originalRelativePath))
        #expect(store.fileExists(at: savedEdited.renderedRelativePath))
        #expect(updatedDoc.isOutdated(try #require(updatedDoc.conversion(for: .jpeg, quality: .standard))))

        var resetPage = savedEdited
        resetPage.edit = PageEditSpec()
        resetPage.renderedRelativePath = savedEdited.originalRelativePath
        let resetDoc = try store.applyPageEdits([resetPage], to: updatedDoc)
        let savedReset = try #require(resetDoc.pages.first)
        #expect(savedReset.pixelWidth == 200)
        #expect(savedReset.pixelHeight == 400)
        #expect(savedReset.renderedRelativePath == savedReset.originalRelativePath)
    }

    @Test("Deleting document removes folder and prunes empty parent directories")
    func deleteDocumentPrunesDirectories() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(images: [makeTestImage()], title: "Temp Note")
        let folderURL = try #require(store.url(for: doc.folderRelativePath))
        #expect(FileManager.default.fileExists(atPath: folderURL.path))

        store.deleteDocumentFiles(doc)
        #expect(!FileManager.default.fileExists(atPath: folderURL.path))
        let scansContents = (try? FileManager.default.contentsOfDirectory(atPath: store.scansDirectory.path)) ?? []
        #expect(scansContents.isEmpty)
    }
}
