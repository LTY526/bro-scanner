import Foundation
import ImageIO
import PDFKit
import SwiftUI
import UIKit

@MainActor
private final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, forKey key: String) {
        let pixelWidth = Int((image.size.width * image.scale).rounded())
        let pixelHeight = Int((image.size.height * image.scale).rounded())
        let cost = max(1, pixelWidth * pixelHeight * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}

struct DocumentThumbnailView: View {
    let relativePath: String?
    let fileStore: DocumentFileStore
    var refreshToken: Int = 0
    var cornerRadius: CGFloat = BroRadius.inner
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var isMissing = false

    private var taskKey: String {
        "\(relativePath ?? "none"):\(refreshToken)"
    }

    private var displayedImage: UIImage? {
        if let image { return image }
        guard !isMissing else { return nil }
        return ThumbnailCache.shared.image(forKey: taskKey)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .background(isMissing ? BroColor.statusWarning.opacity(0.12) : BroColor.surfaceSubtle)
            .overlay {
                if isMissing {
                    VStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(BroColor.statusWarning)
                        Text("Missing")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(BroColor.statusWarning)
                    }
                    .padding(6)
                } else if let current = displayedImage {
                    if contentMode == .fill {
                        Image(uiImage: current)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(uiImage: current)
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
                shape.stroke(isMissing ? BroColor.statusWarning.opacity(0.45) : BroColor.border, lineWidth: BroBorder.standard)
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
        if let cached = ThumbnailCache.shared.image(forKey: taskKey) {
            image = cached
            return
        }
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let loaded = await Task.detached(priority: .userInitiated) {
            Self.renderThumbnail(at: url, isPDF: isPDF, maxPixelSize: 600)
        }.value
        guard !Task.isCancelled else { return }
        if let loaded {
            ThumbnailCache.shared.store(loaded, forKey: taskKey)
        }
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
