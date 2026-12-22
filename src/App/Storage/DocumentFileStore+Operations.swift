import Foundation
import PDFKit
import UIKit

extension DocumentFileStore {
    // MARK: - Creation

    func createDocument(
        from prepared: PreparedDocumentImport,
        notes: String = "",
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ScannedDocument {
        switch prepared.payload {
        case .pdf(let pdfData):
            return try createDocument(
                fromPDFData: pdfData,
                title: prepared.title,
                notes: notes,
                id: id,
                date: date,
                calendar: calendar
            )
        case .images(let images):
            return try createDocument(
                images: images,
                title: prepared.title,
                notes: notes,
                initialFormat: .jpeg,
                id: id,
                date: date,
                calendar: calendar
            )
        }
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

        return try createDocumentContainer(
            title: title,
            notes: notes,
            initialFormat: .pdf,
            id: id,
            date: date,
            calendar: calendar
        ) { folderRelative in
            let sourcePDFRelative = "\(folderRelative)/Pages/source.pdf"
            try writeFile(pdfData, to: sourcePDFRelative)

            let pages = try savePDFPages(from: pdfDocument, into: folderRelative, startingSequence: 1)
            return (pages: pages, sourcePDFRelativePath: sourcePDFRelative, sourcePDFPageIDs: pages.map(\.id))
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

        return try createDocumentContainer(
            title: title,
            notes: notes,
            initialFormat: initialFormat,
            id: id,
            date: date,
            calendar: calendar
        ) { folderRelative in
            var pages: [ScannedPage] = []
            pages.reserveCapacity(images.count)
            for (index, image) in images.enumerated() {
                let page = try autoreleasepool {
                    try saveNewPage(image, into: folderRelative, sequence: index + 1)
                }
                pages.append(page)
            }
            return (pages: pages, sourcePDFRelativePath: nil, sourcePDFPageIDs: nil)
        }
    }

    private func createDocumentContainer(
        title: String?,
        notes: String,
        initialFormat: DocumentFormat,
        id: UUID,
        date: Date,
        calendar: Calendar,
        populate: (String) throws -> (pages: [ScannedPage], sourcePDFRelativePath: String?, sourcePDFPageIDs: [UUID]?)
    ) throws -> ScannedDocument {
        let resolvedTitle = Self.defaultTitle(preferred: title, date: date)
        let folderRelative = Self.documentFolderRelativePath(id: id, title: resolvedTitle, date: date, calendar: calendar)

        do {
            let built = try populate(folderRelative)
            guard !built.pages.isEmpty else { throw DocumentFileStoreError.emptyPages }

            var document = ScannedDocument(
                id: id,
                folderRelativePath: folderRelative,
                title: resolvedTitle,
                notes: notes,
                createdAt: date,
                updatedAt: date,
                revision: 1,
                pages: built.pages,
                conversions: [],
                sourcePDFRelativePath: built.sourcePDFRelativePath,
                sourcePDFPageIDs: built.sourcePDFPageIDs
            )

            let artifact = try convert(document: document, to: initialFormat, quality: .standard, date: date)
            document.conversions.append(artifact)
            return document
        } catch {
            removeFolderAndPruneParents(at: folderRelative)
            throw error
        }
    }

    // MARK: - Export & Conversion (Unified via DocumentFormatRegistry)

    func resolveExportPayloads(
        for document: ScannedDocument,
        format: DocumentFormat,
        quality: ExportQuality = .standard,
        reuseExisting: Bool = false
    ) throws -> [ExportedPayload] {
        guard !document.pages.isEmpty else { throw DocumentFileStoreError.emptyPages }

        if reuseExisting,
           let existing = document.conversion(for: format, quality: quality),
           !document.isOutdated(existing),
           fileStatus(for: existing) == .available {
            var reused: [ExportedPayload] = []
            reused.reserveCapacity(existing.files.count)
            var allReadable = true
            for file in existing.files {
                if let fileURL = url(for: file.relativePath),
                   let data = try? Data(contentsOf: fileURL),
                   !data.isEmpty {
                    reused.append(ExportedPayload(data: data, fileExtension: format.fileExtension))
                } else {
                    allReadable = false
                    break
                }
            }
            if allReadable && !reused.isEmpty {
                return reused
            }
        }

        let handler = DocumentFormatRegistry.handler(for: format)
        return try handler.exportPayloads(for: document, quality: quality, fileStore: self)
    }

    func convert(
        document: ScannedDocument,
        to format: DocumentFormat,
        quality: ExportQuality = .standard,
        date: Date = .now
    ) throws -> ConvertedArtifact {
        let payloads = try resolveExportPayloads(
            for: document,
            format: format,
            quality: quality,
            reuseExisting: false
        )

        let safeBase = Self.sanitizedFileStem(document.title)
        let qualitySuffix = quality.rawValue
        let stagingToken = Self.shortID(UUID())
        var stagedWrites: [(tempRelative: String, finalRelative: String, fileName: String, byteSize: Int64)] = []
        stagedWrites.reserveCapacity(payloads.count)

        do {
            for (index, payload) in payloads.enumerated() {
                let pageSuffix = payloads.count == 1 ? "" : "-page-\(index + 1)"
                let fileName = "\(safeBase)-\(qualitySuffix)\(pageSuffix).\(payload.fileExtension)"
                let finalRelative = "\(document.folderRelativePath)/Exports/\(fileName)"
                let tempRelative = "\(document.folderRelativePath)/Exports/.tmp-\(stagingToken)-\(fileName)"
                try writeFile(payload.data, to: tempRelative)
                stagedWrites.append((tempRelative, finalRelative, fileName, Int64(payload.data.count)))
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

    // MARK: - Rename, Append, Edit & Delete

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
                let pageSuffix = artifact.files.count > 1 ? "-page-\(fileIndex + 1)" : ""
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
        return try appendSources(images.map { .image($0) }, to: document, date: date)
    }

    func appendSources(
        _ sources: [ImportedDocumentSource],
        to document: ScannedDocument,
        date: Date = .now
    ) throws -> ScannedDocument {
        guard !sources.isEmpty else { return document }
        var updated = document
        var writtenPaths: [String] = []
        var appendedPageIDs: [UUID] = []
        var nextSequence = updated.pages.count + 1

        do {
            for source in sources {
                switch source {
                case .pdf(let pdfData):
                    guard let pdfDocument = PDFDocument(data: pdfData),
                          !pdfDocument.isLocked,
                          pdfDocument.pageCount > 0 else {
                        throw DocumentFileStoreError.unsupportedFile
                    }
                    let renderedPages = try savePDFPages(
                        from: pdfDocument,
                        into: updated.folderRelativePath,
                        startingSequence: nextSequence
                    )
                    nextSequence += renderedPages.count
                    for page in renderedPages {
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
               let mergedData = try? DocumentImageProcessor.combineToPDF(items: [.pdf(existingPDFData)] + sources) {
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

    func deleteFiles(for artifact: ConvertedArtifact) {
        for file in artifact.files {
            removeFile(at: file.relativePath)
        }
    }

    func deleteDocumentFiles(_ document: ScannedDocument) {
        removeFolderAndPruneParents(at: document.folderRelativePath)
    }

    private func savePDFPages(
        from pdfDocument: PDFDocument,
        into folderRelative: String,
        startingSequence: Int
    ) throws -> [ScannedPage] {
        var pages: [ScannedPage] = []
        pages.reserveCapacity(pdfDocument.pageCount)
        do {
            for index in 0..<pdfDocument.pageCount {
                let page = try autoreleasepool {
                    guard let rendered = DocumentImageProcessor.renderPDFPage(at: index, in: pdfDocument) else {
                        throw DocumentFileStoreError.unsupportedFile
                    }
                    return try saveNewPage(rendered, into: folderRelative, sequence: startingSequence + index)
                }
                pages.append(page)
            }
            return pages
        } catch {
            for page in pages {
                removeFile(at: page.originalRelativePath)
            }
            throw error
        }
    }
}
