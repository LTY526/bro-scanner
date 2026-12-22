import PhotosUI
import SwiftUI

struct DocumentDetailView: View {
    let documentID: UUID

    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var currentPageIndex = 0
    @State private var titleDraft = ""
    @State private var notesDraft = ""
    @State private var didLoadDrafts = false
    @State private var selectedQuality: ExportQuality = .standard
    @State private var selectedArtifactIDs: Set<UUID> = []

    @State private var convertingFormat: DocumentFormat?
    @State private var showingEditor = false
    @State private var showingScannerToAppend = false
    @State private var showingCameraToAppend = false
    @State private var showingPhotosToAppend = false
    @State private var showingFileImporterToAppend = false
    @State private var appendPhotoItems: [PhotosPickerItem] = []
    @State private var quickLookPayload: QuickLookPayload?
    @State private var sharePayload: SharePayload?
    @State private var folderPickerDocument: ScannedDocument?
    @State private var confirmingDeleteDocument = false
    @State private var errorMessage: String?

    @FocusState private var focusedField: DetailField?

    private enum DetailField: Hashable {
        case title
        case notes
    }

    private var document: ScannedDocument? {
        library.document(id: documentID)
    }

    var body: some View {
        Group {
            if let doc = document {
                detailContent(doc)
            } else {
                ContentUnavailableView(
                    "Document Not Found",
                    systemImage: "doc.questionmark",
                    description: Text("This document may have been deleted.")
                )
            }
        }
        .background(Color.scanPaper)
        .tint(Color.scanAccent)
        .navigationTitle(document?.title ?? "Document")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if document != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmingDeleteDocument = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .tint(.red)
                    .accessibilityLabel("Delete document")
                    .accessibilityIdentifier("detail.deleteDocument")
                }
            }
        }
        .onAppear {
            library.setActiveWatchedDocument(documentID)
            library.verifyFilesOnDisk()
            if let doc = document, !didLoadDrafts {
                titleDraft = doc.title
                notesDraft = doc.notes
                selectedArtifactIDs = Set(
                    doc.conversions
                        .filter { library.fileStatus(for: $0).isAvailable }
                        .prefix(1)
                        .map(\.id)
                )
                didLoadDrafts = true
            }
        }
        .onDisappear {
            library.setActiveWatchedDocument(nil)
            commitMetadataDrafts()
        }
        .fullScreenCover(isPresented: $showingEditor) {
            if let doc = document {
                DocumentEditorView(document: doc)
            }
        }
        .fullScreenCover(isPresented: $showingScannerToAppend) {
            DocumentCameraScanner(
                onScan: { images in
                    showingScannerToAppend = false
                    appendPages(images)
                },
                onError: { error in
                    showingScannerToAppend = false
                    errorMessage = error.localizedDescription
                },
                onCancel: {
                    showingScannerToAppend = false
                }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showingCameraToAppend) {
            CameraPhotoPicker(
                onImage: { image in
                    showingCameraToAppend = false
                    appendPages([image])
                },
                onCancel: {
                    showingCameraToAppend = false
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showingFileImporterToAppend) {
            DocumentFileImporter(
                onPick: { result in
                    showingFileImporterToAppend = false
                    switch result {
                    case .success(let files):
                        appendPickedFiles(files)
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                },
                onCancel: {
                    showingFileImporterToAppend = false
                }
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showingPhotosToAppend,
            selection: $appendPhotoItems,
            maxSelectionCount: 20,
            matching: .images
        )
        .onChange(of: appendPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            let picked = items
            appendPhotoItems = []
            Task {
                var images: [UIImage] = []
                for item in picked {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        images.append(image)
                    }
                }
                if !images.isEmpty {
                    appendPages(images)
                }
            }
        }
        .sheet(item: $quickLookPayload) { payload in
            QuickLookPreviewSheet(payload: payload)
                .ignoresSafeArea()
                .interactiveDismissDisabled(true)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(urls: payload.urls)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $folderPickerDocument) { targetDoc in
            FolderPickerSheet(
                title: "Move to Folder",
                currentFolderID: targetDoc.folderID,
                showsCurrentCheckmark: true
            ) { targetFolderID in
                do {
                    try library.moveDocuments([targetDoc.id], toFolder: targetFolderID)
                    AppHaptics.success()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
        .alert("Delete document?", isPresented: $confirmingDeleteDocument) {
            Button("Delete", role: .destructive) {
                do {
                    try library.deleteDocument(id: documentID)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the scanned pages and all converted files from Files.")
        }
        .alert("Couldn’t complete action", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func detailContent(_ doc: ScannedDocument) -> some View {
        let missingPages = library.missingSourcePageCount(for: doc)
        let availableSelected = selectedAvailableArtifacts(in: doc)
        let selectedFilesCount = availableSelected.reduce(0) { $0 + $1.files.count }

        return ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                pagePreviewSection(doc, missingPages: missingPages)
                metadataSection(doc)
                formatsSection(doc)
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 10)
            .padding(.bottom, 108)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            library.verifyFilesOnDisk()
        }
        .safeAreaInset(edge: .bottom) {
            exportFooterBar(
                selectedArtifacts: availableSelected,
                selectedFilesCount: selectedFilesCount
            )
        }
    }

    private func pagePreviewSection(_ doc: ScannedDocument, missingPages: Int) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                TabView(selection: $currentPageIndex) {
                    ForEach(Array(doc.pages.enumerated()), id: \.element.id) { index, page in
                        Button {
                            openQuickLookForPage(page, in: doc)
                        } label: {
                            DocumentThumbnailView(
                                relativePath: page.renderedRelativePath,
                                fileStore: library.fileStore,
                                refreshToken: library.filesystemRevision ^ doc.revision,
                                cornerRadius: 16,
                                contentMode: .fit
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("detail.previewPage")
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: doc.pages.count > 1 ? .automatic : .never))
                .frame(height: 290)
                .background(Color.scanPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text("\(min(currentPageIndex + 1, max(1, doc.pages.count))) / \(doc.pages.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.68), in: Capsule())
                    .padding(14)
            }

            HStack(spacing: 8) {
                Button {
                    showingEditor = true
                } label: {
                    DocumentActionButtonLabel(title: "Edit", systemImage: "crop.rotate")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("detail.editButton")

                Menu {
                    if DocumentCaptureCapability.isDocumentScannerSupported {
                        Button("Scan More Pages", systemImage: "doc.viewfinder") {
                            showingScannerToAppend = true
                        }
                    }
                    if DocumentCaptureCapability.isCameraAvailable {
                        Button("Take Photo", systemImage: "camera") {
                            showingCameraToAppend = true
                        }
                    }
                    Button("Choose from Photos", systemImage: "photo.on.rectangle") {
                        showingPhotosToAppend = true
                    }
                    Button("Import from Files", systemImage: "folder") {
                        showingFileImporterToAppend = true
                    }
                } label: {
                    DocumentActionButtonLabel(title: "Add", systemImage: "plus")
                }
                .tint(.primary)
                .buttonStyle(.plain)
                .accessibilityIdentifier("detail.addPages")
            }

            if missingPages > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("\(missingPages) scanned source page\(missingPages == 1 ? " is" : "s are") missing in Files. Creating formats requires intact source pages.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(EditorialLayoutMetrics.outerCardPadding)
        .registrySurface()
    }

    private func metadataSection(_ doc: ScannedDocument) -> some View {
        EditorialCardContainer(
            title: "Document Info",
            trailing: doc.pageCountLabel,
            footer: "Stored in \(DocumentFileStore.filesDisplayPath)"
        ) {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Name")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Document name", text: $titleDraft)
                        .font(.body.weight(.semibold))
                        .focused($focusedField, equals: .title)
                        .submitLabel(.done)
                        .onSubmit {
                            focusedField = nil
                            commitMetadataDrafts()
                        }
                        .accessibilityIdentifier("detail.titleField")
                }
                .padding(12)
                .editorialInsetSubCard(highlighted: focusedField == .title)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Description")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Add notes or description…", text: $notesDraft, axis: .vertical)
                        .font(.subheadline)
                        .lineLimit(2...5)
                        .focused($focusedField, equals: .notes)
                        .accessibilityIdentifier("detail.notesField")
                }
                .padding(12)
                .editorialInsetSubCard(highlighted: focusedField == .notes)

                Button {
                    focusedField = nil
                    folderPickerDocument = doc
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: doc.folderID == nil ? "tray" : "folder.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.scanAccent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Folder")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(library.folderName(for: doc) ?? "Ungrouped")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .editorialInsetSubCard(highlighted: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("detail.folderButton")

                HStack {
                    if titleDraft != doc.title || notesDraft != doc.notes {
                        Button("Save Info") {
                            focusedField = nil
                            commitMetadataDrafts()
                            AppHaptics.success()
                        }
                        .buttonStyle(.registry)
                        .controlSize(.small)
                        .accessibilityIdentifier("detail.saveInfo")
                    }
                    Spacer()
                    Text("Scanned \(doc.createdAt.formatted(.dateTime.month(.abbreviated).day().year())) · \(ByteCountFormatter.string(fromByteCount: doc.totalBytes, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func formatsSection(_ doc: ScannedDocument) -> some View {
        EditorialCardContainer(
            title: "Formats",
            trailing: "\(selectedQuality.displayName) quality",
            footer: "Each quality tier keeps its own JPEG and PDF files. Select any available formats to export."
        ) {
            VStack(spacing: 12) {
                Picker("Quality", selection: $selectedQuality) {
                    ForEach(ExportQuality.allCases) { quality in
                        Text(quality.displayName).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("detail.qualityPicker")

                VStack(spacing: 8) {
                    ForEach(DocumentFormat.allCases) { format in
                        let artifact = doc.conversion(for: format, quality: selectedQuality)
                        let status = artifact.map { library.fileStatus(for: $0) }
                        let outdated = artifact.map { doc.isOutdated($0) } ?? false
                        let isSelected = artifact.map {
                            (status?.isAvailable == true) && selectedArtifactIDs.contains($0.id)
                        } ?? false

                        UnifiedFormatRow(
                            format: format,
                            artifact: artifact,
                            status: status,
                            isOutdated: outdated,
                            isSelected: isSelected,
                            isWorking: convertingFormat == format,
                            onToggleSelect: {
                                guard let artifact, status?.isAvailable == true else { return }
                                AppHaptics.selection()
                                if selectedArtifactIDs.contains(artifact.id) {
                                    selectedArtifactIDs.remove(artifact.id)
                                } else {
                                    selectedArtifactIDs.insert(artifact.id)
                                }
                            },
                            onConvert: {
                                convertDocument(doc, to: format, quality: selectedQuality)
                            },
                            onPreview: {
                                guard let artifact else { return }
                                let urls = library.fileStore.fileURLs(for: [artifact])
                                if !urls.isEmpty {
                                    quickLookPayload = QuickLookPayload(urls: urls)
                                }
                            },
                            onDelete: {
                                guard let artifact else { return }
                                do {
                                    selectedArtifactIDs.remove(artifact.id)
                                    try library.deleteConversion(artifactID: artifact.id, from: doc.id)
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    private func exportFooterBar(selectedArtifacts: [ConvertedArtifact], selectedFilesCount: Int) -> some View {
        let canExport = !selectedArtifacts.isEmpty
        let label: String = {
            if selectedArtifacts.isEmpty {
                return "Select a Format to Export"
            }
            if selectedArtifacts.count == 1, let only = selectedArtifacts.first {
                return "Export \(only.format.displayName) · \(only.quality.displayName) (\(selectedFilesCount) \(selectedFilesCount == 1 ? "file" : "files"))"
            }
            return "Export \(selectedArtifacts.count) Formats (\(selectedFilesCount) files)"
        }()

        return VStack(spacing: 0) {
            Divider()
            Button {
                let urls = library.fileStore.fileURLs(for: selectedArtifacts)
                guard !urls.isEmpty else {
                    library.verifyFilesOnDisk()
                    errorMessage = "One or more selected files are missing in Files. Restore them first."
                    return
                }
                sharePayload = SharePayload(urls: urls)
            } label: {
                Label(label, systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.registry)
            .controlSize(.large)
            .disabled(!canExport)
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, 10)
            .accessibilityIdentifier("detail.exportSelected")
        }
        .background(.ultraThinMaterial)
    }

    private func selectedAvailableArtifacts(in doc: ScannedDocument) -> [ConvertedArtifact] {
        doc.conversions.filter { artifact in
            selectedArtifactIDs.contains(artifact.id) && library.fileStatus(for: artifact).isAvailable
        }
    }

    private func commitMetadataDrafts() {
        guard let doc = document else { return }
        guard titleDraft != doc.title || notesDraft != doc.notes else { return }
        let title = titleDraft
        let notes = notesDraft
        Task {
            await commitMetadataDraftsAsync(documentID: doc.id, title: title, notes: notes)
        }
    }

    private func commitMetadataDraftsAsync(documentID: UUID, title: String, notes: String) async {
        do {
            try await library.updateMetadata(documentID: documentID, title: title, notes: notes)
            if let refreshed = document {
                titleDraft = refreshed.title
                notesDraft = refreshed.notes
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func convertDocument(_ doc: ScannedDocument, to format: DocumentFormat, quality: ExportQuality) {
        convertingFormat = format
        let title = titleDraft
        let notes = notesDraft
        let needsSave = title != doc.title || notes != doc.notes
        Task {
            defer { convertingFormat = nil }
            if needsSave {
                await commitMetadataDraftsAsync(documentID: doc.id, title: title, notes: notes)
            }
            do {
                if let created = try await library.convert(documentID: doc.id, to: format, quality: quality) {
                    selectedArtifactIDs.insert(created.id)
                    AppHaptics.success()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func appendPages(_ images: [UIImage]) {
        Task {
            do {
                try await library.appendPages(images, to: documentID)
                if let doc = document {
                    currentPageIndex = max(0, doc.pages.count - 1)
                }
                AppHaptics.success()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func appendPickedFiles(_ files: [PickedDocumentFile]) {
        Task {
            do {
                try await library.appendPickedFiles(files, to: documentID)
                if let doc = document {
                    currentPageIndex = max(0, doc.pages.count - 1)
                }
                AppHaptics.success()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func openQuickLookForPage(_ page: ScannedPage, in doc: ScannedDocument) {
        if doc.hasUnmodifiedSourcePDF,
           let sourcePDFPath = doc.sourcePDFRelativePath,
           let pdfURL = library.fileStore.url(for: sourcePDFPath),
           library.fileStore.fileExists(at: sourcePDFPath) {
            quickLookPayload = QuickLookPayload(urls: [pdfURL])
            return
        }
        guard let url = library.fileStore.url(for: page.renderedRelativePath),
              library.fileStore.fileExists(at: page.renderedRelativePath) else {
            library.verifyFilesOnDisk()
            errorMessage = "This page file is missing in Files."
            return
        }
        quickLookPayload = QuickLookPayload(urls: [url])
    }
}

private struct DocumentActionButtonLabel: View {
    @Environment(\.registryTheme) private var theme

    let title: String
    let systemImage: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.controlRadius, style: .continuous)

        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(Color.scanPaper.opacity(0.65), in: shape)
        .overlay {
            shape.stroke(theme.border, lineWidth: theme.metrics.borderWidth)
        }
        .contentShape(shape)
    }
}

private struct UnifiedFormatRow: View {
    let format: DocumentFormat
    let artifact: ConvertedArtifact?
    let status: ArtifactFileStatus?
    let isOutdated: Bool
    let isSelected: Bool
    let isWorking: Bool
    let onToggleSelect: () -> Void
    let onConvert: () -> Void
    let onPreview: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let isMissing = status.map { !$0.isAvailable } ?? false
        let isConverted = artifact != nil

        HStack(spacing: 10) {
            if let artifact {
                Button(action: onToggleSelect) {
                    HStack(spacing: 10) {
                        Image(systemName: isMissing
                              ? "exclamationmark.triangle.fill"
                              : (isSelected ? "checkmark.circle.fill" : "circle"))
                            .font(.title3)
                            .foregroundStyle(isMissing ? .orange : (isSelected ? Color.scanAccent : .secondary))

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(format.displayName)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)

                                if let badge = status?.badgeText {
                                    Text(badge)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.14), in: Capsule())
                                        .fixedSize()
                                } else if isOutdated {
                                    Text("Outdated")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.14), in: Capsule())
                                        .fixedSize()
                                }
                            }

                            HStack(spacing: 5) {
                                Text(artifact.fileCountLabel)
                                Text("·")
                                Text(ByteCountFormatter.string(fromByteCount: artifact.totalBytes, countStyle: .file))
                                Text("·")
                                Text(artifact.createdAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isMissing)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: format.systemImage)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.scanAccent)
                        .frame(width: 32, height: 32)
                        .background(Color.scanAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(format.displayName)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(format.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !isConverted || isMissing || isOutdated {
                Button(action: onConvert) {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.horizontal, 12)
                    } else {
                        Text(isMissing ? "Restore" : (isOutdated ? "Update" : "Convert"))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.scanOnAccent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.scanAccent, in: Capsule())
                    }
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityIdentifier("detail.convert.\(format.rawValue)")
            } else {
                Button(action: onPreview) {
                    Image(systemName: "eye")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.scanAccent)
                        .frame(width: 34, height: 34)
                        .background(Color.scanAccent.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview \(format.displayName)")
            }

            if isConverted {
                Menu {
                    if !isMissing {
                        Button("Preview", systemImage: "eye", action: onPreview)
                    }
                    Button(
                        isMissing ? "Remove Missing Record" : "Delete from Files",
                        systemImage: "trash",
                        role: .destructive,
                        action: onDelete
                    )
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 34)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(12)
        .editorialInsetSubCard(highlighted: isSelected)
        .overlay {
            if isMissing {
                RoundedRectangle(
                    cornerRadius: EditorialLayoutMetrics.innerCornerRadius(for: 24),
                    style: .continuous
                )
                .strokeBorder(Color.orange.opacity(0.55), lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.format.\(format.rawValue)")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
