import Foundation
import UIKit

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

    // MARK: - Path Safety & Existence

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

    func fileURLs(for artifacts: [ConvertedArtifact]) -> [URL] {
        artifacts.flatMap { artifact in
            artifact.files.compactMap { file in
                guard fileExists(at: file.relativePath) else { return nil }
                return url(for: file.relativePath)
            }
        }
    }

    // MARK: - Snapshot Persistence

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

    // MARK: - Storage Summary & Watchers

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

    // MARK: - Internal I/O & Naming Helpers

    func loadPageImages(for document: ScannedDocument) throws -> [UIImage] {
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

    func saveNewPage(_ image: UIImage, into folderRelative: String, sequence: Int) throws -> ScannedPage {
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

    func writeFile(_ data: Data, to relativePath: String) throws {
        guard let destinationURL = url(for: relativePath) else {
            throw DocumentFileStoreError.invalidPath
        }
        let directory = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: destinationURL, options: [.atomic])
    }

    func removeFile(at relativePath: String) {
        guard let fileURL = url(for: relativePath) else { return }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    func removeFolderAndPruneParents(at folderRelativePath: String) {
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

    static func shortID(_ id: UUID) -> String {
        String(id.uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8))
    }
}
