import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import PDFKit
import UIKit

enum DocumentProcessingError: LocalizedError, Equatable {
    case emptyInput
    case invalidImage
    case encodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput: "There are no pages to process."
        case .invalidImage: "Couldn’t read the image data."
        case .encodingFailed(let format): "Couldn’t export as \(format)."
        }
    }
}

struct DocumentImageProcessor: Sendable {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func normalizedUpImage(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func applyEdit(_ edit: PageEditSpec, to source: UIImage) -> UIImage {
        var working = normalizedUpImage(source)

        let steps = edit.normalizedRotationSteps
        if steps != 0 {
            working = rotateClockwise(working, steps: steps)
        }

        if let crop = edit.cropRect?.clamped(), !crop.isFull, let cgImage = working.cgImage {
            let fullWidth = CGFloat(cgImage.width)
            let fullHeight = CGFloat(cgImage.height)
            let rect = CGRect(
                x: (crop.x * fullWidth).rounded(),
                y: (crop.y * fullHeight).rounded(),
                width: max(1, (crop.width * fullWidth).rounded()),
                height: max(1, (crop.height * fullHeight).rounded())
            ).intersection(CGRect(x: 0, y: 0, width: fullWidth, height: fullHeight))

            if !rect.isEmpty, let cropped = cgImage.cropping(to: rect) {
                working = UIImage(cgImage: cropped, scale: 1.0, orientation: .up)
            }
        }

        if edit.filter != .original {
            working = applyFilter(edit.filter, to: working)
        }

        return working
    }

    static func rotateClockwise(_ image: UIImage, steps: Int) -> UIImage {
        let normalized = ((steps % 4) + 4) % 4
        guard normalized != 0 else { return image }

        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth > 0, pixelHeight > 0 else { return image }

        let swapsDimensions = normalized == 1 || normalized == 3
        let targetSize = CGSize(
            width: swapsDimensions ? pixelHeight : pixelWidth,
            height: swapsDimensions ? pixelWidth : pixelHeight
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: targetSize))
            cg.translateBy(x: targetSize.width / 2, y: targetSize.height / 2)
            cg.rotate(by: CGFloat(normalized) * (.pi / 2))
            image.draw(in: CGRect(
                x: -pixelWidth / 2,
                y: -pixelHeight / 2,
                width: pixelWidth,
                height: pixelHeight
            ))
        }
    }

    static func applyFilter(_ filter: PageFilter, to image: UIImage) -> UIImage {
        guard filter != .original, let ciInput = CIImage(image: image) else { return image }

        let output: CIImage?
        switch filter {
        case .original:
            output = ciInput
        case .enhanced:
            let controls = CIFilter.colorControls()
            controls.inputImage = ciInput
            controls.contrast = 1.18
            controls.brightness = 0.03
            controls.saturation = 1.06

            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = controls.outputImage ?? ciInput
            sharpen.sharpness = 0.55
            output = sharpen.outputImage
        case .grayscale:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciInput

            let controls = CIFilter.colorControls()
            controls.inputImage = mono.outputImage ?? ciInput
            controls.contrast = 1.12
            controls.brightness = 0.02
            output = controls.outputImage
        case .blackAndWhite:
            let controls = CIFilter.colorControls()
            controls.inputImage = ciInput
            controls.saturation = 0.0
            controls.contrast = 1.85
            controls.brightness = 0.12

            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = controls.outputImage ?? ciInput
            sharpen.sharpness = 0.75
            output = sharpen.outputImage
        }

        guard let finalImage = output,
              let cgImage = ciContext.createCGImage(finalImage, from: ciInput.extent) else {
            return image
        }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
    }

    static func downscaledImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let upright = normalizedUpImage(image)
        let pixelWidth = upright.size.width * upright.scale
        let pixelHeight = upright.size.height * upright.scale
        guard pixelWidth > 0, pixelHeight > 0 else { return upright }

        let longest = max(pixelWidth, pixelHeight)
        let ratio = longest > maxDimension ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (pixelWidth * ratio).rounded()),
            height: max(1, (pixelHeight * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: targetSize))
            upright.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    static func encodeImage(
        _ image: UIImage,
        format: DocumentFormat,
        quality: ExportQuality
    ) throws -> Data {
        let prepared = downscaledImage(image, maxDimension: quality.maxPixelDimension)
        switch format {
        case .jpeg:
            guard let data = prepared.jpegData(compressionQuality: quality.compressionQuality), !data.isEmpty else {
                throw DocumentProcessingError.encodingFailed(format.displayName)
            }
            return data
        case .pdf:
            return try renderPDF(images: [prepared], quality: quality)
        }
    }

    static func renderPDF(images: [UIImage], quality: ExportQuality) throws -> Data {
        guard !images.isEmpty else {
            throw DocumentProcessingError.emptyInput
        }

        let firstSize = pdfPageSize(for: images[0])
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(origin: .zero, size: firstSize),
            format: UIGraphicsPDFRendererFormat()
        )

        let data = renderer.pdfData { context in
            for image in images {
                autoreleasepool {
                    let scaled = downscaledImage(image, maxDimension: quality.maxPixelDimension)
                    let compressedImage: UIImage
                    if let jpeg = scaled.jpegData(compressionQuality: quality.compressionQuality),
                       let redecoded = UIImage(data: jpeg) {
                        compressedImage = redecoded
                    } else {
                        compressedImage = scaled
                    }

                    let pageSize = pdfPageSize(for: compressedImage)
                    let pageRect = CGRect(origin: .zero, size: pageSize)
                    context.beginPage(withBounds: pageRect, pageInfo: [:])
                    UIColor.white.setFill()
                    UIRectFill(pageRect)
                    compressedImage.draw(in: pageRect)
                }
            }
        }
        guard !data.isEmpty else {
            throw DocumentProcessingError.encodingFailed("PDF")
        }
        return data
    }

    enum PDFSourceItem {
        case pdf(Data)
        case image(UIImage)
    }

    static func combineToPDF(items: [PDFSourceItem]) throws -> Data {
        guard !items.isEmpty else {
            throw DocumentProcessingError.emptyInput
        }
        if items.count == 1, case .pdf(let data) = items[0] {
            guard let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.pageCount > 0 else {
                throw DocumentProcessingError.encodingFailed("PDF")
            }
            return data
        }

        let merged = PDFDocument()
        for item in items {
            switch item {
            case .pdf(let data):
                guard let source = PDFDocument(data: data), !source.isLocked, source.pageCount > 0 else {
                    throw DocumentProcessingError.encodingFailed("PDF")
                }
                for index in 0..<source.pageCount {
                    guard let page = source.page(at: index) else { continue }
                    let pageToInsert = (page.copy() as? PDFPage) ?? page
                    merged.insert(pageToInsert, at: merged.pageCount)
                }
            case .image(let image):
                autoreleasepool {
                    let prepared = downscaledImage(image, maxDimension: ExportQuality.high.maxPixelDimension)
                    if let page = PDFPage(image: prepared) {
                        merged.insert(page, at: merged.pageCount)
                    }
                }
            }
        }

        guard merged.pageCount > 0, let data = merged.dataRepresentation(), !data.isEmpty else {
            throw DocumentProcessingError.encodingFailed("PDF")
        }
        return data
    }

    static func renderPDFPage(at index: Int, in document: PDFDocument, maxDimension: CGFloat = 2048) -> UIImage? {
        autoreleasepool {
            guard let page = document.page(at: index) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            guard bounds.width > 0, bounds.height > 0 else { return nil }
            let scale = min(2.5, maxDimension / max(bounds.width, bounds.height))
            let targetSize = CGSize(
                width: max(1, (bounds.width * scale).rounded()),
                height: max(1, (bounds.height * scale).rounded())
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            return renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: targetSize))
                let cg = context.cgContext
                cg.translateBy(x: 0, y: targetSize.height)
                cg.scaleBy(x: targetSize.width / bounds.width, y: -(targetSize.height / bounds.height))
                cg.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
                page.draw(with: .mediaBox, to: cg)
            }
        }
    }

    static func renderPDFPages(from pdfData: Data, maxPages: Int = 50, maxDimension: CGFloat = 2048) -> [UIImage] {
        guard let document = PDFDocument(data: pdfData), !document.isLocked, document.pageCount > 0 else {
            return []
        }
        let count = min(document.pageCount, maxPages)
        var result: [UIImage] = []
        result.reserveCapacity(count)

        for index in 0..<count {
            if let rendered = renderPDFPage(at: index, in: document, maxDimension: maxDimension) {
                result.append(rendered)
            }
        }
        return result
    }

    #if DEBUG
    static func generateSamplePages(title: String = "Studio Equipment Invoice") -> [UIImage] {
        let size = CGSize(width: 1240, height: 1754)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let indigoHeader = UIColor(red: 0.17, green: 0.15, blue: 0.42, alpha: 1)
        let indigoAccent = UIColor(red: 0.26, green: 0.22, blue: 0.79, alpha: 1)
        let indigoHighlight = UIColor(red: 0.78, green: 0.82, blue: 1.0, alpha: 1)

        let page1 = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            indigoHeader.setFill()
            cg.fill(CGRect(x: 80, y: 90, width: size.width - 160, height: 150))

            let headerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 48, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            NSString(string: title).draw(at: CGPoint(x: 120, y: 128), withAttributes: headerAttrs)

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 24, weight: .medium),
                .foregroundColor: indigoHighlight
            ]
            NSString(string: "REF #BS-2026-0419   •   PAGE 1 OF 2").draw(at: CGPoint(x: 120, y: 192), withAttributes: subAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .regular),
                .foregroundColor: UIColor(white: 0.14, alpha: 1)
            ]
            let boldAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .semibold),
                .foregroundColor: UIColor(white: 0.10, alpha: 1)
            ]

            let rows = [
                ("Document Archival Service", "$120.00"),
                ("High-Resolution Optical Scan", "$45.00"),
                ("Multi-Format PDF Export Pack", "$30.00"),
                ("Priority Cloud Sync Setup", "$55.00")
            ]

            var y: CGFloat = 330
            for (item, price) in rows {
                NSString(string: item).draw(at: CGPoint(x: 100, y: y), withAttributes: bodyAttrs)
                NSString(string: price).draw(at: CGPoint(x: 960, y: y), withAttributes: boldAttrs)
                UIColor(white: 0.85, alpha: 1).setFill()
                cg.fill(CGRect(x: 100, y: y + 54, width: size.width - 200, height: 2))
                y += 110
            }

            NSString(string: "TOTAL DUE").draw(at: CGPoint(x: 100, y: y + 30), withAttributes: boldAttrs)
            let totalAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .bold),
                .foregroundColor: indigoAccent
            ]
            NSString(string: "$250.00").draw(at: CGPoint(x: 920, y: y + 22), withAttributes: totalAttrs)

            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24, weight: .regular),
                .foregroundColor: UIColor(white: 0.42, alpha: 1)
            ]
            NSString(string: "Sample scanned page generated for prototype testing.\nTry editing, rotating, cropping, marking up, and converting to JPEG or PDF.")
                .draw(in: CGRect(x: 100, y: 1450, width: size.width - 200, height: 180), withAttributes: noteAttrs)
        }

        let page2 = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor(red: 0.99, green: 0.99, blue: 1.0, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .bold),
                .foregroundColor: indigoHeader
            ]
            NSString(string: "Terms & Verification — Page 2").draw(at: CGPoint(x: 100, y: 110), withAttributes: titleAttrs)

            indigoHeader.withAlphaComponent(0.16).setFill()
            cg.fill(CGRect(x: 100, y: 185, width: size.width - 200, height: 4))

            let paragraphAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .regular),
                .foregroundColor: UIColor(white: 0.18, alpha: 1)
            ]
            let lines = [
                "1. All scans are stored locally in On My iPhone › bro-scanner › Scans.",
                "2. Non-destructive edits preserve the original scan while updating rendered pages.",
                "3. Converted exports (JPEG and PDF) are saved side-by-side in Files.",
                "4. Select one or both formats to share via the native iOS Share Sheet."
            ]
            var y: CGFloat = 250
            for line in lines {
                NSString(string: line).draw(in: CGRect(x: 100, y: y, width: size.width - 200, height: 110), withAttributes: paragraphAttrs)
                y += 140
            }

            UIColor(white: 0.88, alpha: 1).setStroke()
            cg.setLineWidth(3)
            cg.stroke(CGRect(x: 100, y: 1120, width: 520, height: 180))
            let sigLabel: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor(white: 0.45, alpha: 1)
            ]
            NSString(string: "Authorized Signature").draw(at: CGPoint(x: 124, y: 1255), withAttributes: sigLabel)
        }

        return [page1, page2]
    }

    static func generateLandscapeSamplePage(title: String = "Accreditation Certificate") -> UIImage {
        let size = CGSize(width: 1754, height: 1240)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let indigoHeader = UIColor(red: 0.17, green: 0.15, blue: 0.42, alpha: 1)
        let indigoAccent = UIColor(red: 0.26, green: 0.22, blue: 0.79, alpha: 1)

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor(red: 0.985, green: 0.986, blue: 0.995, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            indigoHeader.setStroke()
            cg.setLineWidth(14)
            cg.stroke(CGRect(x: 64, y: 64, width: size.width - 128, height: size.height - 128))

            indigoAccent.withAlphaComponent(0.25).setStroke()
            cg.setLineWidth(4)
            cg.stroke(CGRect(x: 92, y: 92, width: size.width - 184, height: size.height - 184))

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center

            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold),
                .foregroundColor: indigoAccent,
                .paragraphStyle: paragraph
            ]
            NSString(string: "OFFICIAL RECORD  •  LANDSCAPE DOCUMENT")
                .draw(in: CGRect(x: 160, y: 210, width: size.width - 320, height: 48), withAttributes: badgeAttrs)

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 66, weight: .bold),
                .foregroundColor: indigoHeader,
                .paragraphStyle: paragraph
            ]
            NSString(string: title)
                .draw(in: CGRect(x: 160, y: 310, width: size.width - 320, height: 100), withAttributes: titleAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .regular),
                .foregroundColor: UIColor(white: 0.22, alpha: 1),
                .paragraphStyle: paragraph
            ]
            NSString(string: "This certifies full compliance with local-first archival standards\nfor multi-format JPEG and PDF document scanning on iOS.")
                .draw(in: CGRect(x: 200, y: 490, width: size.width - 400, height: 140), withAttributes: bodyAttrs)

            let sealRect = CGRect(x: size.width - 390, y: size.height - 390, width: 200, height: 200)
            indigoAccent.withAlphaComponent(0.14).setFill()
            cg.fillEllipse(in: sealRect)
            indigoAccent.setStroke()
            cg.setLineWidth(6)
            cg.strokeEllipse(in: sealRect)

            let sealAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: indigoAccent,
                .paragraphStyle: paragraph
            ]
            NSString(string: "VERIFIED")
                .draw(in: CGRect(x: sealRect.minX, y: sealRect.midY - 18, width: sealRect.width, height: 40), withAttributes: sealAttrs)

            UIColor(white: 0.72, alpha: 1).setFill()
            cg.fill(CGRect(x: 180, y: 950, width: 420, height: 4))
            let sigAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .medium),
                .foregroundColor: UIColor(white: 0.42, alpha: 1)
            ]
            NSString(string: "Authorized Registrar").draw(at: CGPoint(x: 180, y: 970), withAttributes: sigAttrs)
        }
    }
    #endif

    private static func pdfPageSize(for image: UIImage) -> CGSize {
        let pixelWidth = max(1, image.size.width * image.scale)
        let pixelHeight = max(1, image.size.height * image.scale)
        let targetWidth: CGFloat = 595
        let aspect = pixelHeight / pixelWidth
        let height = min(max(targetWidth * aspect, 200), 1600)
        return CGSize(width: targetWidth, height: height.rounded())
    }
}
