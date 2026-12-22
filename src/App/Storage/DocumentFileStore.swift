import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers

enum DocumentFileStoreError: LocalizedError, Equatable {
    case emptyPages
    case invalidPath
    case missingSourcePage
    case unsupportedFile

    var errorDescription: String? {
        switch self {
        case .emptyPages: "A document needs at least one page."
        case .invalidPath: "Invalid document file path."
        case .missingSourcePage: "One or more scan pages are missing from Files."
        case .unsupportedFile: "Only images and PDF files can be imported."
        }
    }
}

struct DocumentStorageSummary: Equatable, Sendable {
    let documentCount: Int
    let pageCount: Int
    let conversionCount: Int
    let missingConversionCount: Int
    let totalBytes: Int64

    static let empty = DocumentStorageSummary(
        documentCount: 0,
        pageCount: 0,
        conversionCount: 0,
        missingConversionCount: 0,
        totalBytes: 0
    )
}

struct SnapshotLoadResult: Equatable, Sendable {
    let snapshot: DocumentLibrarySnapshot
    let recoveryWarning: String?
}

struct DocumentFileStore: Sendable {
    static let shared = DocumentFileStore()
    static let filesDisplayPath = "On My iPhone › bro-scanner › Scans"

    let rootDirectory: URL
    let metadataFileURL: URL
    let isIsolated: Bool

    var scansDirectory: URL {
        rootDirectory.appending(path: "Scans", directoryHint: .isDirectory)
    }

