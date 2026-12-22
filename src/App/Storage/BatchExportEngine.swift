import Foundation
import UIKit

enum BatchExportFormatOption: String, CaseIterable, Identifiable, Equatable, Sendable {
    case original
    case pdf
    case jpeg

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: "Original"
        case .pdf: "PDF"
        case .jpeg: "JPEG"
        }
    }

    var systemImage: String {
        switch self {
        case .original: "sparkles"
        case .pdf: "doc.richtext.fill"
        case .jpeg: "photo.fill"
        }
    }

    func resolvedFormat(for document: ScannedDocument) -> DocumentFormat {
        switch self {
        case .original: document.preferredOriginalFormat
        case .pdf: .pdf
        case .jpeg: .jpeg
        }
    }
}

enum BatchExportDeliveryMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case individualFiles
    case zipArchive

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .individualFiles: "Individual Files"
        case .zipArchive: "ZIP Archive"
        }
    }

    var systemImage: String {
        switch self {
        case .individualFiles: "doc.on.doc"
        case .zipArchive: "archivebox"
        }
    }
}

struct BatchExportDocumentOverride: Equatable, Hashable, Sendable {
    var format: DocumentFormat?
    var quality: ExportQuality?

    var isEmpty: Bool {
        format == nil && quality == nil
    }
}

struct BatchExportDocumentItem: Identifiable, Equatable, Sendable {
    let document: ScannedDocument
    let folderID: UUID?
    let folderName: String?

    var id: UUID { document.id }
}

struct BatchExportResolvedItem: Identifiable, Equatable, Sendable {
    let document: ScannedDocument
    let folderID: UUID?
    let folderName: String?
    let format: DocumentFormat
    let quality: ExportQuality

    var id: UUID { document.id }
}

struct BatchExportProgress: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case preparing(documentTitle: String)
        case archiving
    }

    let completedCount: Int
    let totalCount: Int
    let phase: Phase

    var statusLabel: String {
        switch phase {
        case .preparing(let title):
            "Preparing \(min(completedCount + 1, max(1, totalCount))) of \(totalCount): \(title)"
        case .archiving:
            "Creating ZIP archive…"
        }
    }
}

struct BatchExportResult: Equatable, Sendable {
    let urls: [URL]
    let stagingDirectory: URL
    let exportedFileCount: Int
    let totalBytes: Int64
}

enum BatchExportError: LocalizedError, Equatable {
    case emptySelection
    case documentExportFailed(title: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .emptySelection:
            "Select at least one document to export."
        case .documentExportFailed(let title, let reason):
            "Couldn’t export “\(title)”: \(reason)"
        }
    }
}

