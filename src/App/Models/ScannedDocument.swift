import Foundation
import UniformTypeIdentifiers

enum DocumentFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case jpeg
    case pdf

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: "JPEG"
        case .pdf: "PDF"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .pdf: "pdf"
        }
    }

    var subtitle: String {
        switch self {
        case .jpeg: "Standard image format"
        case .pdf: "Multi-page document"
        }
    }

    var systemImage: String {
        switch self {
        case .jpeg: "photo.fill"
        case .pdf: "doc.richtext.fill"
        }
    }

    var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .pdf: .pdf
        }
    }
}

enum ExportQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case high
    case standard
    case compact

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .high: "High"
        case .standard: "Standard"
        case .compact: "Compact"
        }
    }

    var compressionQuality: CGFloat {
        switch self {
        case .high: 0.92
        case .standard: 0.78
        case .compact: 0.55
        }
    }

    var maxPixelDimension: CGFloat {
        switch self {
        case .high: 3000
        case .standard: 2048
        case .compact: 1400
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "high":
            self = .high
        case "compact":
            self = .compact
        case "standard", "balanced":
            self = .standard
        default:
            self = .standard
        }
    }
}

enum PageFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case enhanced
    case grayscale
    case blackAndWhite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: "Original"
        case .enhanced: "Enhanced"
        case .grayscale: "Grayscale"
        case .blackAndWhite: "B&W Doc"
        }
    }

    var systemImage: String {
        switch self {
        case .original: "photo"
        case .enhanced: "wand.and.stars"
        case .grayscale: "circle.lefthalf.filled"
        case .blackAndWhite: "doc.plaintext"
        }
    }
}

struct NormalizedCropRect: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let full = NormalizedCropRect(x: 0, y: 0, width: 1, height: 1)

    var isFull: Bool {
        x <= 0.005 && y <= 0.005 && width >= 0.99 && height >= 0.99
    }

    func clamped() -> NormalizedCropRect {
        let clampedX = min(max(x, 0), 0.9)
        let clampedY = min(max(y, 0), 0.9)
        let clampedW = min(max(width, 0.1), 1.0 - clampedX)
        let clampedH = min(max(height, 0.1), 1.0 - clampedY)
        return NormalizedCropRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }
}

struct PageEditSpec: Codable, Equatable, Hashable, Sendable {
    var rotationSteps: Int = 0
    var filter: PageFilter = .original
    var cropRect: NormalizedCropRect? = nil

    var normalizedRotationSteps: Int {
        ((rotationSteps % 4) + 4) % 4
    }

    var isDefault: Bool {
        normalizedRotationSteps == 0 && filter == .original && (cropRect?.isFull ?? true)
    }
}

struct ScannedPage: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var originalRelativePath: String
    var renderedRelativePath: String
    var markupRelativePath: String? = nil
    var edit: PageEditSpec
    var byteSize: Int64
    var pixelWidth: Int
    var pixelHeight: Int

    var hasCustomRender: Bool {
        markupRelativePath != nil || renderedRelativePath != originalRelativePath || !edit.isDefault
    }
}

struct StoredFileRef: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var relativePath: String
    var fileName: String
    var byteSize: Int64
}

enum ArtifactFileStatus: Equatable, Sendable {
    case available
    case partiallyMissing(existing: Int, total: Int)
    case missing

    var isAvailable: Bool {
        self == .available
    }

    var badgeText: String? {
        switch self {
        case .available:
            nil
        case .partiallyMissing(let existing, let total):
            "\(total - existing) of \(total) missing"
        case .missing:
            "Missing in Files"
        }
    }
}

struct ConvertedArtifact: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var format: DocumentFormat
    var quality: ExportQuality
    var files: [StoredFileRef]
    var createdAt: Date
    var sourceRevision: Int

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.byteSize }
    }

    var fileCountLabel: String {
        files.count == 1 ? "1 file" : "\(files.count) files"
    }
}

private struct LossyConvertedArtifact: Decodable {
    let value: ConvertedArtifact?

    init(from decoder: any Decoder) throws {
        value = try? ConvertedArtifact(from: decoder)
    }
}

