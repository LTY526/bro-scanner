import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers

struct ExportedPayload: Sendable {
    let data: Data
    let fileExtension: String
}

enum ImportedDocumentSource: Sendable {
    case pdf(Data)
    case image(UIImage)
}

protocol DocumentFormatHandler: Sendable {
    var format: DocumentFormat { get }

    /// Returns whether this handler recognizes the picked file as its format.
    func canImport(_ file: PickedDocumentFile) -> Bool

    /// Validates and extracts an importable source from the picked file.
    func importFile(_ file: PickedDocumentFile) throws -> ImportedDocumentSource

    /// Produces exported file payload(s) for a document at the requested quality.
    func exportPayloads(
        for document: ScannedDocument,
        quality: ExportQuality,
        fileStore: DocumentFileStore
    ) throws -> [ExportedPayload]
}

struct PDFDocumentHandler: DocumentFormatHandler {
    let format: DocumentFormat = .pdf

    func canImport(_ file: PickedDocumentFile) -> Bool {
        if let contentType = file.contentType {
            let isPDFOrGeneric = contentType.conforms(to: .pdf)
                || contentType == .data
                || contentType == .item
            guard isPDFOrGeneric else { return false }
        }
        return file.contentType?.conforms(to: .pdf) == true
            || file.fileName.lowercased().hasSuffix(".pdf")
            || file.data.starts(with: Data("%PDF".utf8))
    }

    func importFile(_ file: PickedDocumentFile) throws -> ImportedDocumentSource {
        guard let pdfDocument = PDFDocument(data: file.data),
              !pdfDocument.isLocked,
              pdfDocument.pageCount > 0 else {
            throw DocumentFileStoreError.unsupportedFile
        }
        return .pdf(file.data)
    }

    func exportPayloads(
        for document: ScannedDocument,
        quality: ExportQuality,
        fileStore: DocumentFileStore
    ) throws -> [ExportedPayload] {
        if document.hasUnmodifiedSourcePDF,
           let sourcePDFPath = document.sourcePDFRelativePath,
           let sourcePDFURL = fileStore.url(for: sourcePDFPath),
           let originalData = try? Data(contentsOf: sourcePDFURL),
           !originalData.isEmpty {
            return [ExportedPayload(data: originalData, fileExtension: format.fileExtension)]
        }

        let pageImages = try fileStore.loadPageImages(for: document)
        let pdfData = try DocumentImageProcessor.renderPDF(images: pageImages, quality: quality)
        return [ExportedPayload(data: pdfData, fileExtension: format.fileExtension)]
    }
}

struct JPEGDocumentHandler: DocumentFormatHandler {
    let format: DocumentFormat = .jpeg

    func canImport(_ file: PickedDocumentFile) -> Bool {
        if let contentType = file.contentType {
            let isImageOrGeneric = contentType.conforms(to: .image)
                || contentType == .data
                || contentType == .item
            guard isImageOrGeneric else { return false }
        }
        return !file.data.isEmpty
    }

    func importFile(_ file: PickedDocumentFile) throws -> ImportedDocumentSource {
        guard let image = UIImage(data: file.data),
              image.size.width > 0,
              image.size.height > 0 else {
            throw DocumentFileStoreError.unsupportedFile
        }
        return .image(image)
    }

    func exportPayloads(
        for document: ScannedDocument,
        quality: ExportQuality,
        fileStore: DocumentFileStore
    ) throws -> [ExportedPayload] {
        let pageImages = try fileStore.loadPageImages(for: document)
        return try pageImages.map { image in
            try autoreleasepool {
                let data = try DocumentImageProcessor.encodeImage(image, format: .jpeg, quality: quality)
                return ExportedPayload(data: data, fileExtension: format.fileExtension)
            }
        }
    }
}

enum DocumentFormatRegistry {
    /// Ordered by import detection priority (PDF before generic image fallback).
    static let handlers: [any DocumentFormatHandler] = [
        PDFDocumentHandler(),
        JPEGDocumentHandler()
    ]

    static func handler(for format: DocumentFormat) -> any DocumentFormatHandler {
        switch format {
        case .pdf:
            PDFDocumentHandler()
        case .jpeg:
            JPEGDocumentHandler()
        }
    }

    static func classify(_ file: PickedDocumentFile) throws -> ImportedDocumentSource {
        for handler in handlers where handler.canImport(file) {
            return try handler.importFile(file)
        }
        throw DocumentFileStoreError.unsupportedFile
    }
}
