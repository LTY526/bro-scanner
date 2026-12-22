import Foundation
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

@MainActor
enum DocumentCaptureCapability {
    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    static var isDocumentScannerSupported: Bool {
        VNDocumentCameraViewController.isSupported
    }
}

struct PickedDocumentFile: Sendable {
    let data: Data
    let fileName: String
    let contentType: UTType?
}

struct DocumentCameraScanner: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    let onError: (any Error) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onError: onError, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: ([UIImage]) -> Void
        let onError: (any Error) -> Void
        let onCancel: () -> Void

        init(
            onScan: @escaping ([UIImage]) -> Void,
            onError: @escaping (any Error) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.onScan = onScan
            self.onError = onError
            self.onCancel = onCancel
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            onScan(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: any Error
        ) {
            onError(error)
        }
    }
}

struct CameraPhotoPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        }
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let onCancel: () -> Void

        init(onImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onImage = onImage
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onImage(image)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

struct DocumentFileImporter: UIViewControllerRepresentable {
    let onPick: (Result<[PickedDocumentFile], any Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image, .pdf], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (Result<[PickedDocumentFile], any Error>) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (Result<[PickedDocumentFile], any Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !urls.isEmpty else {
                onCancel()
                return
            }
            var picked: [PickedDocumentFile] = []
            do {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if scoped { url.stopAccessingSecurityScopedResource() }
                        if !scoped && url.path.contains("/tmp/") {
                            try? FileManager.default.removeItem(at: url)
                        }
                    }
                    var coordinatorError: NSError?
                    var readResult: Result<Data, any Error>?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                        readResult = Result { try Data(contentsOf: coordinatedURL) }
                    }
                    if let coordinatorError { throw coordinatorError }
                    guard let readResult else { throw DocumentFileStoreError.unsupportedFile }
                    let data = try readResult.get()
                    let contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                        ?? UTType(filenameExtension: url.pathExtension)
                    picked.append(PickedDocumentFile(data: data, fileName: url.lastPathComponent, contentType: contentType))
                }
                onPick(.success(picked))
            } catch {
                onPick(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    var onCompletion: (@MainActor (Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        let completion = onCompletion
        controller.completionWithItemsHandler = { _, completed, _, _ in
            guard let completion else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    completion(completed)
                }
            } else {
                DispatchQueue.main.async {
                    completion(completed)
                }
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct QuickLookPayload: Identifiable, Sendable {
    let id = UUID()
    let urls: [URL]
    let editablePageID: UUID?

    init(urls: [URL], editablePageID: UUID? = nil) {
        self.urls = urls
        self.editablePageID = editablePageID
    }
}

struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let payload: QuickLookPayload
    var onSaveMarkup: (@MainActor (UUID, UIImage) -> Void)?
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(payload: payload, onSaveMarkup: onSaveMarkup)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = DismissableQLPreviewController()
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.currentPreviewItemIndex = 0
        controller.onDismiss = { dismiss() }
        let nav = UINavigationController(rootViewController: controller)
        nav.isModalInPresentation = true
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        context.coordinator.onSaveMarkup = onSaveMarkup
        if let controller = uiViewController.viewControllers.first as? DismissableQLPreviewController {
            controller.onDismiss = { dismiss() }
            if context.coordinator.payload.urls != payload.urls {
                context.coordinator.payload = payload
                controller.reloadData()
            }
        }
    }

    private final class DismissableQLPreviewController: QLPreviewController {
        var onDismiss: (() -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            installDoneButtonIfNeeded()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            installDoneButtonIfNeeded()
        }

        private func installDoneButtonIfNeeded() {
            guard navigationItem.leftBarButtonItem == nil else { return }
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .done,
                target: self,
                action: #selector(handleDone)
            )
        }

        @objc private func handleDone() {
            onDismiss?()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        var payload: QuickLookPayload
        var onSaveMarkup: (@MainActor (UUID, UIImage) -> Void)?

        init(payload: QuickLookPayload, onSaveMarkup: (@MainActor (UUID, UIImage) -> Void)?) {
            self.payload = payload
            self.onSaveMarkup = onSaveMarkup
        }

        nonisolated func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            MainActor.assumeIsolated {
                payload.urls.count
            }
        }

        nonisolated func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            MainActor.assumeIsolated {
                payload.urls[index] as NSURL
            }
        }

        nonisolated func previewController(
            _ controller: QLPreviewController,
            editingModeFor previewItem: any QLPreviewItem
        ) -> QLPreviewItemEditingMode {
            MainActor.assumeIsolated {
                payload.editablePageID != nil ? .createCopy : .disabled
            }
        }

        nonisolated func previewController(
            _ controller: QLPreviewController,
            didSaveEditedCopyOf previewItem: any QLPreviewItem,
            at modifiedContentsURL: URL
        ) {
            guard let data = try? Data(contentsOf: modifiedContentsURL),
                  let editedImage = UIImage(data: data) else {
                return
            }
            Task { @MainActor in
                guard let pageID = payload.editablePageID else { return }
                onSaveMarkup?(pageID, editedImage)
            }
        }
    }
}