struct DocumentFolder: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var name: String
    var parentID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        parentID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct ScannedDocument: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var folderRelativePath: String
    var folderID: UUID?
    var title: String
    var notes: String
    var createdAt: Date
    var updatedAt: Date
    var revision: Int
    var pages: [ScannedPage]
    var conversions: [ConvertedArtifact]
    var sourcePDFRelativePath: String?
    var sourcePDFPageIDs: [UUID]?

    init(
        id: UUID,
        folderRelativePath: String,
        folderID: UUID? = nil,
        title: String,
        notes: String,
        createdAt: Date,
        updatedAt: Date,
        revision: Int,
        pages: [ScannedPage],
        conversions: [ConvertedArtifact],
        sourcePDFRelativePath: String? = nil,
        sourcePDFPageIDs: [UUID]? = nil
    ) {
        self.id = id
        self.folderRelativePath = folderRelativePath
        self.folderID = folderID
        self.title = title
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revision = revision
        self.pages = pages
        self.conversions = conversions
        self.sourcePDFRelativePath = sourcePDFRelativePath
        self.sourcePDFPageIDs = sourcePDFPageIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id, folderRelativePath, folderID, title, notes, createdAt, updatedAt, revision, pages, conversions
        case sourcePDFRelativePath, sourcePDFPageIDs
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        folderRelativePath = try container.decode(String.self, forKey: .folderRelativePath)
        folderID = try container.decodeIfPresent(UUID.self, forKey: .folderID)
        title = try container.decode(String.self, forKey: .title)
        notes = try container.decode(String.self, forKey: .notes)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        revision = try container.decode(Int.self, forKey: .revision)
        pages = try container.decode([ScannedPage].self, forKey: .pages)
        // Drop legacy unsupported format entries cleanly when reading older library.json snapshots.
        let rawConversions = try container.decode([LossyConvertedArtifact].self, forKey: .conversions)
        conversions = rawConversions.compactMap(\.value)
        sourcePDFRelativePath = try container.decodeIfPresent(String.self, forKey: .sourcePDFRelativePath)
        sourcePDFPageIDs = try container.decodeIfPresent([UUID].self, forKey: .sourcePDFPageIDs)
    }

    var hasUnmodifiedSourcePDF: Bool {
        guard sourcePDFRelativePath != nil,
              let originalIDs = sourcePDFPageIDs,
              !originalIDs.isEmpty else {
            return false
        }
        return pages.map(\.id) == originalIDs && pages.allSatisfy { !$0.hasCustomRender }
    }

    var preferredOriginalFormat: DocumentFormat {
        if sourcePDFRelativePath != nil {
            return .pdf
        }
        if !conversions(for: .pdf).isEmpty && conversions(for: .jpeg).isEmpty {
            return .pdf
        }
        return .jpeg
    }

    var coverPage: ScannedPage? {
        pages.first
    }

    var pageCountLabel: String {
        pages.count == 1 ? "1 page" : "\(pages.count) pages"
    }

    var totalBytes: Int64 {
        let pageBytes = pages.reduce(0) { $0 + $1.byteSize }
        let exportBytes = conversions.reduce(0) { $0 + $1.totalBytes }
        return pageBytes + exportBytes
    }

    func isOutdated(_ artifact: ConvertedArtifact) -> Bool {
        artifact.sourceRevision < revision
    }

    func conversion(for format: DocumentFormat, quality: ExportQuality) -> ConvertedArtifact? {
        conversions.first { $0.format == format && $0.quality == quality }
    }

    func conversions(for format: DocumentFormat) -> [ConvertedArtifact] {
        conversions.filter { $0.format == format }
    }
}

struct DocumentLibrarySnapshot: Codable, Equatable, Sendable {
    var version: Int = 2
    var folders: [DocumentFolder] = []
    var documents: [ScannedDocument] = []

    init(version: Int = 2, folders: [DocumentFolder] = [], documents: [ScannedDocument] = []) {
        self.version = version
        self.folders = folders
        self.documents = documents
    }

    private enum CodingKeys: String, CodingKey {
        case version, folders, documents
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        folders = try container.decodeIfPresent([DocumentFolder].self, forKey: .folders) ?? []
        documents = try container.decodeIfPresent([ScannedDocument].self, forKey: .documents) ?? []
    }
}

enum DocumentSearchScope: String, CaseIterable, Identifiable {
    case currentFolder
    case allDocuments

