import Foundation
import Testing
@testable import BroScanner

@Suite("Document Search & Sort Query")
struct DocumentLibraryQueryTests {
    private func makeDoc(
        title: String,
        notes: String = "",
        createdAt: Date,
        formats: [DocumentFormat] = [.jpeg]
    ) -> ScannedDocument {
        let id = UUID()
        let conversions = formats.map { format in
            ConvertedArtifact(
                id: UUID(),
                format: format,
                quality: .standard,
                files: [],
                createdAt: createdAt,
                sourceRevision: 1
            )
        }
        return ScannedDocument(
            id: id,
            folderRelativePath: "Scans/2026/12/\(id.uuidString)",
            title: title,
            notes: notes,
            createdAt: createdAt,
            updatedAt: createdAt,
            revision: 1,
            pages: [],
            conversions: conversions
        )
    }

    @Test("Sorts by date and name in both ascending and descending order")
    func sortByDateAndName() {
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)

        let docs = [
            makeDoc(title: "Bravo Report", createdAt: t2),
            makeDoc(title: "Alpha Invoice", createdAt: t1),
            makeDoc(title: "Charlie Contract", createdAt: t3)
        ]

        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "", sortField: .date, sortOrder: .descending).map(\.title)
            == ["Charlie Contract", "Bravo Report", "Alpha Invoice"]
        )
        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "", sortField: .date, sortOrder: .ascending).map(\.title)
            == ["Alpha Invoice", "Bravo Report", "Charlie Contract"]
        )
        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "", sortField: .name, sortOrder: .ascending).map(\.title)
            == ["Alpha Invoice", "Bravo Report", "Charlie Contract"]
        )
        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "", sortField: .name, sortOrder: .descending).map(\.title)
            == ["Charlie Contract", "Bravo Report", "Alpha Invoice"]
        )
    }

    @Test("Filters by title, notes, and format display names case-insensitively")
    func searchFiltering() {
        let now = Date()
        let docs = [
            makeDoc(title: "Degree Certificate", notes: "University transcript", createdAt: now, formats: [.jpeg]),
            makeDoc(title: "Rental Agreement", notes: "Signed copy", createdAt: now.addingTimeInterval(60), formats: [.jpeg, .pdf])
        ]

        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "  degree ", sortField: .date, sortOrder: .descending).map(\.title)
            == ["Degree Certificate"]
        )
        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "TRANSCRIPT", sortField: .date, sortOrder: .descending).map(\.title)
            == ["Degree Certificate"]
        )
        #expect(
            DocumentLibraryQuery.filterAndSort(docs, searchText: "pdf", sortField: .date, sortOrder: .descending).map(\.title)
            == ["Rental Agreement"]
        )
    }
}
