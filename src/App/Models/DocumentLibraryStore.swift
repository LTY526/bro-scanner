import Darwin
import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class DocumentLibraryStore {
    let fileStore: DocumentFileStore
    private(set) var folders: [DocumentFolder] = []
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

    func folder(id: UUID) -> DocumentFolder? {
        folders.first { $0.id == id }
    }

    func folderName(for document: ScannedDocument) -> String? {
        guard let folderID = document.folderID else { return nil }
        return folder(id: folderID)?.name
    }

    func documents(inFolder folderID: UUID?) -> [ScannedDocument] {
        documents.filter { $0.folderID == folderID }
    }

    func documentCount(inFolder folderID: UUID) -> Int {
        documents.reduce(0) { $0 + ($1.folderID == folderID ? 1 : 0) }
    }

    func totalBytes(inFolder folderID: UUID) -> Int64 {
        documents.reduce(Int64(0)) { $0 + ($1.folderID == folderID ? $1.totalBytes : 0) }
    }

    func coverDocuments(inFolder folderID: UUID, limit: Int = 4) -> [ScannedDocument] {
        Array(documents.filter { $0.folderID == folderID }.prefix(limit))
    }

    func storageSummary(forFolder folderID: UUID?) -> DocumentStorageSummary {
        guard let folderID else { return storageSummary }
        _ = filesystemRevision
        let scoped = documents(inFolder: folderID)
        let pages = scoped.reduce(0) { $0 + $1.pages.count }
        let conversions = scoped.reduce(0) { $0 + $1.conversions.count }
        let missing = scoped.reduce(0) { $0 + fileStore.missingConversionCount(for: $1) }
        let bytes = scoped.reduce(Int64(0)) { $0 + $1.totalBytes }
        return DocumentStorageSummary(
            documentCount: scoped.count,
            pageCount: pages,
            conversionCount: conversions,
            missingConversionCount: missing,
            totalBytes: bytes
        )
    }

    func reload() {
        let result = fileStore.loadSnapshotWithRecovery()

        var seenFolderIDs: Set<UUID> = []
        var uniqueFolders: [DocumentFolder] = []
        for folder in result.snapshot.folders where seenFolderIDs.insert(folder.id).inserted {
            uniqueFolders.append(folder)
        }

        let validFolderIDs = Set(uniqueFolders.map(\.id))
        var parentByID = Dictionary(uniqueKeysWithValues: uniqueFolders.map { ($0.id, $0.parentID) })
        folders = uniqueFolders
            .map { folder in
                var sanitized = folder
                if let pid = sanitized.parentID {
                    var cursor: UUID? = pid
                    var visited: Set<UUID> = [sanitized.id]
                    var isValidChain = true
                    while let current = cursor {
                        if !validFolderIDs.contains(current) || !visited.insert(current).inserted {
                            isValidChain = false
                            break
                        }
                        cursor = parentByID[current] ?? nil
                    }
                    if !isValidChain {
                        sanitized.parentID = nil
                        parentByID[sanitized.id] = nil
                    }
                }
                return sanitized
            }
            .sorted { $0.updatedAt > $1.updatedAt }

        var seenDocIDs: Set<UUID> = []
        documents = result.snapshot.documents
            .filter { seenDocIDs.insert($0.id).inserted }
            .map { doc in
                var sanitized = doc
                if let fid = sanitized.folderID, !validFolderIDs.contains(fid) {
                    sanitized.folderID = nil
                }
                return sanitized
            }
            .sorted { $0.createdAt > $1.createdAt }
        if let warning = result.recoveryWarning {
            loadRecoveryMessage = warning
        }
        updateEstimatedStorageSummary()
        refreshFolderWatchers()
        scheduleStorageSummaryRefresh()
    }

    @discardableResult
    func createFolder(name: String, parentID: UUID? = nil) throws -> DocumentFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "Untitled Folder" : trimmed
        let validParentID = parentID.flatMap { pid in
            folders.contains(where: { $0.id == pid }) ? pid : nil
        }
        let now = Date()
        let folder = DocumentFolder(
            id: UUID(),
            name: resolvedName,
            parentID: validParentID,
            createdAt: now,
            updatedAt: now
        )
        let previousFolders = folders
        folders.insert(folder, at: 0)
        do {
            try persist()
            return folder
        } catch {
            folders = previousFolders
            throw error
        }
    }

    func renameFolder(id: UUID, name: String) throws {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != folders[index].name else { return }
        let previousFolders = folders
        folders[index].name = trimmed
        folders[index].updatedAt = .now
        do {
            try persist()
        } catch {
            folders = previousFolders
            throw error
        }
    }

    func deleteFolder(id: UUID, deleteDocuments: Bool) throws {
        guard let folderIndex = folders.firstIndex(where: { $0.id == id }) else { return }
        let previousFolders = folders
        let previousDocuments = documents
        let previousWatchedID = activeWatchedDocumentID

        folders.remove(at: folderIndex)

        var removedDocs: [ScannedDocument] = []
        if deleteDocuments {
            removedDocs = documents.filter { $0.folderID == id }
            let removedIDs = Set(removedDocs.map(\.id))
            documents.removeAll { removedIDs.contains($0.id) }
            if let active = activeWatchedDocumentID, removedIDs.contains(active) {
                activeWatchedDocumentID = nil
            }
        } else {
            let now = Date()
            for index in documents.indices where documents[index].folderID == id {
                documents[index].folderID = nil
                documents[index].updatedAt = now
            }
        }

        // Defensively lift any future nested child folders to root if parent is deleted.
        for index in folders.indices where folders[index].parentID == id {
            folders[index].parentID = nil
        }

        do {
            try persist()
        } catch {
            folders = previousFolders
            documents = previousDocuments
            activeWatchedDocumentID = previousWatchedID
            throw error
        }

        if !removedDocs.isEmpty {
            let store = fileStore
            let docsToDelete = removedDocs
            Task.detached(priority: .utility) {
                for doc in docsToDelete {
                    store.deleteDocumentFiles(doc)
                }
            }
        }
    }

    func moveDocuments(_ documentIDs: Set<UUID>, toFolder folderID: UUID?) throws {
        guard !documentIDs.isEmpty else { return }
        if let folderID, !folders.contains(where: { $0.id == folderID }) {
            return
        }

        let previousFolders = folders
        let previousDocuments = documents
        let now = Date()
        var touchedFolderIDs: Set<UUID> = []
        var changed = false

        for index in documents.indices where documentIDs.contains(documents[index].id) {
            let previousFolderID = documents[index].folderID
            guard previousFolderID != folderID else { continue }
            if let previousFolderID { touchedFolderIDs.insert(previousFolderID) }
            if let folderID { touchedFolderIDs.insert(folderID) }
            documents[index].folderID = folderID
            documents[index].updatedAt = now
            changed = true
        }

        guard changed else { return }

        for index in folders.indices where touchedFolderIDs.contains(folders[index].id) {
            folders[index].updatedAt = now
        }

        do {
            try persist()
        } catch {
            folders = previousFolders
            documents = previousDocuments
            throw error
        }
    }

    func deleteDocuments(_ documentIDs: Set<UUID>) throws {
        guard !documentIDs.isEmpty else { return }
        let removedDocs = documents.filter { documentIDs.contains($0.id) }
        guard !removedDocs.isEmpty else { return }

        let previousDocuments = documents
        let previousWatchedID = activeWatchedDocumentID

        documents.removeAll { documentIDs.contains($0.id) }
        if let active = activeWatchedDocumentID, documentIDs.contains(active) {
            activeWatchedDocumentID = nil
        }

        do {
            try persist()
        } catch {
            documents = previousDocuments
            activeWatchedDocumentID = previousWatchedID
            throw error
        }

        let store = fileStore
        Task.detached(priority: .utility) {
            for doc in removedDocs {
                store.deleteDocumentFiles(doc)
            }
        }
    }

    @discardableResult
    func addDocument(
        images: [UIImage],
        title: String? = nil,
        notes: String = "",
        initialFormat: DocumentFormat = .jpeg,
        folderID: UUID? = nil
    ) async throws -> ScannedDocument {
        let store = fileStore
        var created = try await Task.detached(priority: .userInitiated) {
            try store.createDocument(
                images: images,
                title: title,
                notes: notes,
                initialFormat: initialFormat
            )
        }.value
        if let folderID, let folderIndex = folders.firstIndex(where: { $0.id == folderID }) {
            created.folderID = folderID
            folders[folderIndex].updatedAt = .now
        }
        documents.insert(created, at: 0)
        try persist()
        return created
    }

    @discardableResult
    func importPickedFiles(_ files: [PickedDocumentFile], folderID: UUID? = nil) async throws -> ScannedDocument {
        guard !files.isEmpty else {
            throw DocumentFileStoreError.unsupportedFile
        }
        let store = fileStore
        var created = try await Task.detached(priority: .userInitiated) {
            var items: [DocumentImageProcessor.PDFSourceItem] = []
            items.reserveCapacity(files.count)
            var firstBaseName: String?
            var hasPDF = false

            for file in files {
                if firstBaseName == nil {
                    let stem = URL(fileURLWithPath: file.fileName).deletingPathExtension().lastPathComponent
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stem.isEmpty { firstBaseName = stem }
                }
                let classified = try DocumentFileStore.classifyPickedFile(file)
                if case .pdf = classified {
                    hasPDF = true
                }
                items.append(classified)
            }

            if hasPDF {
                let pdfData = try DocumentImageProcessor.combineToPDF(items: items)
                return try store.createDocument(fromPDFData: pdfData, title: firstBaseName)
            } else {
                let images: [UIImage] = items.compactMap { item in
                    if case .image(let image) = item { return image }
                    return nil
                }
                return try store.createDocument(images: images, title: firstBaseName, initialFormat: .jpeg)
            }
        }.value

        if let folderID, let folderIndex = folders.firstIndex(where: { $0.id == folderID }) {
            created.folderID = folderID
            folders[folderIndex].updatedAt = .now
        }
        documents.insert(created, at: 0)
        try persist()
        return created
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
        updated.folderID = documents[liveIndex].folderID
        updated.title = resolvedTitle
        updated.notes = notes
        updated.updatedAt = .now
        documents[liveIndex] = updated
        try persist()
    }

    func appendPages(_ images: [UIImage], to documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        var updated = try await Task.detached(priority: .userInitiated) {
            try store.appendPages(images, to: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.folderID = documents[index].folderID
        documents[index] = updated
        try persist()
    }

    func appendPickedFiles(_ files: [PickedDocumentFile], to documentID: UUID) async throws {
        guard !files.isEmpty else {
            throw DocumentFileStoreError.unsupportedFile
        }
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        var updated = try await Task.detached(priority: .userInitiated) {
            let items = try files.map { try DocumentFileStore.classifyPickedFile($0) }
            return try store.appendItems(items, to: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.folderID = documents[index].folderID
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
        var updated = try await Task.detached(priority: .userInitiated) {
            try store.applyPageEdits(pages, pendingMarkupImages: pendingMarkupImages, to: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.folderID = documents[index].folderID
        documents[index] = updated
        filesystemRevision &+= 1
        try persist()
    }

    func saveNativeMarkupEdit(_ editedImage: UIImage, forPageID pageID: UUID, in documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        var updated = try await Task.detached(priority: .userInitiated) {
            try store.saveNativeMarkupEdit(editedImage, forPageID: pageID, in: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.folderID = documents[index].folderID
        documents[index] = updated
        filesystemRevision &+= 1
        try persist()
    }

    func resetPageToOriginal(pageID: UUID, in documentID: UUID) async throws {
        guard let current = document(id: documentID) else { return }
        let store = fileStore
        var updated = try await Task.detached(priority: .userInitiated) {
            try store.resetPageToOriginal(pageID: pageID, in: current)
        }.value
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        updated.folderID = documents[index].folderID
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
        try fileStore.saveSnapshot(
            DocumentLibrarySnapshot(version: 2, folders: folders, documents: documents)
        )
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
