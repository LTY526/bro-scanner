import SwiftUI

struct BatchExportRequest: Identifiable {
    let id = UUID()
    let items: [BatchExportDocumentItem]
}

struct BatchExportSheet: View {
    let request: BatchExportRequest
    let onExportCompleted: () -> Void

    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var defaultFormat: BatchExportFormatOption = .original
    @State private var defaultQuality: ExportQuality = .standard
    @State private var deliveryMode: BatchExportDeliveryMode = .individualFiles
    @State private var archiveName: String
    @State private var overrides: [UUID: BatchExportDocumentOverride] = [:]

    @State private var isExporting = false
    @State private var exportTask: Task<Void, Never>?
    @State private var exportProgress: BatchExportProgress?
    @State private var sharePayload: SharePayload?
    @State private var activeStagingDirectory: URL?
    @State private var shareCompletionResult: Bool?
    @State private var shareSheetDidDismiss = false
    @State private var errorMessage: String?

    init(request: BatchExportRequest, onExportCompleted: @escaping () -> Void) {
        self.request = request
        self.onExportCompleted = onExportCompleted
        _archiveName = State(
            initialValue: BatchExportEngine.defaultArchiveName(items: request.items)
        )
    }

    private var hasOverrides: Bool {
        overrides.values.contains { !$0.isEmpty }
    }

    private var overrideCount: Int {
        overrides.values.filter { !$0.isEmpty }.count
    }

    private var resolvedItems: [BatchExportResolvedItem] {
        request.items.map { item in
            let override = overrides[item.document.id]
            return BatchExportResolvedItem(
                document: item.document,
                folderID: item.folderID,
                folderName: item.folderName,
                format: BatchExportEngine.resolveFormat(
                    for: item.document,
                    defaultFormat: defaultFormat,
                    override: override
                ),
                quality: BatchExportEngine.resolveQuality(
                    defaultQuality: defaultQuality,
                    override: override
                )
            )
        }
    }

    private var estimatedFileCount: Int {
        resolvedItems.reduce(0) { sum, item in
            switch item.format {
            case .pdf:
                return sum + 1
            case .jpeg:
                return sum + max(1, item.document.pages.count)
            }
        }
    }

