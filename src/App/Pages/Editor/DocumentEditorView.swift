import SwiftUI
import UIKit

struct DocumentEditorView: View {
    private enum PreviewState {
        case loading
        case loaded(UIImage)
        case missingSource
    }

    let document: ScannedDocument

    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var draftPages: [ScannedPage]
    @State private var pendingMarkupImages: [UUID: UIImage] = [:]
    @State private var markupRevision = 0
    @State private var selectedPageIndex: Int = 0
    @State private var previewState: PreviewState = .loading
    @State private var isCropping = false
    @State private var isPreparingMarkup = false
    @State private var isSaving = false
    @State private var markupPayload: QuickLookPayload?
    @State private var markupTempURL: URL?
    @State private var errorMessage: String?

    init(document: ScannedDocument) {
        self.document = document
        _draftPages = State(initialValue: document.pages)
    }

    private var activePage: ScannedPage? {
        guard draftPages.indices.contains(selectedPageIndex) else { return nil }
        return draftPages[selectedPageIndex]
    }

    private var activePageHasCustomEdits: Bool {
        guard let page = activePage else { return false }
        return page.hasCustomRender || pendingMarkupImages[page.id] != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                ZStack {
                    Color.clear
                        .broSurface()

                    switch previewState {
                    case .loaded(let previewImage):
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

                    case .missingSource:
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(BroColor.statusWarning)
                            Text("Source page missing in Files")
                                .font(.subheadline.weight(.semibold))
                            Text("This page’s file was removed from Files and can’t be edited.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 240)
                            if draftPages.count > 1 {
                                Button("Remove Page", role: .destructive) {
                                    deleteSelectedPage()
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.regular)
                                .padding(.top, BroSpacing.xs)
                            }
                        }
                        .padding(BroSpacing.xl)
                        .accessibilityIdentifier("editor.missingSource")

                    case .loading:
                        VStack(spacing: BroSpacing.sm) {
                            ProgressView()
                                .tint(BroColor.accent)
                            Text("Loading page…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.top, BroSpacing.sm)

                if !draftPages.isEmpty {
                    pageStrip
                }

                if let page = activePage {
                    controlsCard(for: page)
                        .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                        .padding(.bottom, BroSpacing.md)
                }
            }
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Edit Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    let confirmEnabled = !draftPages.isEmpty && !isSaving
                    Button {
                        saveChanges()
                    } label: {
                        Text(isSaving ? "Saving…" : "Save")
                            .foregroundStyle(confirmEnabled ? BroColor.onAccent : Color.secondary)
                    }
                    .broConfirmToolbarStyle(enabled: confirmEnabled)
                    .disabled(!confirmEnabled)
                }
            }
        }
        .tint(BroColor.accent)
        .task(id: previewTaskID) {
            await renderActivePreview()
        }
        .sheet(item: $markupPayload, onDismiss: cleanupMarkupTempFile) { payload in
            QuickLookPreviewSheet(payload: payload) { pageID, editedImage in
                pendingMarkupImages[pageID] = editedImage
                if let index = draftPages.firstIndex(where: { $0.id == pageID }) {
                    draftPages[index].edit = PageEditSpec()
                }
                markupRevision &+= 1
                AppHaptics.success()
            }
            .ignoresSafeArea()
            .interactiveDismissDisabled(true)
        }
        .onDisappear {
            cleanupMarkupTempFile()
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
        return "\(page.id.uuidString)-\(page.renderedRelativePath)-\(page.markupRelativePath ?? "none")-\(markupRevision)-\(page.edit.normalizedRotationSteps)-\(page.edit.filter.rawValue)-\(cropTag)"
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
                                cornerRadius: BroRadius.innerMin
                            )
                            .frame(width: 48, height: 62)

                            Text("\(index + 1)")
                                .font(BroTypography.pillLabel)
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? BroColor.onAccent : .white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(isSelected ? BroColor.accent : .black.opacity(0.65), in: Capsule())
                                .padding(3)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: BroRadius.innerMin, style: .continuous)
                                .stroke(isSelected ? BroColor.accent : .clear, lineWidth: 2.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
        }
        .frame(height: 68)
    }

    private func controlsCard(for page: ScannedPage) -> some View {
        let canEditPage: Bool = {
            if case .loaded = previewState { return true }
            return false
        }()

        return VStack(spacing: BroSpacing.md) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: BroSpacing.sm) {
                    ForEach(PageFilter.allCases) { filter in
                        BroFilterChip(
                            title: filter.displayName,
                            systemImage: filter.systemImage,
                            isSelected: page.edit.filter == filter,
                            isDisabled: !canEditPage
                        ) {
                            AppHaptics.selection()
                            draftPages[selectedPageIndex].edit.filter = filter
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: BroSpacing.sm) {
                editorActionButton(title: "Rotate L", systemImage: "rotate.left") {
                    AppHaptics.selection()
                    draftPages[selectedPageIndex].edit.rotationSteps -= 1
                }
                .disabled(!canEditPage)

                editorActionButton(title: "Rotate R", systemImage: "rotate.right") {
                    AppHaptics.selection()
                    draftPages[selectedPageIndex].edit.rotationSteps += 1
                }
                .disabled(!canEditPage)

                editorActionButton(
                    title: isCropping ? "Done" : "Crop",
                    systemImage: "crop",
                    highlighted: isCropping || page.edit.cropRect != nil
                ) {
                    AppHaptics.selection()
                    isCropping.toggle()
                }
                .disabled(!canEditPage)

                editorActionButton(
                    title: "Markup",
                    systemImage: "pencil.tip.crop.circle",
                    highlighted: pendingMarkupImages[page.id] != nil || page.markupRelativePath != nil
                ) {
                    AppHaptics.selection()
                    isCropping = false
                    openMarkupForActivePage()
                }
                .disabled(!canEditPage || isPreparingMarkup)
                .accessibilityIdentifier("editor.markupButton")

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
                        VStack(spacing: BroSpacing.xs) {
                            Image(systemName: "rectangle.stack")
                                .font(.body.weight(.semibold))
                            Text("Pages")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BroSpacing.sm)
                        .background(BroColor.paper, in: RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous))
                    }
                }

                if activePageHasCustomEdits {
                    editorActionButton(title: "Reset", systemImage: "arrow.counterclockwise") {
                        AppHaptics.selection()
                        isCropping = false
                        pendingMarkupImages.removeValue(forKey: page.id)
                        draftPages[selectedPageIndex].markupRelativePath = nil
                        draftPages[selectedPageIndex].edit = PageEditSpec()
                        draftPages[selectedPageIndex].renderedRelativePath = page.originalRelativePath
                        markupRevision &+= 1
                    }
                    .accessibilityIdentifier("editor.resetButton")
                }
            }
        }
        .padding(BroLayoutMetrics.outerCardPadding)
        .broSurface()
    }

    private func editorActionButton(
        title: String,
        systemImage: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: BroSpacing.xs) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(highlighted ? BroColor.onAccent : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, BroSpacing.sm)
            .background(
                highlighted ? BroColor.accent : BroColor.paper,
                in: RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous)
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
        let removedID = draftPages[selectedPageIndex].id
        pendingMarkupImages.removeValue(forKey: removedID)
        draftPages.remove(at: selectedPageIndex)
        selectedPageIndex = min(selectedPageIndex, draftPages.count - 1)
        isCropping = false
        AppHaptics.selection()
    }

    private func openMarkupForActivePage() {
        guard let page = activePage else { return }
        let pendingImage = pendingMarkupImages[page.id]
        let basePath = page.markupRelativePath ?? page.originalRelativePath
        let baseURL = library.fileStore.url(for: basePath)
        let spec = page.edit

        isPreparingMarkup = true
        Task {
            defer { isPreparingMarkup = false }
            let tempURL: URL? = await Task.detached(priority: .userInitiated) {
                let sourceImage: UIImage?
                if let pendingImage {
                    sourceImage = pendingImage
                } else if let baseURL {
                    sourceImage = UIImage(contentsOfFile: baseURL.path)
                } else {
                    sourceImage = nil
                }
                guard let sourceImage else { return nil }
                let prepared = spec.isDefault
                    ? sourceImage
                    : DocumentImageProcessor.applyEdit(spec, to: sourceImage)
                guard let data = try? DocumentImageProcessor.encodeImage(prepared, format: .jpeg, quality: .high) else {
                    return nil
                }
                let url = URL.temporaryDirectory.appending(path: "bro-scanner-markup-\(UUID().uuidString).jpg")
                do {
                    try data.write(to: url, options: [.atomic])
                    return url
                } catch {
                    return nil
                }
            }.value

            guard let tempURL else {
                errorMessage = "Couldn’t prepare this page for Markup."
                return
            }
            cleanupMarkupTempFile()
            markupTempURL = tempURL
            markupPayload = QuickLookPayload(urls: [tempURL], editablePageID: page.id)
        }
    }

    private func cleanupMarkupTempFile() {
        if let markupTempURL {
            try? FileManager.default.removeItem(at: markupTempURL)
            self.markupTempURL = nil
        }
    }

    private func renderActivePreview() async {
        guard let page = activePage else {
            previewState = .missingSource
            return
        }

        let pendingImage = pendingMarkupImages[page.id]
        let basePath = page.markupRelativePath ?? page.originalRelativePath
        let baseURL = library.fileStore.url(for: basePath)
        let fallbackURL = library.fileStore.url(for: page.originalRelativePath)
        let spec = isCropping
            ? PageEditSpec(rotationSteps: page.edit.rotationSteps, filter: page.edit.filter, cropRect: nil)
            : page.edit

        if pendingImage == nil {
            let exists = (baseURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
                || (fallbackURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
            guard exists else {
                previewState = .missingSource
                return
            }
        }

        let rendered = await Task.detached(priority: .userInitiated) {
            let source: UIImage?
            if let pendingImage {
                source = pendingImage
            } else if let baseURL, let img = UIImage(contentsOfFile: baseURL.path) {
                source = img
            } else if let fallbackURL, let img = UIImage(contentsOfFile: fallbackURL.path) {
                source = img
            } else {
                source = nil
            }
            guard let source else { return nil as UIImage? }
            let previewBase = DocumentImageProcessor.downscaledImage(source, maxDimension: 1200)
            return DocumentImageProcessor.applyEdit(spec, to: previewBase)
        }.value

        guard !Task.isCancelled else { return }
        if let rendered {
            previewState = .loaded(rendered)
        } else {
            previewState = .missingSource
        }
    }

    private func saveChanges() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await library.savePageEdits(
                    draftPages,
                    pendingMarkupImages: pendingMarkupImages,
                    for: document.id
                )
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
                .stroke(BroColor.heroHighlight, lineWidth: BroBorder.emphasized)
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
            .fill(BroColor.heroHighlight)
            .overlay(Circle().stroke(BroColor.heroSurface, lineWidth: BroBorder.emphasized))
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