    init(rootDirectory: URL, metadataFileURL: URL, isIsolated: Bool = false) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.metadataFileURL = metadataFileURL.standardizedFileURL
        self.isIsolated = isIsolated
    }

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let isolated = environment["BRO_SCANNER_TEST_STORE"] != nil
        if let rawRunID = environment["BRO_SCANNER_TEST_STORE"] {
            let trimmed = rawRunID.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleaned = trimmed.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            let runID = cleaned.isEmpty ? UUID().uuidString : cleaned
            let root = URL.temporaryDirectory
                .appending(path: "bro-scanner-test-\(runID)", directoryHint: .isDirectory)
                .standardizedFileURL
            let meta = root.appending(path: ".library.json")
            self.init(rootDirectory: root, metadataFileURL: meta, isIsolated: true)
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "bro-scanner", directoryHint: .isDirectory)
                .standardizedFileURL
            let meta = appSupport.appending(path: "library.json")
            self.init(rootDirectory: docs, metadataFileURL: meta, isIsolated: isolated)
        }
    }

    static func isValidRelativePath(_ relativePath: String) -> Bool {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.contains("\0"),
              !trimmed.contains("\\") else {
            return false
        }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty })
    }

    func url(for relativePath: String) -> URL? {
        guard Self.isValidRelativePath(relativePath) else { return nil }
        let candidate = rootDirectory.appending(path: relativePath).standardizedFileURL
        let rootPrefix = rootDirectory.path.hasSuffix("/") ? rootDirectory.path : rootDirectory.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    func fileExists(at relativePath: String) -> Bool {
        guard let fileURL = url(for: relativePath) else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    func fileStatus(for artifact: ConvertedArtifact) -> ArtifactFileStatus {
        guard !artifact.files.isEmpty else { return .missing }
        let existingCount = artifact.files.filter { fileExists(at: $0.relativePath) }.count
        if existingCount == artifact.files.count {
            return .available
        }
        if existingCount == 0 {
            return .missing
        }
        return .partiallyMissing(existing: existingCount, total: artifact.files.count)
    }

    func missingConversionCount(for document: ScannedDocument) -> Int {
        document.conversions.filter { !fileStatus(for: $0).isAvailable }.count
    }

    func missingSourcePageCount(for document: ScannedDocument) -> Int {
        document.pages.filter { !fileExists(at: $0.renderedRelativePath) && !fileExists(at: $0.originalRelativePath) }.count
    }

    func loadSnapshot() throws -> DocumentLibrarySnapshot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: metadataFileURL.path) else {
            return DocumentLibrarySnapshot()
        }
        let data = try Data(contentsOf: metadataFileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DocumentLibrarySnapshot.self, from: data)
    }

    func loadSnapshotWithRecovery(date: Date = .now) -> SnapshotLoadResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: metadataFileURL.path) else {
            return SnapshotLoadResult(snapshot: DocumentLibrarySnapshot(), recoveryWarning: nil)
        }
        do {
            let snapshot = try loadSnapshot()
            return SnapshotLoadResult(snapshot: snapshot, recoveryWarning: nil)
        } catch {
            let backupName = Self.corruptedBackupFileName(date: date)
            let backupURL = metadataFileURL.deletingLastPathComponent().appending(path: backupName)
            try? fm.moveItem(at: metadataFileURL, to: backupURL)
            let warning = "Your document metadata file couldn’t be read and was backed up as \(backupName). Existing scans in \(Self.filesDisplayPath) are untouched and can be re-imported."
            return SnapshotLoadResult(snapshot: DocumentLibrarySnapshot(), recoveryWarning: warning)
        }
    }

    func saveSnapshot(_ snapshot: DocumentLibrarySnapshot) throws {
        let directory = metadataFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: metadataFileURL, options: [.atomic])
    }

    static func classifyPickedFile(_ file: PickedDocumentFile) throws -> DocumentImageProcessor.PDFSourceItem {
        if let contentType = file.contentType {
            let isAllowedType = contentType.conforms(to: .pdf)
                || contentType.conforms(to: .image)
                || contentType == .data
                || contentType == .item
            guard isAllowedType else {
                throw DocumentFileStoreError.unsupportedFile
            }
        }

        let isPDFCandidate = file.contentType?.conforms(to: .pdf) == true
            || file.fileName.lowercased().hasSuffix(".pdf")
            || file.data.starts(with: Data("%PDF".utf8))

        if isPDFCandidate {
            guard let pdfDocument = PDFDocument(data: file.data),
                  !pdfDocument.isLocked,
                  pdfDocument.pageCount > 0 else {
                throw DocumentFileStoreError.unsupportedFile
            }
            return .pdf(file.data)
        }

        if let image = UIImage(data: file.data),
           image.size.width > 0,
           image.size.height > 0 {
            return .image(image)
        }

        throw DocumentFileStoreError.unsupportedFile
    }

    func createDocument(
        fromPDFData pdfData: Data,
        title: String? = nil,
        notes: String = "",
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ScannedDocument {
        guard let pdfDocument = PDFDocument(data: pdfData),
              !pdfDocument.isLocked,
              pdfDocument.pageCount > 0 else {
            throw DocumentFileStoreError.unsupportedFile
        }

        let resolvedTitle = Self.defaultTitle(preferred: title, date: date)
        let folderRelative = Self.documentFolderRelativePath(id: id, title: resolvedTitle, date: date, calendar: calendar)

        do {
            let sourcePDFRelative = "\(folderRelative)/Pages/source.pdf"
            try writeFile(pdfData, to: sourcePDFRelative)

            var pages: [ScannedPage] = []
            pages.reserveCapacity(pdfDocument.pageCount)

            for index in 0..<pdfDocument.pageCount {
                let page = try autoreleasepool {
                    guard let rendered = DocumentImageProcessor.renderPDFPage(at: index, in: pdfDocument) else {
                        throw DocumentFileStoreError.unsupportedFile
                    }
                    return try saveNewPage(rendered, into: folderRelative, sequence: index + 1)
                }
                pages.append(page)
            }

            guard !pages.isEmpty else { throw DocumentFileStoreError.emptyPages }

            var document = ScannedDocument(
                id: id,
                folderRelativePath: folderRelative,
                title: resolvedTitle,
                notes: notes,
                createdAt: date,
                updatedAt: date,
                revision: 1,
                pages: pages,
                conversions: [],
                sourcePDFRelativePath: sourcePDFRelative,
                sourcePDFPageIDs: pages.map(\.id)
            )

            let artifact = try convert(document: document, to: .pdf, quality: .standard, date: date)
            document.conversions.append(artifact)
            return document
        } catch {
            removeFolderAndPruneParents(at: folderRelative)
            throw error
        }
    }

    func createDocument(
        images: [UIImage],
        title: String? = nil,
        notes: String = "",
        initialFormat: DocumentFormat = .jpeg,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ScannedDocument {
        guard !images.isEmpty else { throw DocumentFileStoreError.emptyPages }

        let resolvedTitle = Self.defaultTitle(preferred: title, date: date)
        let folderRelative = Self.documentFolderRelativePath(id: id, title: resolvedTitle, date: date, calendar: calendar)

        do {
            var pages: [ScannedPage] = []
            pages.reserveCapacity(images.count)

            for (index, image) in images.enumerated() {
                let page = try autoreleasepool {
                    try saveNewPage(image, into: folderRelative, sequence: index + 1)
                }
                pages.append(page)
            }

            var document = ScannedDocument(
                id: id,
                folderRelativePath: folderRelative,
                title: resolvedTitle,
                notes: notes,
                createdAt: date,
                updatedAt: date,
                revision: 1,
                pages: pages,
                conversions: []
            )

            let artifact = try convert(document: document, to: initialFormat, quality: .standard, date: date)
            document.conversions.append(artifact)
            return document
        } catch {
            removeFolderAndPruneParents(at: folderRelative)
            throw error
        }
    }

    func renameExportFiles(for document: ScannedDocument, to newTitle: String) -> ScannedDocument {
        var updated = document
        let newStem = Self.sanitizedFileStem(newTitle)
        let fm = FileManager.default

        for artIndex in updated.conversions.indices {
            let artifact = updated.conversions[artIndex]
            guard fileStatus(for: artifact) == .available else { continue }

            let qualitySuffix = artifact.quality.rawValue
            var updatedFiles = artifact.files
            var movedPairs: [(oldURL: URL, newURL: URL)] = []
            var failed = false

            for (fileIndex, file) in artifact.files.enumerated() {
                let pageSuffix = (artifact.format == .jpeg && artifact.files.count > 1) ? "-page-\(fileIndex + 1)" : ""
                let newFileName = "\(newStem)-\(qualitySuffix)\(pageSuffix).\(artifact.format.fileExtension)"
                let newRelativePath = "\(updated.folderRelativePath)/Exports/\(newFileName)"
                guard newRelativePath != file.relativePath else { continue }
                guard let oldURL = url(for: file.relativePath),
                      let newURL = url(for: newRelativePath) else {
                    failed = true
                    break
                }

                do {
                    if fm.fileExists(atPath: newURL.path) {
                        try fm.removeItem(at: newURL)
                    }
                    try fm.moveItem(at: oldURL, to: newURL)
                    movedPairs.append((oldURL, newURL))
                    updatedFiles[fileIndex].fileName = newFileName
                    updatedFiles[fileIndex].relativePath = newRelativePath
                } catch {
                    failed = true
                    break
                }
            }

            if failed {
                for pair in movedPairs.reversed() {
                    try? fm.moveItem(at: pair.newURL, to: pair.oldURL)
                }
            } else {
                updated.conversions[artIndex].files = updatedFiles
            }
        }

        return updated
    }

    func appendPages(
        _ images: [UIImage],
        to document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard !images.isEmpty else { return document }
        return try appendItems(images.map { .image($0) }, to: document, date: date)
    }

    func appendItems(
        _ items: [DocumentImageProcessor.PDFSourceItem],
        to document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard !items.isEmpty else { return document }
        var updated = document
        let baseIndex = updated.pages.count
        var writtenPaths: [String] = []
        var appendedPageIDs: [UUID] = []
        var nextSequence = baseIndex + 1

        do {
            for item in items {
                switch item {
                case .pdf(let pdfData):
                    guard let pdfDocument = PDFDocument(data: pdfData),
                          !pdfDocument.isLocked,
                          pdfDocument.pageCount > 0 else {
                        throw DocumentFileStoreError.unsupportedFile
                    }
                    for index in 0..<pdfDocument.pageCount {
                        let page = try autoreleasepool {
                            guard let rendered = DocumentImageProcessor.renderPDFPage(at: index, in: pdfDocument) else {
                                throw DocumentFileStoreError.unsupportedFile
                            }
                            return try saveNewPage(rendered, into: updated.folderRelativePath, sequence: nextSequence)
                        }
                        nextSequence += 1
                        writtenPaths.append(page.originalRelativePath)
                        appendedPageIDs.append(page.id)
                        updated.pages.append(page)
                    }
                case .image(let image):
                    let page = try autoreleasepool {
                        try saveNewPage(image, into: updated.folderRelativePath, sequence: nextSequence)
                    }
                    nextSequence += 1
                    writtenPaths.append(page.originalRelativePath)
                    appendedPageIDs.append(page.id)
                    updated.pages.append(page)
                }
            }

            if document.hasUnmodifiedSourcePDF,
               let sourcePDFPath = document.sourcePDFRelativePath,
               let sourcePDFURL = url(for: sourcePDFPath),
               let existingPDFData = try? Data(contentsOf: sourcePDFURL),
               !existingPDFData.isEmpty,
               let mergedData = try? DocumentImageProcessor.combineToPDF(items: [.pdf(existingPDFData)] + items) {
                try writeFile(mergedData, to: sourcePDFPath)
                updated.sourcePDFPageIDs = (document.sourcePDFPageIDs ?? []) + appendedPageIDs
            }

            updated.revision += 1
            updated.updatedAt = date
            return updated
        } catch {
            for path in writtenPaths {
                removeFile(at: path)
            }
            throw error
        }
    }

    func applyPageEdits(
        _ editedPages: [ScannedPage],
        pendingMarkupImages: [UUID: UIImage] = [:],
        to document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard !editedPages.isEmpty else { throw DocumentFileStoreError.emptyPages }

        let oldPageIDs = Set(document.pages.map(\.id))
        let newPageIDs = Set(editedPages.map(\.id))
        let removedIDs = oldPageIDs.subtracting(newPageIDs)

        for page in document.pages where removedIDs.contains(page.id) {
            removeFile(at: page.originalRelativePath)
            if let markupPath = page.markupRelativePath, markupPath != page.originalRelativePath {
                removeFile(at: markupPath)
            }
            if page.renderedRelativePath != page.originalRelativePath && page.renderedRelativePath != page.markupRelativePath {
                removeFile(at: page.renderedRelativePath)
            }
        }

        var finalPages: [ScannedPage] = []
        finalPages.reserveCapacity(editedPages.count)

        for var page in editedPages {
            let previous = document.pages.first { $0.id == page.id }
            let hasNewMarkup = pendingMarkupImages[page.id] != nil

            if let markupImage = pendingMarkupImages[page.id] {
                try autoreleasepool {
                    let normalized = DocumentImageProcessor.downscaledImage(markupImage, maxDimension: ExportQuality.high.maxPixelDimension)
                    let markupData = try DocumentImageProcessor.encodeImage(normalized, format: .jpeg, quality: .high)
                    let shortID = Self.shortID(page.id)
                    let markupRelative = "\(document.folderRelativePath)/Pages/markup-\(shortID).jpg"
                    try writeFile(markupData, to: markupRelative)
                    page.markupRelativePath = markupRelative
                }
            } else if page.markupRelativePath == nil,
                      let oldMarkup = previous?.markupRelativePath,
                      oldMarkup != page.originalRelativePath {
                removeFile(at: oldMarkup)
            }

            let baseRelative = page.markupRelativePath ?? page.originalRelativePath
            let resetToOriginal = page.edit.isDefault
                && page.markupRelativePath == nil
                && previous?.renderedRelativePath != page.originalRelativePath

            let needsRerender = hasNewMarkup
                || previous?.edit != page.edit
                || previous?.markupRelativePath != page.markupRelativePath
                || !fileExists(at: page.renderedRelativePath)
                || resetToOriginal

            if needsRerender {
                try autoreleasepool {
                    guard let baseURL = url(for: baseRelative),
                          let baseImage = UIImage(contentsOfFile: baseURL.path) else {
                        throw DocumentFileStoreError.missingSourcePage
                    }

                    let oldRendered = previous?.renderedRelativePath
                    if page.edit.isDefault {
                        if let oldRendered,
                           oldRendered != page.originalRelativePath,
                           oldRendered != page.markupRelativePath {
                            removeFile(at: oldRendered)
                        }
                        page.renderedRelativePath = baseRelative
                        page.byteSize = Int64((try? Data(contentsOf: baseURL).count) ?? 0)
                        page.pixelWidth = Int((baseImage.size.width * baseImage.scale).rounded())
                        page.pixelHeight = Int((baseImage.size.height * baseImage.scale).rounded())
                    } else {
                        let renderedImage = DocumentImageProcessor.applyEdit(page.edit, to: baseImage)
                        let renderedData = try DocumentImageProcessor.encodeImage(renderedImage, format: .jpeg, quality: .high)
                        let shortID = Self.shortID(page.id)
                        let renderedRelative = "\(document.folderRelativePath)/Pages/edited-\(shortID).jpg"
                        try writeFile(renderedData, to: renderedRelative)
                        page.renderedRelativePath = renderedRelative
                        page.byteSize = Int64(renderedData.count)
                        page.pixelWidth = Int((renderedImage.size.width * renderedImage.scale).rounded())
                        page.pixelHeight = Int((renderedImage.size.height * renderedImage.scale).rounded())
                    }
                }
            }
            finalPages.append(page)
        }

        var updated = document
        updated.pages = finalPages
        updated.revision += 1
        updated.updatedAt = date
        return updated
    }

    func saveNativeMarkupEdit(
        _ editedImage: UIImage,
        forPageID pageID: UUID,
        in document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard let index = document.pages.firstIndex(where: { $0.id == pageID }) else {
            return document
        }
        var pages = document.pages
        pages[index].edit = PageEditSpec()
        return try applyPageEdits(pages, pendingMarkupImages: [pageID: editedImage], to: document, date: date)
    }

    func resetPageToOriginal(
        pageID: UUID,
        in document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard let index = document.pages.firstIndex(where: { $0.id == pageID }) else {
            return document
        }
        var pages = document.pages
        pages[index].markupRelativePath = nil
        pages[index].edit = PageEditSpec()
        pages[index].renderedRelativePath = pages[index].originalRelativePath
        return try applyPageEdits(pages, to: document, date: date)
    }

    func convert(
        document: ScannedDocument,
        to format: DocumentFormat,
        quality: ExportQuality = .standard,
        date: Date = .now
    ) throws -> ConvertedArtifact {
        guard !document.pages.isEmpty else { throw DocumentFileStoreError.emptyPages }

        let safeBase = Self.sanitizedFileStem(document.title)
        let qualitySuffix = quality.rawValue
        let stagingToken = Self.shortID(UUID())
        var stagedWrites: [(tempRelative: String, finalRelative: String, fileName: String, byteSize: Int64)] = []

        do {
            switch format {
            case .pdf:
                let pdfData: Data
                if document.hasUnmodifiedSourcePDF,
                   let sourcePDFPath = document.sourcePDFRelativePath,
                   let sourcePDFURL = url(for: sourcePDFPath),
                   let originalPDFData = try? Data(contentsOf: sourcePDFURL),
                   !originalPDFData.isEmpty {
                    pdfData = originalPDFData
                } else {
                    let pageImages = try loadPageImages(for: document)
                    pdfData = try DocumentImageProcessor.renderPDF(images: pageImages, quality: quality)
                }
                let fileName = "\(safeBase)-\(qualitySuffix).\(format.fileExtension)"
                let finalRelative = "\(document.folderRelativePath)/Exports/\(fileName)"
                let tempRelative = "\(document.folderRelativePath)/Exports/.tmp-\(stagingToken)-\(fileName)"
                try writeFile(pdfData, to: tempRelative)
                stagedWrites.append((tempRelative, finalRelative, fileName, Int64(pdfData.count)))

            case .jpeg:
                let pageImages = try loadPageImages(for: document)
                for (index, image) in pageImages.enumerated() {
                    try autoreleasepool {
                        let data = try DocumentImageProcessor.encodeImage(image, format: .jpeg, quality: quality)
                        let pageSuffix = pageImages.count == 1 ? "" : "-page-\(index + 1)"
                        let fileName = "\(safeBase)-\(qualitySuffix)\(pageSuffix).\(format.fileExtension)"
                        let finalRelative = "\(document.folderRelativePath)/Exports/\(fileName)"
                        let tempRelative = "\(document.folderRelativePath)/Exports/.tmp-\(stagingToken)-\(fileName)"
                        try writeFile(data, to: tempRelative)
                        stagedWrites.append((tempRelative, finalRelative, fileName, Int64(data.count)))
                    }
                }
            }

            if let existing = document.conversion(for: format, quality: quality) {
                deleteFiles(for: existing)
            }

            let fm = FileManager.default
            var storedFiles: [StoredFileRef] = []
            storedFiles.reserveCapacity(stagedWrites.count)

            for item in stagedWrites {
                guard let tempURL = url(for: item.tempRelative),
                      let finalURL = url(for: item.finalRelative) else {
                    throw DocumentFileStoreError.invalidPath
                }
                if fm.fileExists(atPath: finalURL.path) {
                    try fm.removeItem(at: finalURL)
                }
                try fm.moveItem(at: tempURL, to: finalURL)
                storedFiles.append(
                    StoredFileRef(
                        id: UUID(),
                        relativePath: item.finalRelative,
                        fileName: item.fileName,
                        byteSize: item.byteSize
                    )
                )
            }

            return ConvertedArtifact(
                id: UUID(),
                format: format,
                quality: quality,
                files: storedFiles,
                createdAt: date,
                sourceRevision: document.revision
            )
        } catch {
            for item in stagedWrites {
                removeFile(at: item.tempRelative)
            }
            throw error
        }
    }

    func deleteFiles(for artifact: ConvertedArtifact) {
        for file in artifact.files {
            removeFile(at: file.relativePath)
        }
    }

    func deleteDocumentFiles(_ document: ScannedDocument) {
        removeFolderAndPruneParents(at: document.folderRelativePath)
    }

    func storageSummary(for documents: [ScannedDocument]) -> DocumentStorageSummary {
        let pages = documents.reduce(0) { $0 + $1.pages.count }
        let conversions = documents.reduce(0) { $0 + $1.conversions.count }
        let missingConversions = documents.reduce(0) { $0 + missingConversionCount(for: $1) }
        return DocumentStorageSummary(
            documentCount: documents.count,
            pageCount: pages,
            conversionCount: conversions,
            missingConversionCount: missingConversions,
            totalBytes: totalDiskUsageBytes()
        )
    }

    func totalDiskUsageBytes() -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: scansDirectory.path),
              let enumerator = fm.enumerator(
                  at: scansDirectory,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }

    func fileURLs(for artifacts: [ConvertedArtifact]) -> [URL] {
        artifacts.flatMap { artifact in
            artifact.files.compactMap { file in
                guard fileExists(at: file.relativePath) else { return nil }
                return url(for: file.relativePath)
            }
        }
    }

    func watchedDirectories(for activeDocument: ScannedDocument?) -> [URL] {
        var directories: [URL] = []
        let fm = FileManager.default
        if fm.fileExists(atPath: scansDirectory.path) {
            directories.append(scansDirectory)
        }
        if let activeDocument, let docFolder = url(for: activeDocument.folderRelativePath) {
            for sub in [docFolder.appending(path: "Exports"), docFolder.appending(path: "Pages")] {
                if fm.fileExists(atPath: sub.path) {
                    directories.append(sub)
                }
            }
        }
        return directories
    }

    private func loadPageImages(for document: ScannedDocument) throws -> [UIImage] {
        try document.pages.map { page in
            if let pageURL = url(for: page.renderedRelativePath),
               let image = UIImage(contentsOfFile: pageURL.path) {
                return image
            }
            if let originalURL = url(for: page.originalRelativePath),
               let originalImage = UIImage(contentsOfFile: originalURL.path) {
                return DocumentImageProcessor.applyEdit(page.edit, to: originalImage)
            }
            throw DocumentFileStoreError.missingSourcePage
        }
    }

    private func saveNewPage(_ image: UIImage, into folderRelative: String, sequence: Int) throws -> ScannedPage {
        let pageID = UUID()
        let normalized = DocumentImageProcessor.downscaledImage(image, maxDimension: ExportQuality.high.maxPixelDimension)
        let data = try DocumentImageProcessor.encodeImage(normalized, format: .jpeg, quality: .high)
        let short = Self.shortID(pageID)
        let fileName = String(format: "page-%03d-%@.jpg", sequence, short)
        let relativePath = "\(folderRelative)/Pages/\(fileName)"
        try writeFile(data, to: relativePath)

        return ScannedPage(
            id: pageID,
            originalRelativePath: relativePath,
            renderedRelativePath: relativePath,
            edit: PageEditSpec(),
            byteSize: Int64(data.count),
            pixelWidth: Int((normalized.size.width * normalized.scale).rounded()),
            pixelHeight: Int((normalized.size.height * normalized.scale).rounded())
        )
    }

    private func writeFile(_ data: Data, to relativePath: String) throws {
        guard let destinationURL = url(for: relativePath) else {
            throw DocumentFileStoreError.invalidPath
        }
        let directory = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: destinationURL, options: [.atomic])
    }

    private func removeFile(at relativePath: String) {
        guard let fileURL = url(for: relativePath) else { return }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func removeFolderAndPruneParents(at folderRelativePath: String) {
        guard let folderURL = url(for: folderRelativePath) else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: folderURL.path) {
            try? fm.removeItem(at: folderURL)
        }
        pruneEmptyParentDirectories(startingAt: folderURL.deletingLastPathComponent())
    }

    private func pruneEmptyParentDirectories(startingAt directory: URL) {
        let fm = FileManager.default
        let scansRoot = scansDirectory.standardizedFileURL.path
        var current = directory.standardizedFileURL

        while current.path != scansRoot && current.path.hasPrefix(scansRoot + "/") {
            guard fm.fileExists(atPath: current.path) else {
                current = current.deletingLastPathComponent().standardizedFileURL
                continue
            }
            guard let contents = try? fm.contentsOfDirectory(atPath: current.path), contents.isEmpty else {
                break
            }
            try? fm.removeItem(at: current)
            current = current.deletingLastPathComponent().standardizedFileURL
        }
    }

    static func defaultTitle(preferred: String?, date: Date) -> String {
        if let preferred {
            let cleaned = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        let formatted = date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "Scan \(formatted)"
    }

    static func sanitizedFileStem(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = trimmed.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(filtered)
            .split(whereSeparator: { $0 == " " || $0 == "-" })
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_."))
        if collapsed.isEmpty {
            return "document"
        }
        return String(collapsed.prefix(48))
    }

    static func documentFolderRelativePath(
        id: UUID,
        title: String,
        date: Date,
        calendar: Calendar = .current
    ) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let second = components.second ?? 0
        let stamp = String(format: "%04d%02d%02d-%02d%02d%02d", year, month, day, hour, minute, second)
        let slug = sanitizedFileStem(title).lowercased()
        let short = shortID(id)
        return String(format: "Scans/%04d/%02d/%@-%@-%@", year, month, stamp, slug, short)
    }

    private static func corruptedBackupFileName(date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let stamp = String(
            format: "%04d%02d%02d-%02d%02d%02d",
            components.year ?? 2026,
            components.month ?? 1,
            components.day ?? 1,
            components.hour ?? 0,
            components.minute ?? 0,
            components.second ?? 0
        )
        return "library.corrupted-\(stamp).json"
    }

    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8))
    }
}