    private var summarySubtitle: String {
        let docLabel = request.items.count == 1 ? "1 document" : "\(request.items.count) documents"
        let folderCount = Set(request.items.compactMap(\.folderID)).count
        if folderCount > 0 {
            let folderLabel = folderCount == 1 ? "1 folder" : "\(folderCount) folders"
            return "\(docLabel) · \(folderLabel)"
        }
        return docLabel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    defaultsSection
                    documentsSection
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.top, 10)
                .padding(.bottom, 108)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.scanPaper)
            .navigationTitle("Batch Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isExporting)
                    .accessibilityIdentifier("batchExport.cancel")
                }
            }
            .safeAreaInset(edge: .bottom) {
                exportFooterBar
            }
            .overlay {
                if isExporting {
                    ZStack {
                        Color.black.opacity(0.24).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(Color.scanAccent)
                            Text(exportProgress?.statusLabel ?? "Preparing export…")
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 240)
                        }
                        .padding(24)
                        .background(Color.scanCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }
            }
        }
        .tint(Color.scanAccent)
        .interactiveDismissDisabled(isExporting)
        .sheet(item: $sharePayload, onDismiss: handleShareDismissed) { payload in
            ActivityShareSheet(urls: payload.urls) { completed in
                handleShareCompleted(completed)
            }
            .presentationDetents([.medium, .large])
        }
        .onDisappear {
            exportTask?.cancel()
            exportTask = nil
            if sharePayload == nil {
                cleanupActiveStagingDirectory()
            }
        }
        .alert("Export Failed", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var defaultsSection: some View {
        let footerText: String = {
            switch deliveryMode {
            case .individualFiles:
                return "Applies to all documents unless overridden below. Temporary exports reuse existing up-to-date files when available."
            case .zipArchive:
                return "Documents in folders are grouped into subfolders inside the ZIP; ungrouped documents are placed at the archive root."
            }
        }()

        return EditorialCardContainer(
            title: "Export Defaults",
            trailing: summarySubtitle,
            footer: footerText
        ) {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Default Format")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Default Format", selection: $defaultFormat) {
                        ForEach(BatchExportFormatOption.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("batchExport.defaultFormat")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Default Quality")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Default Quality", selection: $defaultQuality) {
                        ForEach(ExportQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("batchExport.defaultQuality")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Export As")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Export As", selection: $deliveryMode) {
                        ForEach(BatchExportDeliveryMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("batchExport.deliveryMode")
                }

                if deliveryMode == .zipArchive {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Archive Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            TextField("Archive name", text: $archiveName)
                                .font(.subheadline.weight(.semibold))
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .accessibilityIdentifier("batchExport.archiveName")
                            Text(".zip")
                                .font(.subheadline.weight(.semibold).monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .editorialInsetSubCard(highlighted: false)
                }
            }
        }
    }

    private var documentsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Documents")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)

                Text("\(request.items.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.scanAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.scanAccent.opacity(0.12), in: Capsule())

                Spacer()

                if hasOverrides {
                    Button("Reset \(overrideCount == 1 ? "Override" : "\(overrideCount) Overrides")") {
                        AppHaptics.selection()
                        overrides.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.scanAccent)
                    .accessibilityIdentifier("batchExport.resetOverrides")
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)

            VStack(spacing: 8) {
                ForEach(request.items) { item in
                    let doc = item.document
                    let docOverride = overrides[doc.id]
                    let inheritedFormat = defaultFormat.resolvedFormat(for: doc)
                    let resolvedFormat = BatchExportEngine.resolveFormat(
                        for: doc,
                        defaultFormat: defaultFormat,
                        override: docOverride
                    )
                    let resolvedQuality = BatchExportEngine.resolveQuality(
                        defaultQuality: defaultQuality,
                        override: docOverride
                    )
                    let missingSourceCount = library.missingSourcePageCount(for: doc)

                    BatchExportDocumentRow(
                        item: item,
                        fileStore: library.fileStore,
                        filesystemRevision: library.filesystemRevision,
                        inheritedFormat: inheritedFormat,
                        defaultQuality: defaultQuality,
                        resolvedFormat: resolvedFormat,
                        resolvedQuality: resolvedQuality,
                        isFormatOverridden: docOverride?.format != nil,
                        isQualityOverridden: docOverride?.quality != nil,
                        missingSourceCount: missingSourceCount,
                        onSelectFormat: { format in
                            AppHaptics.selection()
                            updateOverride(for: doc.id) { $0.format = format }
                        },
                        onSelectQuality: { quality in
                            AppHaptics.selection()
                            updateOverride(for: doc.id) { $0.quality = quality }
                        }
                    )
                }
            }
            .padding(EditorialLayoutMetrics.outerCardPadding)
            .registrySurface()

            Text("Tap any document’s format or quality pill to override the default for that document.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
        }
    }

    private var exportFooterBar: some View {
        let count = request.items.count
        let buttonTitle: String = {
            switch deliveryMode {
            case .individualFiles:
                let fileLabel = estimatedFileCount == 1 ? "1 File" : "\(estimatedFileCount) Files"
                return "Export \(fileLabel)"
            case .zipArchive:
                let docLabel = count == 1 ? "1 Doc" : "\(count) Docs"
                return "Export ZIP (\(docLabel))"
            }
        }()

        return VStack(spacing: 0) {
            Divider()
            Button {
                startExport()
            } label: {
                Label(buttonTitle, systemImage: deliveryMode == .zipArchive ? "archivebox.fill" : "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.registry)
            .controlSize(.large)
            .disabled(request.items.isEmpty || isExporting)
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, 10)
            .accessibilityIdentifier("batchExport.confirm")
        }
        .background(.ultraThinMaterial)
    }

    private func updateOverride(for documentID: UUID, mutate: (inout BatchExportDocumentOverride) -> Void) {
        var entry = overrides[documentID] ?? BatchExportDocumentOverride()
        mutate(&entry)
        if entry.isEmpty {
            overrides.removeValue(forKey: documentID)
        } else {
            overrides[documentID] = entry
        }
    }

    private func startExport() {
        let itemsToExport = resolvedItems
        guard !itemsToExport.isEmpty else { return }

        exportTask?.cancel()
        cleanupActiveStagingDirectory()
        isExporting = true
        exportProgress = BatchExportProgress(
            completedCount: 0,
            totalCount: itemsToExport.count,
            phase: .preparing(documentTitle: itemsToExport[0].document.title)
        )

        let mode = deliveryMode
        let name = archiveName
        let store = library.fileStore

        exportTask = Task {
            defer {
                isExporting = false
                exportProgress = nil
                exportTask = nil
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try BatchExportEngine.execute(
                        items: itemsToExport,
                        deliveryMode: mode,
                        archiveName: name,
                        fileStore: store,
                        onProgress: { progress in
                            Task { @MainActor in
                                guard isExporting else { return }
                                if let current = exportProgress, progress.completedCount < current.completedCount {
                                    return
                                }
                                exportProgress = progress
                            }
                        }
                    )
                }.value

                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: result.stagingDirectory)
                    return
                }

                activeStagingDirectory = result.stagingDirectory
                shareCompletionResult = nil
                shareSheetDidDismiss = false
                AppHaptics.success()
                sharePayload = SharePayload(urls: result.urls)
            } catch is CancellationError {
                // Dismissed or cancelled cleanly; BatchExportEngine already removed its staging directory.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func handleShareCompleted(_ completed: Bool) {
        shareCompletionResult = completed
        finalizeShareIfReady()
    }

    private func handleShareDismissed() {
        shareSheetDidDismiss = true
        finalizeShareIfReady()
    }

    private func finalizeShareIfReady() {
        guard shareSheetDidDismiss, let completed = shareCompletionResult else { return }
        shareSheetDidDismiss = false
        shareCompletionResult = nil
        cleanupActiveStagingDirectory()
        if completed {
            onExportCompleted()
            dismiss()
        }
    }

    private func cleanupActiveStagingDirectory() {
        if let dir = activeStagingDirectory {
            try? FileManager.default.removeItem(at: dir)
            activeStagingDirectory = nil
        }
    }
}

private struct BatchExportDocumentRow: View {
    let item: BatchExportDocumentItem
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    let inheritedFormat: DocumentFormat
    let defaultQuality: ExportQuality
    let resolvedFormat: DocumentFormat
    let resolvedQuality: ExportQuality
    let isFormatOverridden: Bool
    let isQualityOverridden: Bool
    let missingSourceCount: Int
    let onSelectFormat: (DocumentFormat?) -> Void
    let onSelectQuality: (ExportQuality?) -> Void

    private var isOverridden: Bool {
        isFormatOverridden || isQualityOverridden
    }

    var body: some View {
        let doc = item.document

        HStack(spacing: 10) {
            DocumentThumbnailView(
                relativePath: doc.coverPage?.renderedRelativePath,
                fileStore: fileStore,
                refreshToken: filesystemRevision ^ doc.revision,
                cornerRadius: 10
            )
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(doc.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if missingSourceCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Missing source page")
                    }

                    Spacer(minLength: 4)

                    Text(doc.pageCountLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                HStack(spacing: 6) {
                    if let folderName = item.folderName {
                        FolderLocationPill(name: folderName)
                    }

                    Menu {
                        Button {
                            onSelectFormat(nil)
                        } label: {
                            if !isFormatOverridden {
                                Label("Default (\(inheritedFormat.displayName))", systemImage: "checkmark")
                            } else {
                                Text("Default (\(inheritedFormat.displayName))")
                            }
                        }

                        Divider()

                        ForEach(DocumentFormat.allCases) { format in
                            Button {
                                onSelectFormat(format)
                            } label: {
                                if isFormatOverridden && resolvedFormat == format {
                                    Label(format.displayName, systemImage: "checkmark")
                                } else {
                                    Label(format.displayName, systemImage: format.systemImage)
                                }
                            }
                        }
                    } label: {
                        OverridePillLabel(
                            text: resolvedFormat.displayName,
                            isOverridden: isFormatOverridden
                        )
                    }
                    .accessibilityIdentifier("batchExport.docFormat.\(doc.id.uuidString)")

                    Menu {
                        Button {
                            onSelectQuality(nil)
                        } label: {
                            if !isQualityOverridden {
                                Label("Default (\(defaultQuality.displayName))", systemImage: "checkmark")
                            } else {
                                Text("Default (\(defaultQuality.displayName))")
                            }
                        }

                        Divider()

                        ForEach(ExportQuality.allCases) { quality in
                            Button {
                                onSelectQuality(quality)
                            } label: {
                                if isQualityOverridden && resolvedQuality == quality {
                                    Label(quality.displayName, systemImage: "checkmark")
                                } else {
                                    Text(quality.displayName)
                                }
                            }
                        }
                    } label: {
                        OverridePillLabel(
                            text: resolvedQuality.displayName,
                            isOverridden: isQualityOverridden
                        )
                    }
                    .accessibilityIdentifier("batchExport.docQuality.\(doc.id.uuidString)")

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(10)
        .editorialInsetSubCard(highlighted: isOverridden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("batchExport.docRow.\(doc.id.uuidString)")
    }
}

private struct OverridePillLabel: View {
    let text: String
    let isOverridden: Bool

    var body: some View {
        HStack(spacing: 3) {
            Text(text)
                .font(.caption2.weight(.bold))
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(isOverridden ? Color.scanOnAccent : Color.scanAccent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            isOverridden ? Color.scanAccent : Color.scanAccent.opacity(0.13),
            in: Capsule()
        )
        .fixedSize()
    }
}
