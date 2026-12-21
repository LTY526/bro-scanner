import PhotosUI
import SwiftUI

enum LibraryViewMode: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: "List"
        case .grid: "Grid"
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .grid: "square.grid.2x2"
        }
    }
}

struct HomeView: View {
    @Environment(DocumentLibraryStore.self) private var library

    @State private var viewMode: LibraryViewMode = .list
    @State private var sortField: DocumentSortField = .date
    @State private var sortOrder: DocumentSortOrder = .descending
    @State private var showingSearchBar = false
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool

    @State private var showingScanner = false
    @State private var showingCamera = false
    @State private var showingFileImporter = false
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var selectedDocumentID: UUID?
    @State private var renamingDocument: ScannedDocument?
    @State private var renameDraft = ""
    @State private var deletingDocument: ScannedDocument?
    @State private var errorMessage: String?
    @State private var isImporting = false

    private var displayedDocuments: [ScannedDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [ScannedDocument]
        if query.isEmpty {
            filtered = library.documents
        } else {
            filtered = library.documents.filter { doc in
                doc.title.localizedCaseInsensitiveContains(query)
                    || doc.notes.localizedCaseInsensitiveContains(query)
                    || doc.conversions.contains { $0.format.displayName.localizedCaseInsensitiveContains(query) }
            }
        }

        return filtered.sorted { lhs, rhs in
            let ascending: Bool
            switch sortField {
            case .date:
                ascending = lhs.createdAt < rhs.createdAt
            case .name:
                let comparison = lhs.title.localizedStandardCompare(rhs.title)
                if comparison == .orderedSame {
                    ascending = lhs.createdAt < rhs.createdAt
                } else {
                    ascending = comparison == .orderedAscending
                }
            }
            return sortOrder == .ascending ? ascending : !ascending
        }
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let summary = library.storageSummary
        let docs = displayedDocuments

        ScrollView {
            VStack(spacing: 14) {
                if showingSearchBar {
                    inlineSearchBar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                ScanSummaryCard(summary: summary)

                if !library.documents.isEmpty {
                    Picker("View Mode", selection: $viewMode) {
                        ForEach(LibraryViewMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("home.viewMode")
                }

                if library.documents.isEmpty {
                    emptyStateCard
                } else if docs.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.vertical, 32)
                } else {
                    switch viewMode {
                    case .list:
                        documentListSection(docs)
                    case .grid:
                        documentGridSection(docs)
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, EditorialLayoutMetrics.tabBarScrollClearance)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            library.verifyFilesOnDisk()
        }
        .background(Color.scanPaper)
        .tint(Color.scanAccent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedDocumentID) { docID in
            DocumentDetailView(documentID: docID)
        }
        .overlay(alignment: .bottomTrailing) {
            captureFloatingMenu
                .padding(.trailing, 20)
                .padding(.bottom, 16)
        }
        .overlay {
            if isImporting {
                ZStack {
                    Color.black.opacity(0.22).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(Color.scanAccent)
                        Text("Saving document…")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(24)
                    .background(Color.scanCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.scanAccent, Color.scanAccent.opacity(0.45))
                        .accessibilityHidden(true)
                    Text("bro-scanner")
                        .font(.title2.bold())
                        .tracking(-0.8)
                }
                .fixedSize()
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItemGroup(placement: .topBarTrailing) {
                sortMenuButton
                searchToggleButton
            }
        }
        .onAppear {
            library.verifyFilesOnDisk()
        }
        .fullScreenCover(isPresented: $showingScanner) {
            DocumentCameraScanner(
                onScan: { images in
                    showingScanner = false
                    saveScannedImages(images)
                },
                onError: { error in
                    showingScanner = false
                    errorMessage = error.localizedDescription
                },
                onCancel: {
                    showingScanner = false
                }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPhotoPicker(
                onImage: { image in
                    showingCamera = false
                    saveScannedImages([image])
                },
                onCancel: {
                    showingCamera = false
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showingFileImporter) {
            DocumentFileImporter(
                onPick: { result in
                    showingFileImporter = false
                    switch result {
                    case .success(let files):
                        importFiles(files)
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                },
                onCancel: {
                    showingFileImporter = false
                }
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showingPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: 20,
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            let picked = items
            selectedPhotoItems = []
            importPhotoPickerItems(picked)
        }
        .alert("Rename Document", isPresented: Binding(
            get: { renamingDocument != nil },
            set: { if !$0 { renamingDocument = nil } }
        )) {
            TextField("Document name", text: $renameDraft)
            Button("Save") {
                if let doc = renamingDocument {
                    let draft = renameDraft
                    Task {
                        do {
                            try await library.updateMetadata(documentID: doc.id, title: draft, notes: doc.notes)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                }
                renamingDocument = nil
            }
            Button("Cancel", role: .cancel) { renamingDocument = nil }
        }
        .alert(
            "Delete document?",
            isPresented: Binding(
                get: { deletingDocument != nil },
                set: { if !$0 { deletingDocument = nil } }
            ),
            presenting: deletingDocument
        ) { doc in
            Button("Delete", role: .destructive) {
                do {
                    try library.deleteDocument(id: doc.id)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { doc in
            Text("This deletes “\(doc.title)” and all its converted files from \(DocumentFileStore.filesDisplayPath).")
        }
        .alert("Couldn’t complete action", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Library Recovered", isPresented: Binding(
            get: { library.loadRecoveryMessage != nil },
            set: { if !$0 { library.loadRecoveryMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.loadRecoveryMessage ?? "")
        }
    }

    private var sortMenuButton: some View {
        Menu {
            Section("Sort By") {
                ForEach(DocumentSortField.allCases) { field in
                    Button {
                        AppHaptics.selection()
                        if sortField != field {
                            sortField = field
                            sortOrder = field == .date ? .descending : .ascending
                        }
                    } label: {
                        if sortField == field {
                            Label(field.title, systemImage: "checkmark")
                        } else {
                            Label(field.title, systemImage: field.systemImage)
                        }
                    }
                }
            }

            Section("Order") {
                ForEach(DocumentSortOrder.allCases) { order in
                    Button {
                        AppHaptics.selection()
                        sortOrder = order
                    } label: {
                        if sortOrder == order {
                            Label(order.label(for: sortField), systemImage: "checkmark")
                        } else {
                            Text(order.label(for: sortField))
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("Sort documents")
        .accessibilityIdentifier("home.sort")
    }

    private var searchToggleButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                if showingSearchBar {
                    searchText = ""
                    isSearchFocused = false
                    showingSearchBar = false
                } else {
                    showingSearchBar = true
                    isSearchFocused = true
                }
            }
        } label: {
            Image(systemName: showingSearchBar ? "xmark" : "magnifyingglass")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel(showingSearchBar ? "Close search" : "Search documents")
        .accessibilityIdentifier("home.searchToggle")
    }

    private var inlineSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            TextField("Search documents or formats", text: $searchText)
                .font(.subheadline)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("home.searchField")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.scanCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSearchFocused ? Color.scanAccent : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func documentListSection(_ docs: [ScannedDocument]) -> some View {
        VStack(spacing: 10) {
            ForEach(docs) { doc in
                Button {
                    selectedDocumentID = doc.id
                } label: {
                    DocumentListRow(document: doc)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    documentContextMenu(for: doc)
                }
            }
        }
    }

    private func documentGridSection(_ docs: [ScannedDocument]) -> some View {
        LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(docs) { doc in
                Button {
                    selectedDocumentID = doc.id
                } label: {
                    DocumentGridCard(document: doc)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    documentContextMenu(for: doc)
                }
            }
        }
    }

    @ViewBuilder
    private func documentContextMenu(for doc: ScannedDocument) -> some View {
        Button("Open Details", systemImage: "doc.text.magnifyingglass") {
            selectedDocumentID = doc.id
        }
        Button("Rename", systemImage: "pencil") {
            renameDraft = doc.title
            renamingDocument = doc
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            deletingDocument = doc
        }
    }

    @ViewBuilder
    private var captureMenuItems: some View {
        if DocumentCaptureCapability.isDocumentScannerSupported {
            Button("Scan Document", systemImage: "doc.viewfinder") {
                showingScanner = true
            }
        }
        if DocumentCaptureCapability.isCameraAvailable {
            Button("Take Photo", systemImage: "camera") {
                showingCamera = true
            }
        }
        Button("Choose from Photos", systemImage: "photo.on.rectangle") {
            showingPhotoPicker = true
        }
        Button("Import from Files", systemImage: "folder") {
            showingFileImporter = true
        }
        #if DEBUG
        if !DocumentCaptureCapability.isDocumentScannerSupported {
            Divider()
            Button("Create Sample Scan", systemImage: "sparkles") {
                createSampleScan()
            }
        }
        #endif
    }

    private var emptyStateCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(Color.scanAccent)
                .frame(width: 78, height: 78)
                .background(Color.scanAccent.opacity(0.10), in: Circle())
                .accessibilityHidden(true)

            Text("No documents yet")
                .font(.title3.bold())

            Text("Scan paper documents or import photos and files, edit pages, and export as JPEG or PDF saved directly in Files.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 290)

            Menu {
                captureMenuItems
            } label: {
                Label("Add Document", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RegistryTheme.scan.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        Color.scanAccent,
                        in: RoundedRectangle(cornerRadius: RegistryTheme.scan.metrics.controlRadius, style: .continuous)
                    )
            }
            .padding(.top, 6)
            .accessibilityIdentifier("home.emptyAdd")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 18)
        .registrySurface()
    }

    private var captureFloatingMenu: some View {
        Menu {
            captureMenuItems
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RegistryTheme.scan.onAccent)
                .frame(width: 56, height: 56)
                .contentShape(Circle())
                .glassEffect(.regular.tint(Color.scanAccent).interactive(), in: .circle)
        }
        .accessibilityLabel("Add document")
        .accessibilityIdentifier("home.add")
    }

    private func saveScannedImages(_ images: [UIImage], title: String? = nil) {
        guard !images.isEmpty else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let doc = try await library.addDocument(images: images, title: title)
                AppHaptics.success()
                selectedDocumentID = doc.id
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func importFiles(_ files: [PickedDocumentFile]) {
        guard !files.isEmpty else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let doc = try await library.importPickedFiles(files)
                AppHaptics.success()
                selectedDocumentID = doc.id
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func importPhotoPickerItems(_ items: [PhotosPickerItem]) {
        isImporting = true
        Task {
            defer { isImporting = false }
            var images: [UIImage] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    images.append(image)
                }
            }
            guard !images.isEmpty else {
                errorMessage = "Couldn’t load the selected photos."
                return
            }
            do {
                let doc = try await library.addDocument(images: images)
                AppHaptics.success()
                selectedDocumentID = doc.id
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    #if DEBUG
    private func createSampleScan() {
        let count = library.documents.count + 1
        let sampleTitle = count == 1 ? "Studio Equipment Invoice" : "Scanned Document #\(count)"
        let pages = DocumentImageProcessor.generateSamplePages(title: sampleTitle)
        saveScannedImages(pages, title: sampleTitle)
    }
    #endif
}

private struct ScanSummaryCard: View {
    let summary: DocumentStorageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(summary.documentCount)")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .foregroundStyle(Color.scanHeroHighlight)
                Text(summary.documentCount == 1 ? "document" : "documents")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))

                Spacer(minLength: 8)

                Text(ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
            }

            if summary.missingConversionCount > 0 {
                Label(
                    "\(summary.missingConversionCount) missing in Files",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color(red: 1.0, green: 0.85, blue: 0.55))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .trailing) {
                Color.scanHeroSurface
                Image(systemName: "doc.viewfinder.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 84)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 20)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct DocumentListRow: View {
    @Environment(DocumentLibraryStore.self) private var library
    let document: ScannedDocument

    var body: some View {
        let missingCount = library.missingConversionCount(for: document)

        HStack(spacing: 12) {
            DocumentThumbnailView(
                relativePath: document.coverPage?.renderedRelativePath,
                fileStore: library.fileStore,
                refreshToken: library.filesystemRevision ^ document.revision,
                cornerRadius: 12
            )
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(document.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if missingCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }

                if !document.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(document.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(document.pageCountLabel)
                    Text("·")
                    Text(document.createdAt.formatted(.dateTime.month(.abbreviated).day().year()))
                    Text("·")
                    Text(ByteCountFormatter.string(fromByteCount: document.totalBytes, countStyle: .file))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if !document.conversions.isEmpty {
                    FormatBadgeStrip(document: document)
                        .padding(.top, 2)
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct DocumentGridCard: View {
    @Environment(DocumentLibraryStore.self) private var library
    let document: ScannedDocument

    var body: some View {
        let missingCount = library.missingConversionCount(for: document)

        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                DocumentThumbnailView(
                    relativePath: document.coverPage?.renderedRelativePath,
                    fileStore: library.fileStore,
                    refreshToken: library.filesystemRevision ^ document.revision,
                    cornerRadius: 14
                )
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)

                Text(document.pageCountLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.66), in: Capsule())
                    .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(document.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if missingCount > 0 {
                        Spacer(minLength: 2)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.orange)
                    }
                }

                Text(document.createdAt.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                FormatBadgeStrip(document: document)
                    .padding(.top, 2)
                    .frame(minHeight: 22, alignment: .leading)
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .registrySurface()
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct FormatBadgeStrip: View {
    @Environment(DocumentLibraryStore.self) private var library
    let document: ScannedDocument

    var body: some View {
        HStack(spacing: 5) {
            ForEach(DocumentFormat.allCases) { format in
                let artifacts = document.conversions(for: format)
                if !artifacts.isEmpty {
                    let isMissing = artifacts.contains { !library.fileStatus(for: $0).isAvailable }
                    HStack(spacing: 3) {
                        if isMissing {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 8, weight: .bold))
                        }
                        Text(format.displayName)
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(isMissing ? Color.orange : Color.scanAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (isMissing ? Color.orange : Color.scanAccent).opacity(0.13),
                        in: Capsule()
                    )
                }
            }
        }
    }
}
