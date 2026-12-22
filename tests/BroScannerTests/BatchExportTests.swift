import Compression
import Foundation
import PDFKit
import Testing
import UIKit
import UniformTypeIdentifiers
import zlib
@testable import BroScanner

@Suite("Batch Export & ZIP Archiving")
struct BatchExportTests {
    private func makeIsolatedStore() -> (store: DocumentFileStore, tempDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "bro-scanner-batch-\(UUID().uuidString)", directoryHint: .isDirectory)
        let meta = dir.appending(path: "library.json")
        return (DocumentFileStore(rootDirectory: dir, metadataFileURL: meta, isIsolated: true), dir)
    }

    private func makeImage(width: Int = 240, height: Int = 320, color: UIColor = .systemIndigo) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func makeVectorPDF(text: String) throws -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { ctx in
            ctx.beginPage()
            NSString(string: text).draw(
                at: CGPoint(x: 48, y: 72),
                withAttributes: [.font: UIFont.systemFont(ofSize: 22), .foregroundColor: UIColor.black]
            )
        }
        #expect(!data.isEmpty)
        return data
    }

    /// Minimal PKZIP reader for test verification: parses EOCD, Central Directory,
    /// validates CRC-32, and inflates DEFLATE entries back to raw bytes.
    private func readZipEntries(from zipData: Data) throws -> [String: (method: UInt16, data: Data)] {
        let bytes = [UInt8](zipData)
        func u16(_ offset: Int) -> UInt16 {
            UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
        }

        // Locate EOCD signature (0x06054b50)
        guard bytes.count >= 22 else {
            throw ZipArchiveError.emptyArchive
        }
        var eocdOffset: Int?
        for i in stride(from: bytes.count - 22, through: 0, by: -1) {
            if u32(i) == 0x06054b50 {
                eocdOffset = i
                break
            }
        }
        let eocd = try #require(eocdOffset)
        let entryCount = Int(u16(eocd + 10))
        let cdOffset = Int(u32(eocd + 16))

        var cursor = cdOffset
        var result: [String: (method: UInt16, data: Data)] = [:]

        for _ in 0..<entryCount {
            #expect(u32(cursor) == 0x02014b50)
            let flags = u16(cursor + 8)
            #expect((flags & 0x0800) != 0)
            let method = u16(cursor + 10)
            let expectedCRC = u32(cursor + 16)
            let compressedSize = Int(u32(cursor + 20))
            let uncompressedSize = Int(u32(cursor + 24))
            let nameLen = Int(u16(cursor + 28))
            let extraLen = Int(u16(cursor + 30))
            let commentLen = Int(u16(cursor + 32))
            let localOffset = Int(u32(cursor + 42))

            let name = try #require(String(bytes: bytes[(cursor + 46)..<(cursor + 46 + nameLen)], encoding: .utf8))
            cursor += 46 + nameLen + extraLen + commentLen

            // Read local header + payload
            #expect(u32(localOffset) == 0x04034b50)
            let localNameLen = Int(u16(localOffset + 26))
            let localExtraLen = Int(u16(localOffset + 28))
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            let payloadBytes = Array(bytes[payloadStart..<(payloadStart + compressedSize)])

            let rawData: Data
            if method == 0 {
                rawData = Data(payloadBytes)
            } else {
                #expect(method == 8)
                var dest = [UInt8](repeating: 0, count: max(1, uncompressedSize))
                let decodedCount = payloadBytes.withUnsafeBufferPointer { src -> Int in
                    guard let base = src.baseAddress else { return 0 }
                    return compression_decode_buffer(&dest, uncompressedSize, base, compressedSize, nil, COMPRESSION_ZLIB)
                }
                #expect(decodedCount == uncompressedSize)
                rawData = Data(dest.prefix(decodedCount))
            }

            let actualCRC: UInt32 = rawData.withUnsafeBytes { buf in
                guard let base = buf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
                return UInt32(truncatingIfNeeded: zlib.crc32(0, base, uInt(buf.count)))
            }
            #expect(actualCRC == expectedCRC)
            result[name] = (method, rawData)
        }

        return result
    }

    @Test("ZipArchiveWriter creates valid PKZIP archives with UTF-8 paths, folders, STORE for JPEG, and DEFLATE for PDF")
    func zipArchiveWriterRoundTrip() throws {
        let repeatedPDF = Data(repeating: 0x41, count: 4096)
        let fakeJPEG = Data((0..<256).map { UInt8($0) })

        let archive = try ZipArchiveWriter.buildArchive(entries: [
            ZipArchiveEntry(path: "Receipts/invoice.pdf", data: repeatedPDF),
            ZipArchiveEntry(path: "照片/scan.jpg", data: fakeJPEG),
            ZipArchiveEntry(path: "root-doc.pdf", data: repeatedPDF)
        ])

        let parsed = try readZipEntries(from: archive)
        #expect(parsed.count == 3)
        #expect(parsed["Receipts/invoice.pdf"]?.method == 8)
        #expect(parsed["Receipts/invoice.pdf"]?.data == repeatedPDF)
        #expect(parsed["照片/scan.jpg"]?.method == 0)
        #expect(parsed["照片/scan.jpg"]?.data == fakeJPEG)
        #expect(parsed["root-doc.pdf"]?.data == repeatedPDF)

        #expect(throws: ZipArchiveError.emptyArchive) {
            try ZipArchiveWriter.buildArchive(entries: [])
        }
        #expect(throws: ZipArchiveError.invalidEntryPath("../escape.pdf")) {
            try ZipArchiveWriter.buildArchive(entries: [ZipArchiveEntry(path: "../escape.pdf", data: Data([1]))])
        }
        #expect(throws: ZipArchiveError.invalidEntryPath("Receipts//invoice.pdf")) {
            try ZipArchiveWriter.buildArchive(entries: [ZipArchiveEntry(path: "Receipts//invoice.pdf", data: Data([1]))])
        }
        #expect(throws: ZipArchiveError.duplicateEntryPath("Receipts/Invoice.pdf")) {
            try ZipArchiveWriter.buildArchive(entries: [
                ZipArchiveEntry(path: "Receipts/invoice.pdf", data: Data([1])),
                ZipArchiveEntry(path: "Receipts/Invoice.pdf", data: Data([2]))
            ])
        }
    }

    @Test("BatchExportEngine Original default preserves exact PDF and JPEG formats, applies per-doc overrides, and keeps library Exports clean")
    @MainActor
    func batchExportOriginalDefaultsOverridesAndNoLibraryClutter() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let originalPDFBytes = try makeVectorPDF(text: "Original Contract PDF")
        let pdfDoc = try await library.importPickedFiles([
            PickedDocumentFile(data: originalPDFBytes, fileName: "Contract.pdf", contentType: .pdf)
        ])
        let imgDoc = try await library.addDocument(
            images: [makeImage(color: .systemTeal), makeImage(color: .systemIndigo)],
            title: "Two Page Scan"
        )

        #expect(pdfDoc.preferredOriginalFormat == .pdf)
        #expect(imgDoc.preferredOriginalFormat == .jpeg)

        let items = BatchExportEngine.resolveItems(
            selectedFolderIDs: [],
            selectedDocumentIDs: [pdfDoc.id, imgDoc.id],
            folders: library.folders,
            documents: library.documents
        )

        // 1. Default Original + Standard as individual files
        let resolvedOriginal = items.map { item in
            BatchExportResolvedItem(
                document: item.document,
                folderID: item.folderID,
                folderName: item.folderName,
                format: BatchExportEngine.resolveFormat(for: item.document, defaultFormat: .original, override: nil),
                quality: BatchExportEngine.resolveQuality(defaultQuality: .standard, override: nil)
            )
        }
        let originalResult = try BatchExportEngine.execute(
            items: resolvedOriginal,
            deliveryMode: .individualFiles,
            fileStore: store
        )
        defer { try? FileManager.default.removeItem(at: originalResult.stagingDirectory) }

        // 1 PDF file + 2 JPEG page files = 3 files
        #expect(originalResult.urls.count == 3)
        let exportedContractURL = try #require(originalResult.urls.first { $0.lastPathComponent == "Contract.pdf" })
        #expect(try Data(contentsOf: exportedContractURL) == originalPDFBytes)
        #expect(originalResult.urls.contains { $0.lastPathComponent == "Two-Page-Scan-page-1.jpg" })
        #expect(originalResult.urls.contains { $0.lastPathComponent == "Two-Page-Scan-page-2.jpg" })

        // 2. Default PDF + Compact, with per-doc override forcing imgDoc to JPEG High
        let overrideForImg = BatchExportDocumentOverride(format: .jpeg, quality: .high)
        let resolvedOverridden = items.map { item in
            let override = item.document.id == imgDoc.id ? overrideForImg : nil
            return BatchExportResolvedItem(
                document: item.document,
                folderID: item.folderID,
                folderName: item.folderName,
                format: BatchExportEngine.resolveFormat(for: item.document, defaultFormat: .pdf, override: override),
                quality: BatchExportEngine.resolveQuality(defaultQuality: .compact, override: override)
            )
        }
        let overriddenResult = try BatchExportEngine.execute(
            items: resolvedOverridden,
            deliveryMode: .individualFiles,
            fileStore: store
        )
        defer { try? FileManager.default.removeItem(at: overriddenResult.stagingDirectory) }

        #expect(overriddenResult.urls.count == 3)
        #expect(overriddenResult.urls.contains { $0.lastPathComponent == "Contract.pdf" })
        #expect(overriddenResult.urls.contains { $0.lastPathComponent == "Two-Page-Scan-page-1.jpg" })
        #expect(overriddenResult.urls.contains { $0.lastPathComponent == "Two-Page-Scan-page-2.jpg" })

        // Verify temporary batch export did NOT clutter saved conversions in library or Files
        let reloaded = DocumentLibraryStore(fileStore: store)
        let reloadedImgDoc = try #require(reloaded.document(id: imgDoc.id))
        #expect(reloadedImgDoc.conversions.count == 1)
        #expect(reloadedImgDoc.conversion(for: .jpeg, quality: .high) == nil)
        #expect(reloadedImgDoc.conversion(for: .pdf, quality: .compact) == nil)
    }

    @Test("BatchExportEngine ZIP delivery organizes grouped docs into folder subdirectories, puts ungrouped docs at root, and deduplicates collisions")
    @MainActor
    func batchExportZipFolderStructureAndDeduplication() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let receiptsFolder = try library.createFolder(name: "Tax Receipts")
        let emptyFolder = try library.createFolder(name: "Empty Folder")

        let docInFolder1 = try await library.addDocument(
            images: [makeImage(color: .systemBlue)],
            title: "Receipt",
            folderID: receiptsFolder.id
        )
        let docInFolder2 = try await library.addDocument(
            images: [makeImage(color: .systemGreen)],
            title: "Receipt",
            folderID: receiptsFolder.id
        )
        let rootDoc = try await library.addDocument(
            images: [makeImage(color: .systemOrange)],
            title: "Lease"
        )

        // Select receiptsFolder, emptyFolder, and rootDoc (plus duplicate docInFolder1 to test dedup)
        let resolvedDocItems = BatchExportEngine.resolveItems(
            selectedFolderIDs: [receiptsFolder.id, emptyFolder.id],
            selectedDocumentIDs: [docInFolder1.id, rootDoc.id],
            folders: library.folders,
            documents: library.documents
        )
        #expect(resolvedDocItems.count == 3)
        #expect(Set(resolvedDocItems.map(\.document.id)) == Set([docInFolder1.id, docInFolder2.id, rootDoc.id]))

        let resolvedForExport = resolvedDocItems.map { item in
            BatchExportResolvedItem(
                document: item.document,
                folderID: item.folderID,
                folderName: item.folderName,
                format: .pdf,
                quality: .standard
            )
        }

        let zipResult = try BatchExportEngine.execute(
            items: resolvedForExport,
            deliveryMode: .zipArchive,
            archiveName: "2026-Export",
            fileStore: store
        )
        defer { try? FileManager.default.removeItem(at: zipResult.stagingDirectory) }

        #expect(zipResult.urls.count == 1)
        let zipURL = try #require(zipResult.urls.first)
        #expect(zipURL.lastPathComponent == "2026-Export.zip")

        let entries = try readZipEntries(from: try Data(contentsOf: zipURL))
        let paths = Set(entries.keys)
        #expect(paths == Set([
            "Tax Receipts/Receipt.pdf",
            "Tax Receipts/Receipt-2.pdf",
            "Lease.pdf"
        ]))

        // Verify each archived PDF is a valid PDFDocument
        for (_, entry) in entries {
            let pdf = try #require(PDFDocument(data: entry.data))
            #expect(pdf.pageCount == 1)
        }
    }

    @Test("deleteSelection handles folders + documents in both ungroup and delete-all modes")
    @MainActor
    func deleteSelectionModes() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let folderA = try library.createFolder(name: "Folder A")
        let folderB = try library.createFolder(name: "Folder B")

        let docInA = try await library.addDocument(images: [makeImage()], title: "In A", folderID: folderA.id)
        let docInB = try await library.addDocument(images: [makeImage()], title: "In B", folderID: folderB.id)
        let looseDoc = try await library.addDocument(images: [makeImage()], title: "Loose")

        // 1. Delete folderA (ungroup its docs) + looseDoc
        try library.deleteSelection(folderIDs: [folderA.id], documentIDs: [looseDoc.id], deleteFolderDocuments: false)
        #expect(library.folder(id: folderA.id) == nil)
        #expect(library.document(id: looseDoc.id) == nil)
        #expect(library.document(id: docInA.id)?.folderID == nil)

        // 2. Delete folderB and everything inside it
        try library.deleteSelection(folderIDs: [folderB.id], documentIDs: [], deleteFolderDocuments: true)
        #expect(library.folder(id: folderB.id) == nil)
        #expect(library.document(id: docInB.id) == nil)
        #expect(library.documents.map(\.id) == [docInA.id])
    }

    @Test("DocumentFormatRegistry and DocumentImportPipeline classify, prepare, and export uniformly across PDF and JPEG")
    func formatRegistryAndImportPipeline() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(DocumentFormatRegistry.handler(for: .pdf).format == .pdf)
        #expect(DocumentFormatRegistry.handler(for: .jpeg).format == .jpeg)

        let pdfData = try makeVectorPDF(text: "Registry PDF Test")
        let pngData = try #require(makeImage(color: .systemPurple).pngData())

        let pickedPDF = PickedDocumentFile(data: pdfData, fileName: "spec.pdf", contentType: .pdf)
        let pickedPNG = PickedDocumentFile(data: pngData, fileName: "photo.png", contentType: .png)
        let spoofedText = PickedDocumentFile(data: Data("%PDF-1.4 fake".utf8), fileName: "notes.txt", contentType: .plainText)

        let preparedPDF = try DocumentImportPipeline.prepare(files: [pickedPDF])
        #expect(preparedPDF.initialFormat == .pdf)
        if case .pdf(let raw) = preparedPDF.payload {
            #expect(raw == pdfData)
        } else {
            Issue.record("Expected PDF payload")
        }

        let preparedImage = try DocumentImportPipeline.prepare(files: [pickedPNG])
        #expect(preparedImage.initialFormat == .jpeg)

        let preparedMixed = try DocumentImportPipeline.prepare(files: [pickedPDF, pickedPNG])
        #expect(preparedMixed.initialFormat == .pdf)

        #expect(throws: DocumentFileStoreError.unsupportedFile) {
            try DocumentFormatRegistry.classify(spoofedText)
        }

        // Single-doc convert and resolveExportPayloads share the exact same PDFDocumentHandler output
        let createdDoc = try store.createDocument(from: preparedPDF)
        let resolved = try store.resolveExportPayloads(for: createdDoc, format: .pdf, quality: .standard, reuseExisting: false)
        #expect(resolved.count == 1)
        #expect(resolved[0].data == pdfData)
        #expect(resolved[0].fileExtension == "pdf")
    }

    @Test("defaultArchiveName uses folder name only when all exported documents belong to one folder")
    func defaultArchiveNameSelection() throws {
        let now = Date(timeIntervalSince1970: 1_797_897_600) // 2026-12-22 UTC
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!

        let receiptsID = UUID()
        let taxesID = UUID()
        func stubDoc(folderID: UUID?) -> ScannedDocument {
            ScannedDocument(
                id: UUID(),
                folderRelativePath: "Scans/2026/12/stub",
                folderID: folderID,
                title: "Doc",
                notes: "",
                createdAt: now,
                updatedAt: now,
                revision: 1,
                pages: [],
                conversions: []
            )
        }

        let singleFolderItems = [
            BatchExportDocumentItem(document: stubDoc(folderID: receiptsID), folderID: receiptsID, folderName: "Receipts"),
            BatchExportDocumentItem(document: stubDoc(folderID: receiptsID), folderID: receiptsID, folderName: "Receipts")
        ]
        #expect(BatchExportEngine.defaultArchiveName(items: singleFolderItems, date: now, calendar: utc) == "Receipts")

        let mixedFolderAndRoot = [
            BatchExportDocumentItem(document: stubDoc(folderID: receiptsID), folderID: receiptsID, folderName: "Receipts"),
            BatchExportDocumentItem(document: stubDoc(folderID: nil), folderID: nil, folderName: nil)
        ]
        #expect(BatchExportEngine.defaultArchiveName(items: mixedFolderAndRoot, date: now, calendar: utc) == "bro-scanner-export-2026-12-22")

        let multiFolderItems = [
            BatchExportDocumentItem(document: stubDoc(folderID: receiptsID), folderID: receiptsID, folderName: "Receipts"),
            BatchExportDocumentItem(document: stubDoc(folderID: taxesID), folderID: taxesID, folderName: "Taxes")
        ]
        #expect(BatchExportEngine.defaultArchiveName(items: multiFolderItems, date: now, calendar: utc) == "bro-scanner-export-2026-12-22")

        #expect(BatchExportEngine.sanitizedArchiveStem("!!!") == "bro-scanner-export")
        let longFolder = String(repeating: "a", count: 63) + " .tail"
        #expect(!BatchExportEngine.sanitizedFolderComponent(longFolder).hasSuffix(" "))
        #expect(!BatchExportEngine.sanitizedFolderComponent(longFolder).hasSuffix("."))
    }

    @Test("Resolving items inside a folder preserves folderName and ZIP prevents root/folder name collisions")
    @MainActor
    func insideFolderLookupAndZipRootCollisionAvoidance() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let trickyFolder = try library.createFolder(name: "Report.pdf")
        let inFolderDoc = try await library.addDocument(images: [makeImage()], title: "Summary", folderID: trickyFolder.id)
        let collidingRootDoc = try await library.addDocument(images: [makeImage()], title: "Report")

        // Simulate exporting from inside a folder where displayedFolders is []
        let insideFolderItems = BatchExportEngine.resolveItems(
            selectedFolderIDs: [],
            selectedDocumentIDs: [inFolderDoc.id],
            folders: [],
            allFolders: library.folders,
            documents: library.documents
        )
        #expect(insideFolderItems.count == 1)
        #expect(insideFolderItems[0].folderName == "Report.pdf")
        #expect(BatchExportEngine.defaultArchiveName(items: insideFolderItems) == "Report.pdf")

        // Exporting trickyFolder ("Report.pdf") + ungrouped "Report" as PDF must not collide at ZIP root
        let mixedItems = BatchExportEngine.resolveItems(
            selectedFolderIDs: [trickyFolder.id],
            selectedDocumentIDs: [collidingRootDoc.id],
            folders: library.folders,
            allFolders: library.folders,
            documents: library.documents
        )
        let resolved = mixedItems.map { item in
            BatchExportResolvedItem(
                document: item.document,
                folderID: item.folderID,
                folderName: item.folderName,
                format: .pdf,
                quality: .standard
            )
        }
        let zipResult = try BatchExportEngine.execute(
            items: resolved,
            deliveryMode: .zipArchive,
            archiveName: "collision-check",
            fileStore: store
        )
        defer { try? FileManager.default.removeItem(at: zipResult.stagingDirectory) }

        let entries = try readZipEntries(from: try Data(contentsOf: try #require(zipResult.urls.first)))
        #expect(Set(entries.keys) == Set(["Report.pdf/Summary.pdf", "Report-2.pdf"]))
    }
}