enum BatchExportEngine {
    static func resolveItems(
        selectedFolderIDs: Set<UUID>,
        selectedDocumentIDs: Set<UUID>,
        folders: [DocumentFolder],
        allFolders: [DocumentFolder]? = nil,
        documents: [ScannedDocument]
    ) -> [BatchExportDocumentItem] {
        let lookupFolders = allFolders ?? folders
        let folderByID = Dictionary(lookupFolders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seenDocIDs: Set<UUID> = []
        var items: [BatchExportDocumentItem] = []

        // Expand selected folders first in their display order.
        for folder in folders where selectedFolderIDs.contains(folder.id) {
            let folderDocs = documents.filter { $0.folderID == folder.id }
            for doc in folderDocs where seenDocIDs.insert(doc.id).inserted {
                items.append(
                    BatchExportDocumentItem(
                        document: doc,
                        folderID: folder.id,
                        folderName: folder.name
                    )
                )
            }
        }

        // Then include any individually selected documents not already included via a folder.
        for doc in documents where selectedDocumentIDs.contains(doc.id) {
            guard seenDocIDs.insert(doc.id).inserted else { continue }
            let folderName = doc.folderID.flatMap { folderByID[$0]?.name }
            items.append(
                BatchExportDocumentItem(
                    document: doc,
                    folderID: doc.folderID,
                    folderName: folderName
                )
            )
        }

        return items
    }

    static func resolveFormat(
        for document: ScannedDocument,
        defaultFormat: BatchExportFormatOption,
        override: BatchExportDocumentOverride?
    ) -> DocumentFormat {
        override?.format ?? defaultFormat.resolvedFormat(for: document)
    }

    static func resolveQuality(
        defaultQuality: ExportQuality,
        override: BatchExportDocumentOverride?
    ) -> ExportQuality {
        override?.quality ?? defaultQuality
    }

    static func defaultArchiveName(
        items: [BatchExportDocumentItem],
        date: Date = .now,
        calendar: Calendar = .current
    ) -> String {
        // Use the folder's name only when every exported document belongs to that single folder.
        let distinctFolderIDs = Set(items.map(\.folderID))
        if distinctFolderIDs.count == 1,
           let onlyFolderID = distinctFolderIDs.first,
           onlyFolderID != nil,
           let folderName = items.first?.folderName {
            let cleaned = sanitizedFolderComponent(folderName)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let stamp = String(
            format: "%04d-%02d-%02d",
            c.year ?? 2026,
            c.month ?? 1,
            c.day ?? 1
        )
        return "bro-scanner-export-\(stamp)"
    }

    static func pruneStaleStagingDirectories(olderThan maxAge: TimeInterval = 3600) {
        let fm = FileManager.default
        let tempRoot = URL.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(
            at: tempRoot,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let cutoff = Date().addingTimeInterval(-maxAge)
        for url in entries where url.lastPathComponent.hasPrefix("bro-scanner-batch-export-") {
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]),
                  values.isDirectory == true,
                  let modified = values.contentModificationDate,
                  modified < cutoff else {
                continue
            }
            try? fm.removeItem(at: url)
        }
    }

    static func execute(
        items: [BatchExportResolvedItem],
        deliveryMode: BatchExportDeliveryMode,
        archiveName: String = "",
        fileStore: DocumentFileStore,
        onProgress: (@Sendable (BatchExportProgress) -> Void)? = nil
    ) throws -> BatchExportResult {
        guard !items.isEmpty else {
            throw BatchExportError.emptySelection
        }

        pruneStaleStagingDirectories()

        let stagingDirectory = URL.temporaryDirectory
            .appending(path: "bro-scanner-batch-export-\(UUID().uuidString)", directoryHint: .isDirectory)
            .standardizedFileURL

        let fm = FileManager.default
        try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        do {
            // Assign unique folder directory names per folderID for ZIP organization.
            var folderDirectoryByID: [UUID: String] = [:]
            var usedFolderNames: Set<String> = []
            for item in items {
                guard let folderID = item.folderID,
                      let rawName = item.folderName,
                      folderDirectoryByID[folderID] == nil else {
                    continue
                }
                let base = sanitizedFolderComponent(rawName)
                let resolved = uniqueComponent(base: base, used: &usedFolderNames, separator: " ")
                folderDirectoryByID[folderID] = resolved
            }

            // Track used filenames per directory scope. For ZIP archives, reserve top-level
            // folder names in the root scope so root filenames cannot collide with folder paths.
            var usedNamesByScope: [String: Set<String>] = [:]
            if deliveryMode == .zipArchive && !usedFolderNames.isEmpty {
                usedNamesByScope[""] = usedFolderNames
            }
            var individualURLs: [URL] = []
            var zipEntries: [ZipArchiveEntry] = []
            var exportedFileCount = 0
            var totalBytes: Int64 = 0

            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                onProgress?(
                    BatchExportProgress(
                        completedCount: index,
                        totalCount: items.count,
                        phase: .preparing(documentTitle: item.document.title)
                    )
                )

                let payloads: [ExportedPayload]
                do {
                    payloads = try fileStore.resolveExportPayloads(
                        for: item.document,
                        format: item.format,
                        quality: item.quality,
                        reuseExisting: true
                    )
                } catch {
                    throw BatchExportError.documentExportFailed(
                        title: item.document.title,
                        reason: error.localizedDescription
                    )
                }

                let scopeKey: String
                switch deliveryMode {
                case .individualFiles:
                    scopeKey = ""
                case .zipArchive:
                    scopeKey = item.folderID.flatMap { folderDirectoryByID[$0] } ?? ""
                }

                let baseStem = DocumentFileStore.sanitizedFileStem(item.document.title)
                let ext = item.format.fileExtension
                var scopeUsed = usedNamesByScope[scopeKey, default: []]
                let fileNames = allocateFileNames(
                    baseStem: baseStem,
                    fileExtension: ext,
                    count: payloads.count,
                    usedNames: &scopeUsed
                )
                usedNamesByScope[scopeKey] = scopeUsed

                for (payloadIndex, payload) in payloads.enumerated() {
                    let fileName = fileNames[payloadIndex]
                    exportedFileCount += 1

                    switch deliveryMode {
                    case .individualFiles:
                        let destURL = stagingDirectory.appending(path: fileName)
                        try payload.data.write(to: destURL, options: [.atomic])
                        individualURLs.append(destURL)
                        totalBytes += Int64(payload.data.count)

                    case .zipArchive:
                        let entryPath = scopeKey.isEmpty ? fileName : "\(scopeKey)/\(fileName)"
                        zipEntries.append(
                            ZipArchiveEntry(
                                path: entryPath,
                                data: payload.data,
                                modifiedAt: item.document.updatedAt
                            )
                        )
                    }
                }
            }

            switch deliveryMode {
            case .individualFiles:
                return BatchExportResult(
                    urls: individualURLs,
                    stagingDirectory: stagingDirectory,
                    exportedFileCount: exportedFileCount,
                    totalBytes: totalBytes
                )

            case .zipArchive:
                try Task.checkCancellation()
                onProgress?(
                    BatchExportProgress(
                        completedCount: items.count,
                        totalCount: items.count,
                        phase: .archiving
                    )
                )
                let cleanedName = sanitizedArchiveStem(archiveName)
                let zipURL = stagingDirectory.appending(path: "\(cleanedName).zip")
                let zipBytes = try ZipArchiveWriter.writeArchive(entries: zipEntries, to: zipURL)
                return BatchExportResult(
                    urls: [zipURL],
                    stagingDirectory: stagingDirectory,
                    exportedFileCount: exportedFileCount,
                    totalBytes: zipBytes
                )
            }
        } catch {
            try? fm.removeItem(at: stagingDirectory)
            throw error
        }
    }

