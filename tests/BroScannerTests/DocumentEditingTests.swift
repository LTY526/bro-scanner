import Foundation
import Testing
import UIKit
@testable import BroScanner

@Suite("Non-Destructive Editing & Markup Composition")
struct DocumentEditingTests {
    private func makeIsolatedStore() -> (store: DocumentFileStore, tempDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "bro-scanner-edit-\(UUID().uuidString)", directoryHint: .isDirectory)
        let meta = dir.appending(path: "library.json")
        return (DocumentFileStore(rootDirectory: dir, metadataFileURL: meta, isIsolated: true), dir)
    }

    private func makeImage(width: Int, height: Int, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    @Test("Rotate, crop, all filters, outdated export detection, and Reset work non-destructively")
    func transformsFiltersAndReset() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(
            images: [makeImage(width: 200, height: 400, color: .systemIndigo)],
            title: "ID Card"
        )
        let originalPage = try #require(doc.pages.first)
        #expect(originalPage.pixelWidth == 200)
        #expect(originalPage.pixelHeight == 400)

        for filter in PageFilter.allCases {
            var page = originalPage
            page.edit = PageEditSpec(
                rotationSteps: 1,
                filter: filter,
                cropRect: NormalizedCropRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            )
            let updated = try store.applyPageEdits([page], to: doc)
            let edited = try #require(updated.pages.first)
            #expect(edited.pixelWidth == 200)
            #expect(edited.pixelHeight == 100)
            #expect(store.fileExists(at: edited.originalRelativePath))
            #expect(store.fileExists(at: edited.renderedRelativePath))
            #expect(updated.isOutdated(try #require(updated.conversion(for: .jpeg, quality: .standard))))
        }

        var editedPage = originalPage
        editedPage.edit = PageEditSpec(rotationSteps: 1, filter: .blackAndWhite, cropRect: nil)
        let editedDoc = try store.applyPageEdits([editedPage], to: doc)
        let resetDoc = try store.resetPageToOriginal(pageID: originalPage.id, in: editedDoc)
        let restored = try #require(resetDoc.pages.first)

        #expect(restored.pixelWidth == 200)
        #expect(restored.pixelHeight == 400)
        #expect(restored.renderedRelativePath == restored.originalRelativePath)
        #expect(restored.markupRelativePath == nil)
        #expect(restored.edit.isDefault)
    }

    @Test("QuickLook Markup composes with subsequent Rotate/Crop and Reset cleans up both layers")
    func markupCompositionAndResetCleanup() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(
            images: [makeImage(width: 240, height: 360, color: .white)],
            title: "Signed Form"
        )
        let pageID = try #require(doc.pages.first?.id)
        let markedUpImage = makeImage(width: 240, height: 360, color: .systemRed)

        let afterMarkup = try store.applyPageEdits(
            doc.pages,
            pendingMarkupImages: [pageID: markedUpImage],
            to: doc
        )
        let markedPage = try #require(afterMarkup.pages.first)
        let markupPath = try #require(markedPage.markupRelativePath)
        #expect(store.fileExists(at: markupPath))
        #expect(store.fileExists(at: markedPage.originalRelativePath))
        #expect(markedPage.renderedRelativePath == markupPath)

        var rotatedMarkedPage = markedPage
        rotatedMarkedPage.edit = PageEditSpec(rotationSteps: 1, filter: .original, cropRect: nil)
        let afterRotate = try store.applyPageEdits([rotatedMarkedPage], to: afterMarkup)
        let composedPage = try #require(afterRotate.pages.first)

        #expect(composedPage.markupRelativePath == markupPath)
        #expect(composedPage.pixelWidth == 360)
        #expect(composedPage.pixelHeight == 240)
        #expect(composedPage.renderedRelativePath != markupPath)
        #expect(composedPage.renderedRelativePath != composedPage.originalRelativePath)
        #expect(store.fileExists(at: composedPage.renderedRelativePath))
        let editedPath = composedPage.renderedRelativePath

        var resetPage = composedPage
        resetPage.markupRelativePath = nil
        resetPage.edit = PageEditSpec()
        resetPage.renderedRelativePath = composedPage.originalRelativePath
        let afterReset = try store.applyPageEdits([resetPage], to: afterRotate)
        let finalPage = try #require(afterReset.pages.first)

        #expect(finalPage.markupRelativePath == nil)
        #expect(finalPage.renderedRelativePath == finalPage.originalRelativePath)
        #expect(finalPage.pixelWidth == 240)
        #expect(finalPage.pixelHeight == 360)
        #expect(!store.fileExists(at: markupPath))
        #expect(!store.fileExists(at: editedPath))
        #expect(store.fileExists(at: finalPage.originalRelativePath))
    }

    @Test("Reordering and deleting pages removes deleted page files from disk")
    func reorderAndDeletePages() throws {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let doc = try store.createDocument(
            images: [
                makeImage(width: 100, height: 200, color: .red),
                makeImage(width: 200, height: 100, color: .blue)
            ],
            title: "Two Pages"
        )
        let page1 = doc.pages[0]
        let page2 = doc.pages[1]

        let reordered = try store.applyPageEdits([page2, page1], to: doc)
        #expect(reordered.pages.map(\.id) == [page2.id, page1.id])

        let trimmed = try store.applyPageEdits([page2], to: reordered)
        #expect(trimmed.pages.map(\.id) == [page2.id])
        #expect(!store.fileExists(at: page1.originalRelativePath))
        #expect(store.fileExists(at: page2.originalRelativePath))
    }
}
