import Foundation
import PhotosUI
import SwiftUI
import UIKit

enum DocumentImportPayload: Sendable {
    case pdf(Data)
    case images([UIImage])

    var defaultFormat: DocumentFormat {
        switch self {
        case .pdf: .pdf
        case .images: .jpeg
        }
    }
}

struct PreparedDocumentImport: Sendable {
    let payload: DocumentImportPayload
    let title: String?

    var initialFormat: DocumentFormat {
        payload.defaultFormat
    }
}

enum DocumentImportPipeline {
    static func classifyAll(_ files: [PickedDocumentFile]) throws -> [ImportedDocumentSource] {
        guard !files.isEmpty else {
            throw DocumentFileStoreError.unsupportedFile
        }
        return try files.map { try DocumentFormatRegistry.classify($0) }
    }

    static func prepare(files: [PickedDocumentFile]) throws -> PreparedDocumentImport {
        let sources = try classifyAll(files)
        let firstBaseName = firstValidTitle(in: files)

        let containsPDF = sources.contains { source in
            if case .pdf = source { return true }
            return false
        }

        if containsPDF {
            let pdfData = try DocumentImageProcessor.combineToPDF(items: sources)
            return PreparedDocumentImport(payload: .pdf(pdfData), title: firstBaseName)
        }

        let images: [UIImage] = sources.compactMap { source in
            if case .image(let image) = source { return image }
            return nil
        }
        guard !images.isEmpty else {
            throw DocumentFileStoreError.unsupportedFile
        }
        return PreparedDocumentImport(payload: .images(images), title: firstBaseName)
    }

    static func loadImages(from items: [PhotosPickerItem]) async -> [UIImage] {
        var images: [UIImage] = []
        images.reserveCapacity(items.count)
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               image.size.width > 0,
               image.size.height > 0 {
                images.append(image)
            }
        }
        return images
    }

    private static func firstValidTitle(in files: [PickedDocumentFile]) -> String? {
        for file in files {
            let stem = URL(fileURLWithPath: file.fileName)
                .deletingPathExtension()
                .lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !stem.isEmpty {
                return stem
            }
        }
        return nil
    }
}