    var id: String { rawValue }
}

enum DocumentSortField: String, CaseIterable, Identifiable {
    case date
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: "Date"
        case .name: "Name"
        }
    }

    var systemImage: String {
        switch self {
        case .date: "calendar"
        case .name: "textformat"
        }
    }
}

enum DocumentSortOrder: String, CaseIterable, Identifiable {
    case descending
    case ascending

    var id: String { rawValue }

    func label(for field: DocumentSortField) -> String {
        switch (field, self) {
        case (.date, .descending): "Newest First"
        case (.date, .ascending): "Oldest First"
        case (.name, .ascending): "A to Z"
        case (.name, .descending): "Z to A"
        }
    }
}

enum DocumentLibraryQuery {
    static func filterAndSort(
        _ documents: [ScannedDocument],
        searchText: String,
        sortField: DocumentSortField,
        sortOrder: DocumentSortOrder
    ) -> [ScannedDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [ScannedDocument]
        if query.isEmpty {
            filtered = documents
        } else {
            filtered = documents.filter { doc in
                doc.title.localizedCaseInsensitiveContains(query)
                    || doc.notes.localizedCaseInsensitiveContains(query)
                    || doc.conversions.contains { $0.format.displayName.localizedCaseInsensitiveContains(query) }
            }
        }

        return filtered.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch sortField {
            case .date:
                if lhs.createdAt != rhs.createdAt {
                    comparison = lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending
                } else {
                    comparison = Self.compareUUID(lhs.id, rhs.id)
                }
            case .name:
                let titleComparison = lhs.title.localizedStandardCompare(rhs.title)
                if titleComparison != .orderedSame {
                    comparison = titleComparison
                } else if lhs.createdAt != rhs.createdAt {
                    comparison = lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending
                } else {
                    comparison = Self.compareUUID(lhs.id, rhs.id)
                }
            }
            return sortOrder == .ascending
                ? comparison == .orderedAscending
                : comparison == .orderedDescending
        }
    }

    static func filterAndSortFolders(
        _ folders: [DocumentFolder],
        parentID: UUID? = nil,
        searchText: String,
        includeAllFoldersOnSearch: Bool = true,
        sortField: DocumentSortField,
        sortOrder: DocumentSortOrder
    ) -> [DocumentFolder] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped: [DocumentFolder]
        if query.isEmpty {
            scoped = folders.filter { $0.parentID == parentID }
        } else {
            let candidates = includeAllFoldersOnSearch ? folders : folders.filter { $0.parentID == parentID }
            scoped = candidates.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }

        return scoped.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch sortField {
            case .date:
                if lhs.updatedAt != rhs.updatedAt {
                    comparison = lhs.updatedAt < rhs.updatedAt ? .orderedAscending : .orderedDescending
                } else if lhs.createdAt != rhs.createdAt {
                    comparison = lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending
                } else {
                    comparison = Self.compareUUID(lhs.id, rhs.id)
                }
            case .name:
                let nameComparison = lhs.name.localizedStandardCompare(rhs.name)
                if nameComparison != .orderedSame {
                    comparison = nameComparison
                } else if lhs.createdAt != rhs.createdAt {
                    comparison = lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending
                } else {
                    comparison = Self.compareUUID(lhs.id, rhs.id)
                }
            }
            return sortOrder == .ascending
                ? comparison == .orderedAscending
                : comparison == .orderedDescending
        }
    }

    private static func compareUUID(_ lhs: UUID, _ rhs: UUID) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs.uuidString < rhs.uuidString ? .orderedAscending : .orderedDescending
    }

    static func filterAndSortDocuments(
        _ documents: [ScannedDocument],
        inFolder folderID: UUID?,
        searchText: String,
        searchScope: DocumentSearchScope = .allDocuments,
        sortField: DocumentSortField,
        sortOrder: DocumentSortOrder
    ) -> [ScannedDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped: [ScannedDocument]
        if query.isEmpty {
            scoped = documents.filter { $0.folderID == folderID }
        } else if folderID == nil || searchScope == .allDocuments {
            scoped = documents
        } else {
            scoped = documents.filter { $0.folderID == folderID }
        }
        return filterAndSort(scoped, searchText: searchText, sortField: sortField, sortOrder: sortOrder)
    }
}