    private static func allocateFileNames(
        baseStem: String,
        fileExtension: String,
        count: Int,
        usedNames: inout Set<String>
    ) -> [String] {
        var suffixIndex = 1
        while true {
            let stem = suffixIndex == 1 ? baseStem : "\(baseStem)-\(suffixIndex)"
            let candidates: [String]
            if count == 1 {
                candidates = ["\(stem).\(fileExtension)"]
            } else {
                candidates = (1...count).map { "\(stem)-page-\($0).\(fileExtension)" }
            }
            let lowerCandidates = candidates.map { $0.lowercased() }
            if lowerCandidates.allSatisfy({ !usedNames.contains($0) }) {
                for lowered in lowerCandidates {
                    usedNames.insert(lowered)
                }
                return candidates
            }
            suffixIndex += 1
        }
    }

    static func sanitizedFolderComponent(_ rawName: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:\0").union(.controlCharacters)
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
        let replaced = rawName
            .unicodeScalars
            .map { forbidden.contains($0) ? Character("-") : Character($0) }
        let cleaned = String(replaced)
            .trimmingCharacters(in: trimSet)
        let truncated = String(cleaned.prefix(64))
            .trimmingCharacters(in: trimSet)
        return truncated.isEmpty ? "Folder" : truncated
    }

    static func sanitizedArchiveStem(_ rawName: String) -> String {
        var trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(".zip") {
            trimmed = String(trimmed.dropLast(4))
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let hasValidChars = trimmed.unicodeScalars.contains { allowed.contains($0) && !CharacterSet.whitespaces.contains($0) }
        guard hasValidChars else {
            return "bro-scanner-export"
        }
        return DocumentFileStore.sanitizedFileStem(trimmed)
    }

    private static func uniqueComponent(base: String, used: inout Set<String>, separator: String) -> String {
        var candidate = base
        var counter = 2
        while !used.insert(candidate.lowercased()).inserted {
            candidate = "\(base)\(separator)(\(counter))"
            counter += 1
        }
        return candidate
    }
}
