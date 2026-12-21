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
    private(set) var storageSummary: DocumentStorageSummary = .empty
    private(set) var filesystemRevision: Int = 0
    var loadRecoveryMessage: String?
    var errorMessage: String?

    @ObservationIgnored private var activeWatchedDocumentID: UUID?
    @ObservationIgnored private var folderWatchers: [DispatchSourceFileSystemObject] = []
    @ObservationIgnored private var summaryRefreshTask: Task<Void, Never>?

    init(fileStore: DocumentFileStore = .shared) {
        self.fileStore = fileStore
        reload()
    }

    deinit {
        summaryRefreshTask?.cancel()
        for watcher in folderWatchers {
            watcher.cancel()
        }
    }

    var activeWatcherCount: Int {
        folderWatchers.count
    }

    func setActiveWatchedDocument(_ documentID: UUID?) {
        guard activeWatchedDocumentID != documentID else { return }
        activeWatchedDocumentID = documentID
        refreshFolderWatchers()
    }

    func verifyFilesOnDisk() {
        filesystemRevision &+= 1
        refreshFolderWatchers()
        scheduleStorageSummaryRefresh()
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
        let result = fileStore.loadSnapshotWithRecovery()
        documents = result.snapshot.documents.sorted { $0.createdAt > $1.createdAt }
        if let warning = result.recoveryWarning {
            loadRecoveryMessage = warning
        }
        updateEstimatedStorageSummary()
        refreshFolderWatchers()
        scheduleStorageSummaryRefresh()
    }

    @discardableResult
    func addDocument(
        images: [UIImage],
        title: String? = nil,
        notes: String = "",
        initialFormat: DocumentFormat = .jpeg
    ) async throws -> ScannedDocument {
        let store = fileStore
        let created = try await Task.detached(priority: .userInitiated) {
            try store.createDocument(
                images: images,
                title: title,
                notes: notes,
                initialFormat: initialFormat
            )
        }.value
        documents.insert(created, at: 0)
        try persist()
        return created
    }

    @discardableResult
    func importPickedFiles(_ files: [PickedDocumentFile]) async throws -> ScannedDocument {
        let extracted: (images: [UIImage], title: String?) = try await Task.detached(priority: .userInitiated) {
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
            return (images, firstBaseName)
        }.value

        return try await addDocument(images: extracted.images, title: extracted.title)
    }

    func updateMetadata(documentID: UUID, title: String, notes: String) async throws {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        let current = documents[index]
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanedTitle.isEmpty ? current.title : cleanedTitle
        let titleChanged = resolvedTitle != current.title

        var updated = current
        if titleChanged {
            let store = fileStore
            updated = await Task.detached(priority: .userInitiated) {
                store.renameExportFiles(for: current, to: resolvedTitle)
            }.value
        }

        guard let liveIndex = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.title = resolvedTitle
        updated.notes = notes
        updated.updatedAt = .now
        documents[liveIndex] = updated
        try persist()
    }

    func appendPages(_ images: [UIImage], to documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        let updated = try await Task.detached(priority: .userInitiated) {
            try store.appendPages(images, to: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = updated
        try persist()
    }

    func savePageEdits(
        _ pages: [ScannedPage],
        pendingMarkupImages: [UUID: UIImage] = [:],
        for documentID: UUID
    ) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        let updated = try await Task.detached(priority: .userInitiated) {
            try store.applyPageEdits(pages, pendingMarkupImages: pendingMarkupImages, to: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = updated
        filesystemRevision &+= 1
        try persist()
    }

    func saveNativeMarkupEdit(_ editedImage: UIImage, forPageID pageID: UUID, in documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        let updated = try await Task.detached(priority: .userInitiated) {
            try store.saveNativeMarkupEdit(editedImage, forPageID: pageID, in: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = updated
        filesystemRevision &+= 1
        try persist()
    }

    func resetPageToOriginal(pageID: UUID, in documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        let updated = try await Task.detached(priority: .userInitiated) {
            try store.resetPageToOriginal(pageID: pageID, in: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index] = updated
        filesystemRevision &+= 1
        try persist()
    }

    @discardableResult
    func convert(documentID: UUID, to format: DocumentFormat, quality: ExportQuality = .standard) async throws -> ConvertedArtifact? {
        guard let current = document(id: documentID) else { return nil }
        let store = fileStore
        let artifact = try await Task.detached(priority: .userInitiated) {
            try store.convert(document: current, to: format, quality: quality)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return nil }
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
        let store = fileStore
        Task.detached(priority: .utility) {
            store.deleteFiles(for: removed)
        }
        documents[docIndex].updatedAt = .now
        try persist()
    }

    func deleteDocument(id: UUID) throws {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        let removed = documents.remove(at: index)
        if activeWatchedDocumentID == id {
            activeWatchedDocumentID = nil
        }
        let store = fileStore
        Task.detached(priority: .utility) {
            store.deleteDocumentFiles(removed)
        }
        try persist()
    }

    private func persist() throws {
        try fileStore.saveSnapshot(DocumentLibrarySnapshot(version: 1, documents: documents))
        updateEstimatedStorageSummary()
        refreshFolderWatchers()
        scheduleStorageSummaryRefresh()
    }

    private func updateEstimatedStorageSummary() {
        let docs = documents
        let pages = docs.reduce(0) { $0 + $1.pages.count }
        let conversions = docs.reduce(0) { $0 + $1.conversions.count }
        let missing = docs.reduce(0) { $0 + fileStore.missingConversionCount(for: $1) }
        let estimatedBytes = docs.reduce(Int64(0)) { $0 + $1.totalBytes }
        storageSummary = DocumentStorageSummary(
            documentCount: docs.count,
            pageCount: pages,
            conversionCount: conversions,
            missingConversionCount: missing,
            totalBytes: estimatedBytes
        )
    }

    private func scheduleStorageSummaryRefresh() {
        summaryRefreshTask?.cancel()
        let docs = documents
        let store = fileStore
        summaryRefreshTask = Task.detached(priority: .utility) { [weak self] in
            let computed = store.storageSummary(for: docs)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.storageSummary = computed
            }
        }
    }

    private func refreshFolderWatchers() {
        for watcher in folderWatchers {
            watcher.cancel()
        }
        folderWatchers.removeAll()

        guard !fileStore.isIsolated else { return }

        let activeDoc = activeWatchedDocumentID.flatMap { document(id: $0) }
        let dirs = fileStore.watchedDirectories(for: activeDoc)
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
                    self?.scheduleStorageSummaryRefresh()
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
