import Foundation
import Testing
import UIKit
@testable import BroScanner

@Suite("Document Folders, Batch Operations & Scoped Queries")
struct DocumentFolderTests {
    private func makeIsolatedStore() -> (store: DocumentFileStore, tempDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "bro-scanner-folders-\(UUID().uuidString)", directoryHint: .isDirectory)
        let meta = dir.appending(path: "library.json")
        return (DocumentFileStore(rootDirectory: dir, metadataFileURL: meta, isIsolated: true), dir)
    }

    private func makeSampleImage(color: UIColor = .systemIndigo) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 240, height: 320), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 320))
        }
    }

    @Test("v1 library.json without folders or folderID decodes cleanly into v2 snapshot")
    func legacyV1SnapshotDecodesWithoutFolders() throws {
        let docID = UUID()
        let v1JSON = """
        {
          "version": 1,
          "documents": [
            {
              "id": "\(docID.uuidString)",
              "folderRelativePath": "Scans/2026/12/20261221-doc",
              "title": "Legacy Doc",
              "notes": "",
              "createdAt": "2026-12-21T10:00:00Z",
              "updatedAt": "2026-12-21T10:00:00Z",
              "revision": 1,
              "pages": [],
              "conversions": []
            }
          ]
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(DocumentLibrarySnapshot.self, from: Data(v1JSON.utf8))

        #expect(snapshot.version == 1)
        #expect(snapshot.folders.isEmpty)
        #expect(snapshot.documents.count == 1)
        #expect(snapshot.documents[0].folderID == nil)
    }

    @Test("Orphaned folderID on a document is sanitized to nil on reload")
    @MainActor
    func orphanedFolderIDSanitizedOnReload() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let missingFolderID = UUID()
        let orphanDoc = ScannedDocument(
            id: UUID(),
            folderRelativePath: "Scans/2026/12/orphan",
            folderID: missingFolderID,
            title: "Orphaned Scan",
            notes: "",
            createdAt: Date(),
            updatedAt: Date(),
            revision: 1,
            pages: [],
            conversions: []
        )

        try store.saveSnapshot(DocumentLibrarySnapshot(version: 2, folders: [], documents: [orphanDoc]))
        let library = DocumentLibraryStore(fileStore: store)

        #expect(library.folders.isEmpty)
        #expect(library.documents.count == 1)
        #expect(library.documents[0].folderID == nil)
    }

    @Test("Folder create, rename, add-into-folder, batch move, and batch delete persist across reloads")
    @MainActor
    func folderLifecycleAndBatchOperations() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let receipts = try library.createFolder(name: "  Receipts  ")
        let taxes = try library.createFolder(name: "Taxes")

        #expect(receipts.name == "Receipts")
        #expect(receipts.parentID == nil)
        #expect(library.folders.count == 2)

        try library.renameFolder(id: receipts.id, name: "Expenses")
        #expect(library.folder(id: receipts.id)?.name == "Expenses")

        let docA = try await library.addDocument(images: [makeSampleImage()], title: "Invoice A")
        let docB = try await library.addDocument(images: [makeSampleImage()], title: "Invoice B", folderID: receipts.id)
        let docC = try await library.addDocument(images: [makeSampleImage()], title: "W2 Form")

        #expect(docA.folderID == nil)
        #expect(docB.folderID == receipts.id)
        #expect(library.documentCount(inFolder: receipts.id) == 1)

        try library.moveDocuments([docA.id, docC.id], toFolder: taxes.id)
        #expect(library.documentCount(inFolder: taxes.id) == 2)

        // Move one back to ungrouped (nil)
        try library.moveDocuments([docA.id], toFolder: nil)
        #expect(library.document(id: docA.id)?.folderID == nil)
        #expect(library.documentCount(inFolder: taxes.id) == 1)

        // Unknown folder ID is ignored safely
        try library.moveDocuments([docA.id], toFolder: UUID())
        #expect(library.document(id: docA.id)?.folderID == nil)

        // Verify persistence across reload
        let reloaded = DocumentLibraryStore(fileStore: store)
        #expect(reloaded.folders.count == 2)
        #expect(reloaded.folder(id: receipts.id)?.name == "Expenses")
        #expect(reloaded.document(id: docB.id)?.folderID == receipts.id)
        #expect(reloaded.document(id: docC.id)?.folderID == taxes.id)
        #expect(reloaded.document(id: docA.id)?.folderID == nil)

        // Batch delete removes selected docs
        try reloaded.deleteDocuments([docA.id, docC.id])
        #expect(reloaded.documents.map(\.id) == [docB.id])
    }

    @Test("Deleting a non-empty folder supports both ungrouping and deleting documents with disk cleanup")
    @MainActor
    func deleteNonEmptyFolderModes() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let keepFolder = try library.createFolder(name: "Keep Docs")
        let purgeFolder = try library.createFolder(name: "Purge Docs")

        let keptDoc = try await library.addDocument(images: [makeSampleImage()], title: "Kept", folderID: keepFolder.id)
        let purgedDoc = try await library.addDocument(images: [makeSampleImage()], title: "Purged", folderID: purgeFolder.id)

        // 1. Delete folder while ungrouping its documents
        try library.deleteFolder(id: keepFolder.id, deleteDocuments: false)
        #expect(library.folder(id: keepFolder.id) == nil)
        let afterUngroup = try #require(library.document(id: keptDoc.id))
        #expect(afterUngroup.folderID == nil)
        #expect(store.fileExists(at: try #require(afterUngroup.pages.first).originalRelativePath))

        // 2. Delete folder AND its documents
        let purgedFolderURL = try #require(store.url(for: purgedDoc.folderRelativePath))
        #expect(FileManager.default.fileExists(atPath: purgedFolderURL.path))

        try library.deleteFolder(id: purgeFolder.id, deleteDocuments: true)
        #expect(library.folder(id: purgeFolder.id) == nil)
        #expect(library.document(id: purgedDoc.id) == nil)

        // Wait briefly for detached utility cleanup task to remove the scan bundle from disk.
        for _ in 0..<20 {
            if !FileManager.default.fileExists(atPath: purgedFolderURL.path) { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(!FileManager.default.fileExists(atPath: purgedFolderURL.path))
    }

    @Test("Scoped queries separate root ungrouped docs from folders while root search spans all folders")
    func scopedQueriesAndCrossFolderSearch() {
        let now = Date()
        let receiptsID = UUID()
        let travelID = UUID()

        let folders = [
            DocumentFolder(id: receiptsID, name: "Receipts", createdAt: now, updatedAt: now.addingTimeInterval(10)),
            DocumentFolder(id: travelID, name: "Travel", createdAt: now, updatedAt: now.addingTimeInterval(20))
        ]

        let docs = [
            ScannedDocument(
                id: UUID(),
                folderRelativePath: "Scans/2026/12/1",
                folderID: nil,
                title: "Ungrouped Lease",
                notes: "",
                createdAt: now,
                updatedAt: now,
                revision: 1,
                pages: [],
                conversions: []
            ),
            ScannedDocument(
                id: UUID(),
                folderRelativePath: "Scans/2026/12/2",
                folderID: receiptsID,
                title: "Camera Receipt",
                notes: "Studio gear",
                createdAt: now.addingTimeInterval(30),
                updatedAt: now.addingTimeInterval(30),
                revision: 1,
                pages: [],
                conversions: []
            ),
            ScannedDocument(
                id: UUID(),
                folderRelativePath: "Scans/2026/12/3",
                folderID: travelID,
                title: "Flight Receipt",
                notes: "Tokyo trip",
                createdAt: now.addingTimeInterval(60),
                updatedAt: now.addingTimeInterval(60),
                revision: 1,
                pages: [],
                conversions: []
            )
        ]

        // Root browse returns only ungrouped docs
        let rootBrowse = DocumentLibraryQuery.filterAndSortDocuments(
            docs,
            inFolder: nil,
            searchText: "",
            sortField: .date,
            sortOrder: .descending
        )
        #expect(rootBrowse.map(\.title) == ["Ungrouped Lease"])

        // Root search spans all folders
        let rootSearch = DocumentLibraryQuery.filterAndSortDocuments(
            docs,
            inFolder: nil,
            searchText: "receipt",
            sortField: .name,
            sortOrder: .ascending
        )
        #expect(rootSearch.map(\.title) == ["Camera Receipt", "Flight Receipt"])

        // Inside-folder search respects scope toggle
        let scopedSearch = DocumentLibraryQuery.filterAndSortDocuments(
            docs,
            inFolder: receiptsID,
            searchText: "receipt",
            searchScope: .currentFolder,
            sortField: .name,
            sortOrder: .ascending
        )
        #expect(scopedSearch.map(\.title) == ["Camera Receipt"])

        let globalFromFolderSearch = DocumentLibraryQuery.filterAndSortDocuments(
            docs,
            inFolder: receiptsID,
            searchText: "receipt",
            searchScope: .allDocuments,
            sortField: .name,
            sortOrder: .ascending
        )
        #expect(globalFromFolderSearch.map(\.title) == ["Camera Receipt", "Flight Receipt"])

        // Folder search & sorting
        let matchingFolders = DocumentLibraryQuery.filterAndSortFolders(
            folders,
            searchText: "rec",
            sortField: .name,
            sortOrder: .ascending
        )
        #expect(matchingFolders.map(\.name) == ["Receipts"])

        let sortedByDateDesc = DocumentLibraryQuery.filterAndSortFolders(
            folders,
            searchText: "",
            sortField: .date,
            sortOrder: .descending
        )
        #expect(sortedByDateDesc.map(\.name) == ["Travel", "Receipts"])
    }

    @Test("Descending sorts maintain strict weak ordering on equal timestamps and equal names")
    func strictWeakOrderingWithTies() {
        let sameDate = Date(timeIntervalSince1970: 5_000)

        let tiedDocs = (0..<6).map { _ in
            ScannedDocument(
                id: UUID(),
                folderRelativePath: "Scans/2026/12/tied",
                title: "Duplicate Title",
                notes: "",
                createdAt: sameDate,
                updatedAt: sameDate,
                revision: 1,
                pages: [],
                conversions: []
            )
        }

        let sortedDocsByDateDesc = DocumentLibraryQuery.filterAndSort(
            tiedDocs,
            searchText: "",
            sortField: .date,
            sortOrder: .descending
        )
        let sortedDocsByNameDesc = DocumentLibraryQuery.filterAndSort(
            tiedDocs,
            searchText: "",
            sortField: .name,
            sortOrder: .descending
        )
        let expectedDescIDs = tiedDocs.map(\.id).sorted { $0.uuidString > $1.uuidString }
        #expect(sortedDocsByDateDesc.map(\.id) == expectedDescIDs)
        #expect(sortedDocsByNameDesc.map(\.id) == expectedDescIDs)

        let tiedFolders = (0..<6).map { _ in
            DocumentFolder(
                id: UUID(),
                name: "Same Folder",
                createdAt: sameDate,
                updatedAt: sameDate
            )
        }
        let sortedFoldersDesc = DocumentLibraryQuery.filterAndSortFolders(
            tiedFolders,
            searchText: "",
            sortField: .date,
            sortOrder: .descending
        )
        let expectedFolderDescIDs = tiedFolders.map(\.id).sorted { $0.uuidString > $1.uuidString }
        #expect(sortedFoldersDesc.map(\.id) == expectedFolderDescIDs)
    }

    @Test("Reload deduplicates IDs, sanitizes orphaned/cyclic folder parentIDs, and deleteFolder lifts child folders")
    @MainActor
    func reloadSanitizesParentIDsAndDuplicates() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let parentID = UUID()
        let childID = UUID()
        let selfRefID = UUID()
        let missingParentChildID = UUID()
        let cycleA = UUID()
        let cycleB = UUID()

        let folders = [
            DocumentFolder(id: parentID, name: "Parent"),
            DocumentFolder(id: parentID, name: "Duplicate Parent"),
            DocumentFolder(id: childID, name: "Valid Child", parentID: parentID),
            DocumentFolder(id: selfRefID, name: "Self Ref", parentID: selfRefID),
            DocumentFolder(id: missingParentChildID, name: "Missing Parent", parentID: UUID()),
            DocumentFolder(id: cycleA, name: "Cycle A", parentID: cycleB),
            DocumentFolder(id: cycleB, name: "Cycle B", parentID: cycleA)
        ]

        try store.saveSnapshot(DocumentLibrarySnapshot(version: 2, folders: folders, documents: []))
        let library = DocumentLibraryStore(fileStore: store)

        #expect(library.folders.count == 6)
        #expect(library.folder(id: parentID)?.name == "Parent")
        #expect(library.folder(id: childID)?.parentID == parentID)
        #expect(library.folder(id: selfRefID)?.parentID == nil)
        #expect(library.folder(id: missingParentChildID)?.parentID == nil)
        #expect(library.folder(id: cycleA)?.parentID == nil)

        try library.deleteFolder(id: parentID, deleteDocuments: false)
        #expect(library.folder(id: parentID) == nil)
        #expect(library.folder(id: childID)?.parentID == nil)
    }

    @Test("Concurrent metadata update preserves folderID move and folder helpers report accurate metrics")
    @MainActor
    func concurrentMetadataUpdatePreservesFolderID() async throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = DocumentLibraryStore(fileStore: store)
        let folder = try library.createFolder(name: "   ")
        #expect(folder.name == "Untitled Folder")

        try library.renameFolder(id: folder.id, name: "   ")
        #expect(library.folder(id: folder.id)?.name == "Untitled Folder")
        try library.renameFolder(id: folder.id, name: "Work")

        let doc = try await library.addDocument(images: [makeSampleImage()], title: "Original Title")
        try library.moveDocuments([doc.id], toFolder: folder.id)
        try await library.updateMetadata(documentID: doc.id, title: "Updated Title", notes: "Notes")

        let updated = try #require(library.document(id: doc.id))
        #expect(updated.folderID == folder.id)
        #expect(library.folderName(for: updated) == "Work")
        #expect(library.coverDocuments(inFolder: folder.id, limit: 4).map(\.id) == [doc.id])
        #expect(library.totalBytes(inFolder: folder.id) == updated.totalBytes)
        #expect(library.storageSummary(forFolder: folder.id).documentCount == 1)
    }
}
