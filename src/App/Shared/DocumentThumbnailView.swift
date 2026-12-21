import Foundation
import ImageIO
import PDFKit
import SwiftUI
import UIKit

struct DocumentThumbnailView: View {
    let relativePath: String?
    let fileStore: DocumentFileStore
    var refreshToken: Int = 0
    var cornerRadius: CGFloat = 12
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var isMissing = false

    private var taskKey: String {
        "\(relativePath ?? "none"):\(refreshToken)"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .background(isMissing ? Color.orange.opacity(0.12) : Color.primary.opacity(0.05))
            .overlay {
                if isMissing {
                    VStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("Missing")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    .padding(6)
                } else if let image {
                    if contentMode == .fill {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                } else {
                    Image(systemName: "doc.text.image")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .clipped()
            .clipShape(shape)
            .overlay {
                shape.stroke(isMissing ? Color.orange.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
            }
            .task(id: taskKey) {
                await loadThumbnail()
            }
    }

    private func loadThumbnail() async {
        guard let relativePath,
              let url = fileStore.url(for: relativePath),
              fileStore.fileExists(at: relativePath) else {
            isMissing = relativePath != nil
            image = nil
            return
        }
        isMissing = false
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let loaded = await Task.detached(priority: .userInitiated) {
            Self.renderThumbnail(at: url, isPDF: isPDF, maxPixelSize: 600)
        }.value
        guard !Task.isCancelled else { return }
        image = loaded
    }

    private nonisolated static func renderThumbnail(at url: URL, isPDF: Bool, maxPixelSize: CGFloat) -> UIImage? {
        if isPDF {
            guard let document = PDFDocument(url: url), let page = document.page(at: 0) else {
                return nil
            }
            return page.thumbnail(of: CGSize(width: maxPixelSize, height: maxPixelSize), for: .cropBox)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
