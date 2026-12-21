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

    @Test("Independent High, Standard, and Compact files coexist and external deletion is detected & restored")
    @MainActor
    func perQualityFilesAndMissingRestore() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let doc = try await library.addDocument(
            images: [makeTestImage(color: .systemTeal), makeTestImage(color: .systemIndigo)],
            title: "Tax Receipt 2026"
        )

        #expect(DocumentFormat.allCases == [.jpeg, .pdf])

        let standardJPEG = try #require(doc.conversion(for: .jpeg, quality: .standard))
        let highJPEG = try #require(try await library.convert(documentID: doc.id, to: .jpeg, quality: .high))
        let compactJPEG = try #require(try await library.convert(documentID: doc.id, to: .jpeg, quality: .compact))
        let standardPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let highPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .high))

        let allPaths = Set(
            [standardJPEG, highJPEG, compactJPEG, standardPDF, highPDF]
                .flatMap(\.files)
                .map(\.relativePath)
        )
        #expect(allPaths.count == 8)
        for path in allPaths {
            #expect(store.fileExists(at: path))
        }

        let firstJPEGURL = try #require(store.url(for: standardJPEG.files[0].relativePath))
        try FileManager.default.removeItem(at: firstJPEGURL)
        library.verifyFilesOnDisk()
        #expect(library.fileStatus(for: standardJPEG) == .partiallyMissing(existing: 1, total: 2))
        #expect(library.fileStatus(for: highJPEG) == .available)

        let secondJPEGURL = try #require(store.url(for: standardJPEG.files[1].relativePath))
        try FileManager.default.removeItem(at: secondJPEGURL)
        library.verifyFilesOnDisk()
        #expect(library.fileStatus(for: standardJPEG) == .missing)
        #expect(library.missingConversionCount(for: try #require(library.document(id: doc.id))) == 1)

        let reloaded = DocumentLibraryStore(fileStore: store)
        let reloadedDoc = try #require(reloaded.document(id: doc.id))
        let trackedJPEG = try #require(reloadedDoc.conversion(for: .jpeg, quality: .standard))
        #expect(reloaded.fileStatus(for: trackedJPEG) == .missing)

        let restored = try #require(try await reloaded.convert(documentID: doc.id, to: .jpeg, quality: .standard))
        #expect(reloaded.fileStatus(for: restored) == .available)
        #expect(reloaded.fileStatus(for: highJPEG) == .available)
        #expect(reloaded.fileStatus(for: compactJPEG) == .available)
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

    @Test("Renaming document renames existing available export files on disk and preserves missing records")
    @MainActor
    func renameDocumentRenamesAvailableExportsOnDisk() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let doc = try await library.addDocument(
            images: [makeTestImage()],
            title: "Scan 21 Dec"
        )
        let pdfArtifact = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .standard))
        let compactPDF = try #require(try await library.convert(documentID: doc.id, to: .pdf, quality: .compact))

        let compactPDFURL = try #require(store.url(for: compactPDF.files[0].relativePath))
        try FileManager.default.removeItem(at: compactPDFURL)
        library.verifyFilesOnDisk()

        let originalFolder = doc.folderRelativePath
        let oldStandardPDFPath = pdfArtifact.files[0].relativePath

        try await library.updateMetadata(documentID: doc.id, title: "Degree Certificate", notes: "Official copy")
        let renamed = try #require(library.document(id: doc.id))

        #expect(renamed.title == "Degree Certificate")
        #expect(renamed.folderRelativePath == originalFolder)

        let renamedPDF = try #require(renamed.conversion(for: .pdf, quality: .standard))
        #expect(renamedPDF.files[0].fileName == "Degree-Certificate-standard.pdf")
        #expect(store.fileExists(at: renamedPDF.files[0].relativePath))
        #expect(!store.fileExists(at: oldStandardPDFPath))

        let renamedJPEG = try #require(renamed.conversion(for: .jpeg, quality: .standard))
        #expect(renamedJPEG.files[0].fileName == "Degree-Certificate-standard.jpg")
        #expect(store.fileExists(at: renamedJPEG.files[0].relativePath))

        let untouchedMissing = try #require(renamed.conversion(for: .pdf, quality: .compact))
        #expect(untouchedMissing.files[0].relativePath == compactPDF.files[0].relativePath)
        #expect(library.fileStatus(for: untouchedMissing) == .missing)
    }

    @Test("Path validation rejects traversal, absolute paths, backslashes, and NUL bytes")
    func pathSafetyValidation() {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(!DocumentFileStore.isValidRelativePath(""))
        #expect(!DocumentFileStore.isValidRelativePath("/etc/passwd"))
        #expect(!DocumentFileStore.isValidRelativePath("../secret.txt"))
        #expect(!DocumentFileStore.isValidRelativePath("Scans/../../escape.jpg"))
        #expect(!DocumentFileStore.isValidRelativePath("Scans\\page.jpg"))
        #expect(!DocumentFileStore.isValidRelativePath("Scans/page\0.jpg"))
        #expect(store.url(for: "../outside.txt") == nil)
        #expect(DocumentFileStore.isValidRelativePath("Scans/2026/12/doc/Pages/page-001.jpg"))
    }

    @Test("Watched directories stay bounded to Scans plus active document Pages and Exports")
    func watchedDirectoriesStayConstantCount() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var docs: [ScannedDocument] = []
        for idx in 1...6 {
            docs.append(try store.createDocument(images: [makeTestImage()], title: "Doc \(idx)"))
        }

        let idleDirs = store.watchedDirectories(for: nil)
        #expect(idleDirs.count == 1)

        let activeDirs = store.watchedDirectories(for: docs[0])
        #expect(activeDirs.count == 3)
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
