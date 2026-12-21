import Darwin
import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class DocumentLibraryStore {
    let fileStore: DocumentFileStore
    private(set) var documents: [ScannedDocument] = []
    private(set) var filesystemRevision: Int = 0
    var errorMessage: String?

    @ObservationIgnored private var folderWatchers: [DispatchSourceFileSystemObject] = []

    init(fileStore: DocumentFileStore = .shared) {
        self.fileStore = fileStore
        reload()
    }

    deinit {
        for watcher in folderWatchers {
            watcher.cancel()
        }
    }

    var storageSummary: DocumentStorageSummary {
        _ = filesystemRevision
        return fileStore.storageSummary(for: documents)
    }

    func verifyFilesOnDisk() {
        filesystemRevision &+= 1
        refreshFolderWatchers()
    }

    func fileStatus(for artifact: ConvertedArtifact) -> ArtifactFileStatus {
        _ = filesystemRevision
        return fileStore.fileStatus(for: artifact)
    }

    func missingConversionCount(for document: ScannedDocument) -> Int {
        _ = filesystemRevision
        return fileStore.missingConversionCount(for: document)
    }

    func missingSourcePageCount(for document: ScannedDocument) -> Int {
        _ = filesystemRevision
        return fileStore.missingSourcePageCount(for: document)
    }

    func document(id: UUID) -> ScannedDocument? {
        documents.first { $0.id == id }
    }

    func reload() {
        do {
            let snapshot = try fileStore.loadSnapshot()
            documents = snapshot.documents.sorted { $0.createdAt > $1.createdAt }
            refreshFolderWatchers()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func addDocument(
        images: [UIImage],
        title: String? = nil,
        notes: String = "",
        initialFormat: DocumentFormat = .jpeg
    ) throws -> ScannedDocument {
        let created = try fileStore.createDocument(
            images: images,
            title: title,
            notes: notes,
            initialFormat: initialFormat
        )
        documents.insert(created, at: 0)
        try persist()
        return created
    }

    @discardableResult
    func importPickedFiles(_ files: [PickedDocumentFile]) throws -> ScannedDocument {
        var images: [UIImage] = []
        var firstBaseName: String?

        for file in files {
            if firstBaseName == nil {
                let stem = URL(fileURLWithPath: file.fileName).deletingPathExtension().lastPathComponent
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !stem.isEmpty { firstBaseName = stem }
            }
            let isPDF = file.contentType?.conforms(to: .pdf) == true
                || file.fileName.lowercased().hasSuffix(".pdf")
                || file.data.starts(with: Data("%PDF".utf8))
            if isPDF {
                let pdfPages = DocumentImageProcessor.renderPDFPages(from: file.data)
                images.append(contentsOf: pdfPages)
            } else if let image = UIImage(data: file.data) {
                images.append(image)
            }
        }

        guard !images.isEmpty else {
            throw DocumentFileStoreError.unsupportedFile
        }
        return try addDocument(images: images, title: firstBaseName)
    }

    func updateMetadata(documentID: UUID, title: String, notes: String) throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        documents[index].title = cleanedTitle.isEmpty ? documents[index].title : cleanedTitle
        documents[index].notes = notes
        documents[index].updatedAt = .now
        try persist()
    }

    func appendPages(_ images: [UIImage], to documentID: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = try fileStore.appendPages(images, to: documents[index])
        try persist()
    }

    func savePageEdits(_ pages: [ScannedPage], for documentID: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = try fileStore.applyPageEdits(pages, to: documents[index])
        try persist()
    }

    func saveNativeMarkupEdit(_ editedImage: UIImage, forPageID pageID: UUID, in documentID: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = try fileStore.saveNativeMarkupEdit(editedImage, forPageID: pageID, in: documents[index])
        filesystemRevision &+= 1
        try persist()
    }

    func resetPageToOriginal(pageID: UUID, in documentID: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = try fileStore.resetPageToOriginal(pageID: pageID, in: documents[index])
        filesystemRevision &+= 1
        try persist()
    }

    @discardableResult
    func convert(documentID: UUID, to format: DocumentFormat, quality: ExportQuality = .standard) throws -> ConvertedArtifact? {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return nil }
        let document = documents[index]
        let artifact = try fileStore.convert(document: document, to: format, quality: quality)
        documents[index].conversions.removeAll { $0.format == format && $0.quality == quality }
        documents[index].conversions.insert(artifact, at: 0)
        documents[index].updatedAt = .now
        try persist()
        return artifact
    }

    func deleteConversion(artifactID: UUID, from documentID: UUID) throws {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              let artIndex = documents[docIndex].conversions.firstIndex(where: { $0.id == artifactID }) else {
            return
        }
        let removed = documents[docIndex].conversions.remove(at: artIndex)
        fileStore.deleteFiles(for: removed)
        documents[docIndex].updatedAt = .now
        try persist()
    }

    func deleteDocument(id: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        let removed = documents.remove(at: index)
        fileStore.deleteDocumentFiles(removed)
        try persist()
    }

    private func persist() throws {
        try fileStore.saveSnapshot(DocumentLibrarySnapshot(version: 1, documents: documents))
        refreshFolderWatchers()
    }

    private func refreshFolderWatchers() {
        for watcher in folderWatchers {
            watcher.cancel()
        }
        folderWatchers.removeAll()

        guard !fileStore.isIsolated else { return }

        // Cap watched descriptors to stay well within iOS per-process file descriptor limits.
        let dirs = Array(fileStore.watchedDirectories(for: documents).prefix(48))
        for dir in dirs {
            let fd = open(dir.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .revoke],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.filesystemRevision &+= 1
                }
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            folderWatchers.append(source)
        }
    }
}
