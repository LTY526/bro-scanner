import SwiftUI
import UIKit

struct DocumentEditorView: View {
    let document: ScannedDocument

    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var draftPages: [ScannedPage]
    @State private var selectedPageIndex: Int = 0
    @State private var previewImage: UIImage?
    @State private var isCropping = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(document: ScannedDocument) {
        self.document = document
        _draftPages = State(initialValue: document.pages)
    }

    private var activePage: ScannedPage? {
        guard draftPages.indices.contains(selectedPageIndex) else { return nil }
        return draftPages[selectedPageIndex]
    }

    var body: some View {
        VStack(spacing: 14) {
            EditorialSheetHeader(
                title: "Edit Document",
                confirmTitle: isSaving ? "Saving…" : "Save",
                confirmEnabled: !draftPages.isEmpty && !isSaving,
                onCancel: { dismiss() },
                onConfirm: { saveChanges() }
            )
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 12)

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.scanCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                if let previewImage {
                    GeometryReader { geo in
                        let imageRect = fittedRect(for: previewImage.size, in: geo.size.insetBy(16))
                        ZStack {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: imageRect.width, height: imageRect.height)
                                .position(x: imageRect.midX, y: imageRect.midY)

                            if isCropping, let page = activePage {
                                CropOverlayView(
                                    imageRect: imageRect,
                                    cropRect: Binding(
                                        get: { page.edit.cropRect ?? .full },
                                        set: { newRect in
                                            guard draftPages.indices.contains(selectedPageIndex) else { return }
                                            draftPages[selectedPageIndex].edit.cropRect = newRect.isFull ? nil : newRect.clamped()
                                        }
                                    )
                                )
                            }
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(Color.scanAccent)
                        Text("Loading page…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)

            if !draftPages.isEmpty {
                pageStrip
            }

            if let page = activePage {
                controlsCard(for: page)
                    .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                    .padding(.bottom, 12)
            }
        }
        .background(Color.scanPaper.ignoresSafeArea())
        .tint(Color.scanAccent)
        .task(id: previewTaskID) {
            await renderActivePreview()
        }
        .alert("Couldn’t save edits", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var previewTaskID: String {
        guard let page = activePage else { return "none" }
        // Show the uncropped rotated+filtered base while dragging crop handles so the overlay aligns cleanly.
        let cropTag = isCropping ? "cropping" : "\(page.edit.cropRect?.x ?? 0)-\(page.edit.cropRect?.y ?? 0)-\(page.edit.cropRect?.width ?? 1)-\(page.edit.cropRect?.height ?? 1)"
        return "\(page.id.uuidString)-\(page.renderedRelativePath)-\(page.edit.normalizedRotationSteps)-\(page.edit.filter.rawValue)-\(cropTag)"
    }

    private var pageStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(draftPages.enumerated()), id: \.element.id) { index, page in
                    let isSelected = index == selectedPageIndex
                    Button {
                        AppHaptics.selection()
                        isCropping = false
                        selectedPageIndex = index
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            DocumentThumbnailView(
                                relativePath: page.renderedRelativePath,
                                fileStore: library.fileStore,
                                refreshToken: library.filesystemRevision ^ document.revision,
                                cornerRadius: 10
                            )
                            .frame(width: 48, height: 62)

                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(isSelected ? Color.scanAccent : .black.opacity(0.65), in: Capsule())
                                .padding(3)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isSelected ? Color.scanAccent : .clear, lineWidth: 2.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        }
        .frame(height: 68)
    }

    private func controlsCard(for page: ScannedPage) -> some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PageFilter.allCases) { filter in
                        let selected = page.edit.filter == filter
                        Button {
                            AppHaptics.selection()
                            draftPages[selectedPageIndex].edit.filter = filter
                        } label: {
                            Label(filter.displayName, systemImage: filter.systemImage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? Color.scanOnAccent : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? Color.scanAccent : Color.scanPaper,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().stroke(
                                        selected ? Color.scanAccent : Color.primary.opacity(0.08),
                                        lineWidth: 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                editorActionButton(title: "Rotate L", systemImage: "rotate.left") {
                    AppHaptics.selection()
                    draftPages[selectedPageIndex].edit.rotationSteps -= 1
                }

                editorActionButton(title: "Rotate R", systemImage: "rotate.right") {
                    AppHaptics.selection()
                    draftPages[selectedPageIndex].edit.rotationSteps += 1
                }

                editorActionButton(
                    title: isCropping ? "Done Crop" : "Crop",
                    systemImage: "crop",
                    highlighted: isCropping || page.edit.cropRect != nil
                ) {
                    AppHaptics.selection()
                    isCropping.toggle()
                }

                if draftPages.count > 1 {
                    Menu {
                        Button("Move Page Left", systemImage: "arrow.left") {
                            moveSelectedPage(by: -1)
                        }
                        .disabled(selectedPageIndex == 0)

                        Button("Move Page Right", systemImage: "arrow.right") {
                            moveSelectedPage(by: 1)
                        }
                        .disabled(selectedPageIndex >= draftPages.count - 1)

                        Divider()

                        Button("Delete Page", systemImage: "trash", role: .destructive) {
                            deleteSelectedPage()
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "rectangle.stack")
                                .font(.body.weight(.semibold))
                            Text("Pages")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.scanPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                if page.hasCustomRender {
                    editorActionButton(title: "Reset", systemImage: "arrow.counterclockwise") {
                        AppHaptics.selection()
                        isCropping = false
                        draftPages[selectedPageIndex].edit = PageEditSpec()
                        draftPages[selectedPageIndex].renderedRelativePath = page.originalRelativePath
                    }
                }
            }
        }
        .padding(12)
        .registrySurface()
    }

    private func editorActionButton(
        title: String,
        systemImage: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(highlighted ? Color.scanOnAccent : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                highlighted ? Color.scanAccent : Color.scanPaper,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func moveSelectedPage(by offset: Int) {
        let target = selectedPageIndex + offset
        guard draftPages.indices.contains(selectedPageIndex), draftPages.indices.contains(target) else { return }
        draftPages.swapAt(selectedPageIndex, target)
        selectedPageIndex = target
        AppHaptics.selection()
    }

    private func deleteSelectedPage() {
        guard draftPages.count > 1, draftPages.indices.contains(selectedPageIndex) else { return }
        draftPages.remove(at: selectedPageIndex)
        selectedPageIndex = min(selectedPageIndex, draftPages.count - 1)
        isCropping = false
        AppHaptics.selection()
    }

    private func renderActivePreview() async {
        guard let page = activePage else {
            previewImage = nil
            return
        }
        let useRenderedDirectly = page.edit.isDefault && page.renderedRelativePath != page.originalRelativePath
        let targetPath = useRenderedDirectly ? page.renderedRelativePath : page.originalRelativePath
        guard let sourceURL = library.fileStore.url(for: targetPath) else {
            previewImage = nil
            return
        }
        let spec = isCropping
            ? PageEditSpec(rotationSteps: page.edit.rotationSteps, filter: page.edit.filter, cropRect: nil)
            : page.edit

        let rendered = await Task.detached(priority: .userInitiated) {
            guard let source = UIImage(contentsOfFile: sourceURL.path) else { return nil as UIImage? }
            let previewBase = DocumentImageProcessor.downscaledImage(source, maxDimension: 1200)
            return useRenderedDirectly ? previewBase : DocumentImageProcessor.applyEdit(spec, to: previewBase)
        }.value

        guard !Task.isCancelled else { return }
        previewImage = rendered
    }

    private func saveChanges() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await library.savePageEdits(draftPages, for: document.id)
                AppHaptics.success()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func fittedRect(for imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: 16 + (container.width - w) / 2,
            y: 16 + (container.height - h) / 2,
            width: w,
            height: h
        )
    }
}

private extension CGSize {
    func insetBy(_ inset: CGFloat) -> CGSize {
        CGSize(width: max(1, width - inset * 2), height: max(1, height - inset * 2))
    }
}

private struct CropOverlayView: View {
    let imageRect: CGRect
    @Binding var cropRect: NormalizedCropRect

    @State private var dragStart: NormalizedCropRect?

    var body: some View {
        let rect = CGRect(
            x: imageRect.minX + cropRect.x * imageRect.width,
            y: imageRect.minY + cropRect.y * imageRect.height,
            width: cropRect.width * imageRect.width,
            height: cropRect.height * imageRect.height
        )

        ZStack {
            Path { path in
                path.addRect(imageRect)
                path.addRect(rect)
            }
            .fill(.black.opacity(0.42), style: FillStyle(eoFill: true))

            Rectangle()
                .stroke(Color.scanHeroHighlight, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)

            handle(at: CGPoint(x: rect.minX, y: rect.minY)) { dx, dy in
                adjustTopLeft(dx: dx, dy: dy)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.minY)) { dx, dy in
                adjustTopRight(dx: dx, dy: dy)
            }
            handle(at: CGPoint(x: rect.minX, y: rect.maxY)) { dx, dy in
                adjustBottomLeft(dx: dx, dy: dy)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.maxY)) { dx, dy in
                adjustBottomRight(dx: dx, dy: dy)
            }
        }
    }

    private func handle(at point: CGPoint, onDrag: @escaping (Double, Double) -> Void) -> some View {
        Circle()
            .fill(Color.scanHeroHighlight)
            .overlay(Circle().stroke(Color.scanHeroSurface, lineWidth: 2))
            .frame(width: 22, height: 22)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if dragStart == nil { dragStart = cropRect }
                        let dx = Double(value.translation.width / max(1, imageRect.width))
                        let dy = Double(value.translation.height / max(1, imageRect.height))
                        onDrag(dx, dy)
                    }
                    .onEnded { _ in
                        dragStart = nil
                    }
            )
    }

    private func adjustTopLeft(dx: Double, dy: Double) {
        guard let start = dragStart else { return }
        let newX = min(max(0, start.x + dx), start.x + start.width - 0.15)
        let newY = min(max(0, start.y + dy), start.y + start.height - 0.15)
        cropRect = NormalizedCropRect(
            x: newX,
            y: newY,
            width: (start.x + start.width) - newX,
            height: (start.y + start.height) - newY
        ).clamped()
    }

    private func adjustTopRight(dx: Double, dy: Double) {
        guard let start = dragStart else { return }
        let newRight = min(1.0, max(start.x + 0.15, start.x + start.width + dx))
        let newY = min(max(0, start.y + dy), start.y + start.height - 0.15)
        cropRect = NormalizedCropRect(
            x: start.x,
            y: newY,
            width: newRight - start.x,
            height: (start.y + start.height) - newY
        ).clamped()
    }

    private func adjustBottomLeft(dx: Double, dy: Double) {
        guard let start = dragStart else { return }
        let newX = min(max(0, start.x + dx), start.x + start.width - 0.15)
        let newBottom = min(1.0, max(start.y + 0.15, start.y + start.height + dy))
        cropRect = NormalizedCropRect(
            x: newX,
            y: start.y,
            width: (start.x + start.width) - newX,
            height: newBottom - start.y
        ).clamped()
    }

    private func adjustBottomRight(dx: Double, dy: Double) {
        guard let start = dragStart else { return }
        let newRight = min(1.0, max(start.x + 0.15, start.x + start.width + dx))
        let newBottom = min(1.0, max(start.y + 0.15, start.y + start.height + dy))
        cropRect = NormalizedCropRect(
            x: start.x,
            y: start.y,
            width: newRight - start.x,
            height: newBottom - start.y
        ).clamped()
    }
}
