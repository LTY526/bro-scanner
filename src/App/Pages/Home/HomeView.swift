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

private struct MoveDocumentsRequest: Identifiable {
    let id = UUID()
    let documentIDs: Set<UUID>
    let currentFolderID: UUID?
    let showsCurrentCheckmark: Bool

    var sheetTitle: String {
        documentIDs.count == 1 ? "Move to Folder" : "Move \(documentIDs.count) Documents"
    }
}

struct HomeView: View {
    let folderID: UUID?

    @Environment(AppearanceStore.self) private var appearance
    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.broTabBarCollapseState) private var tabBarCollapseState
    @Environment(\.tabBarExpansionCoordinator) private var tabBarExpansionCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var selectionSuppressionToken = UUID()

    @State private var viewMode: LibraryViewMode = .list
    @State private var sortField: DocumentSortField = .date
    @State private var sortOrder: DocumentSortOrder = .descending
    @State private var showingSearchBar = false
    @State private var searchText = ""
    @State private var searchScope: DocumentSearchScope = .currentFolder
    @FocusState private var isSearchFocused: Bool

    @State private var isSelecting = false
    @State private var selectedFolderIDs: Set<UUID> = []
    @State private var selectedDocumentIDs: Set<UUID> = []
    @State private var confirmingBatchDelete = false
    @State private var batchExportRequest: BatchExportRequest?

    @State private var showingScanner = false
    @State private var showingCamera = false
    @State private var showingFileImporter = false
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var selectedDocumentID: UUID?
    @State private var selectedFolderID: UUID?
    @State private var moveRequest: MoveDocumentsRequest?

    @State private var showingCreateFolder = false
    @State private var newFolderDraft = ""
    @State private var renamingFolder: DocumentFolder?
    @State private var renameFolderDraft = ""
    @State private var deletingFolder: DocumentFolder?

    @State private var renamingDocument: ScannedDocument?
    @State private var renameDraft = ""
    @State private var deletingDocument: ScannedDocument?
    @State private var errorMessage: String?
    @State private var isImporting = false

    init(
        folderID: UUID? = nil,
        initialViewMode: LibraryViewMode = .list,
        initialSortField: DocumentSortField = .date,
        initialSortOrder: DocumentSortOrder = .descending
    ) {
        self.folderID = folderID
        _viewMode = State(initialValue: initialViewMode)
        _sortField = State(initialValue: initialSortField)
        _sortOrder = State(initialValue: initialSortOrder)
    }

    private var currentFolder: DocumentFolder? {
        folderID.flatMap { library.folder(id: $0) }
    }

    private var isInsideFolder: Bool {
        folderID != nil
    }

    private var parentDestinationName: String {
        guard let parentID = currentFolder?.parentID,
              let parent = library.folder(id: parentID) else {
            return "Documents"
        }
        return parent.name
    }

    private var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var effectiveSearchScope: DocumentSearchScope {
        isInsideFolder ? searchScope : .allDocuments
    }

    private var displayedFolders: [DocumentFolder] {
        if isInsideFolder {
            guard isSearchActive, effectiveSearchScope == .allDocuments else { return [] }
            return DocumentLibraryQuery.filterAndSortFolders(
                library.folders,
                parentID: nil,
                searchText: searchText,
                includeAllFoldersOnSearch: true,
                sortField: sortField,
                sortOrder: sortOrder
            )
            .filter { $0.id != folderID }
        }

        return DocumentLibraryQuery.filterAndSortFolders(
            library.folders,
            parentID: nil,
            searchText: searchText,
            includeAllFoldersOnSearch: true,
            sortField: sortField,
            sortOrder: sortOrder
        )
    }

    private var displayedDocuments: [ScannedDocument] {
        DocumentLibraryQuery.filterAndSortDocuments(
            library.documents,
            inFolder: folderID,
            searchText: searchText,
            searchScope: effectiveSearchScope,
            sortField: sortField,
            sortOrder: sortOrder
        )
    }

    private var isBrowseScopeEmpty: Bool {
        if isInsideFolder {
            return library.documents(inFolder: folderID).isEmpty
        }
        return library.documents.isEmpty && library.folders.isEmpty
    }

    private var hasAnyVisibleItems: Bool {
        !displayedFolders.isEmpty || !displayedDocuments.isEmpty
    }

    private var rootFolderCount: Int {
        library.folders.filter { $0.parentID == nil }.count
    }

    private var allVisibleItemsSelected: Bool {
        let hasVisible = !displayedFolders.isEmpty || !displayedDocuments.isEmpty
        guard hasVisible else { return false }
        return displayedFolders.allSatisfy { selectedFolderIDs.contains($0.id) }
            && displayedDocuments.allSatisfy { selectedDocumentIDs.contains($0.id) }
    }

    private var totalSelectedCount: Int {
        selectedFolderIDs.count + selectedDocumentIDs.count
    }

    private var resolvedBatchExportItems: [BatchExportDocumentItem] {
        BatchExportEngine.resolveItems(
            selectedFolderIDs: selectedFolderIDs,
            selectedDocumentIDs: selectedDocumentIDs,
            folders: displayedFolders,
            allFolders: library.folders,
            documents: library.documents
        )
    }

    private var selectedFoldersContainDocuments: Bool {
        selectedFolderIDs.contains { library.documentCount(inFolder: $0) > 0 }
    }

    var body: some View {
        libraryMainView
            .onAppear {
                tabBarExpansionCoordinator?.expandTabBar(collapseState: tabBarCollapseState)
                tabBarCollapseState?.expand()
                library.verifyFilesOnDisk()
            }
            .onDisappear {
                tabBarExpansionCoordinator?.setMinimizationSuppressed(false, token: selectionSuppressionToken)
            }
            .onChange(of: isSelecting) { _, selecting in
                tabBarExpansionCoordinator?.setMinimizationSuppressed(selecting, token: selectionSuppressionToken)
                if selecting {
                    tabBarCollapseState?.expand()
                }
            }
            .onChange(of: showingSearchBar) { _, _ in
                tabBarExpansionCoordinator?.expandTabBar(collapseState: tabBarCollapseState)
                tabBarCollapseState?.expand()
            }
            .onChange(of: selectedDocumentID) { _, _ in
                tabBarExpansionCoordinator?.expandTabBar(collapseState: tabBarCollapseState)
                tabBarCollapseState?.expand()
            }
            .onChange(of: selectedFolderID) { _, _ in
                tabBarExpansionCoordinator?.expandTabBar(collapseState: tabBarCollapseState)
                tabBarCollapseState?.expand()
            }
            .onChange(of: library.folders) { _, _ in
                if let folderID, library.folder(id: folderID) == nil {
                    dismiss()
                }
                pruneSelectionToVisibleItems()
            }
            .onChange(of: library.documents) { _, _ in
                pruneSelectionToVisibleItems()
            }
            .onChange(of: searchText) { _, _ in
                pruneSelectionToVisibleItems()
            }
            .onChange(of: searchScope) { _, _ in
                pruneSelectionToVisibleItems()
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
            .sheet(item: $moveRequest) { request in
                FolderPickerSheet(
                    title: request.sheetTitle,
                    currentFolderID: request.currentFolderID,
                    showsCurrentCheckmark: request.showsCurrentCheckmark
                ) { targetFolderID in
                    handleMoveDocuments(request.documentIDs, toFolder: targetFolderID)
                }
            }
            .sheet(item: $batchExportRequest) { request in
                BatchExportSheet(request: request) {
                    exitSelectionMode()
                }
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
            .alert("New Folder", isPresented: $showingCreateFolder) {
                TextField("Folder name", text: $newFolderDraft)
                Button("Create") {
                    let draft = newFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    newFolderDraft = ""
                    guard !draft.isEmpty else { return }
                    do {
                        try library.createFolder(name: draft)
                        AppHaptics.success()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .disabled(newFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {
                    newFolderDraft = ""
                }
            } message: {
                Text("Group related scans together in your Documents library.")
            }
            .alert("Rename Folder", isPresented: Binding(
                get: { renamingFolder != nil },
                set: { if !$0 { renamingFolder = nil } }
            )) {
                TextField("Folder name", text: $renameFolderDraft)
                Button("Save") {
                    if let folder = renamingFolder {
                        do {
                            try library.renameFolder(id: folder.id, name: renameFolderDraft)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    renamingFolder = nil
                }
                Button("Cancel", role: .cancel) { renamingFolder = nil }
            }
            .confirmationDialog(
                folderDeleteDialogTitle,
                isPresented: Binding(
                    get: { deletingFolder != nil },
                    set: { if !$0 { deletingFolder = nil } }
                ),
                titleVisibility: .visible,
                presenting: deletingFolder
            ) { folder in
                let docCount = library.documentCount(inFolder: folder.id)
                if docCount > 0 {
                    Button("Ungroup Documents") {
                        deleteFolder(folder, deleteDocuments: false)
                    }
                    Button(
                        docCount == 1 ? "Delete Folder & 1 Document" : "Delete Folder & \(docCount) Documents",
                        role: .destructive
                    ) {
                        deleteFolder(folder, deleteDocuments: true)
                    }
                } else {
                    Button("Delete Folder", role: .destructive) {
                        deleteFolder(folder, deleteDocuments: false)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { folder in
                let docCount = library.documentCount(inFolder: folder.id)
                if docCount > 0 {
                    Text("“\(folder.name)” contains \(docCount == 1 ? "1 document" : "\(docCount) documents"). Choose whether to keep them ungrouped or delete them from \(DocumentFileStore.filesDisplayPath).")
                } else {
                    Text("Delete the empty folder “\(folder.name)”?")
                }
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
            .confirmationDialog(
                batchDeleteDialogTitle,
                isPresented: $confirmingBatchDelete,
                titleVisibility: .visible
            ) {
                if !selectedFolderIDs.isEmpty && selectedFoldersContainDocuments {
                    Button(
                        selectedDocumentIDs.isEmpty
                            ? "Delete Folders & Ungroup Docs"
                            : "Delete Selected & Ungroup Folder Docs",
                        role: .destructive
                    ) {
                        performBatchDelete(deleteFolderDocuments: false)
                    }
                    Button("Delete Everything", role: .destructive) {
                        performBatchDelete(deleteFolderDocuments: true)
                    }
                } else {
                    Button("Delete", role: .destructive) {
                        performBatchDelete(deleteFolderDocuments: true)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(batchDeleteDialogMessage)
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
                get: { !isInsideFolder && library.loadRecoveryMessage != nil },
                set: { if !$0 { library.loadRecoveryMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(library.loadRecoveryMessage ?? "")
            }
    }

    private var libraryMainView: some View {
        let summary = library.storageSummary(forFolder: folderID)
        let folders = displayedFolders
        let docs = displayedDocuments

        return VStack(spacing: 0) {
            if showingSearchBar {
                VStack(spacing: 8) {
                    inlineSearchBar
                    if isInsideFolder {
                        searchScopePicker
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if !isSearchActive && isBrowseScopeEmpty {
                ScrollView {
                    VStack(spacing: 14) {
                        ScanSummaryCard(
                            summary: summary,
                            folderCount: isInsideFolder ? 0 : rootFolderCount
                        )
                        emptyStateView
                    }
                    .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, BroLayoutMetrics.tabBarScrollClearance)
                }
                .scrollDismissesKeyboard(.interactively)
                .broTrackTabBarScroll()
                .refreshable {
                    library.verifyFilesOnDisk()
                }
            } else if isSearchActive && !hasAnyVisibleItems {
                ScrollView {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.vertical, 40)
                }
                .scrollDismissesKeyboard(.interactively)
                .broTrackTabBarScroll()
            } else {
                LibraryCollectionView(
                    folderID: folderID,
                    folders: folders,
                    documents: docs,
                    library: library,
                    summary: summary,
                    totalFolderCount: rootFolderCount,
                    isInsideFolder: isInsideFolder,
                    parentDestinationName: parentDestinationName,
                    isSearching: isSearchActive,
                    showsViewModePicker: hasAnyVisibleItems,
                    viewMode: viewMode,
                    isSelecting: isSelecting,
                    selectedFolderIDs: selectedFolderIDs,
                    selectedDocumentIDs: selectedDocumentIDs,
                    filesystemRevision: library.filesystemRevision,
                    preset: appearance.preset,
                    collapseState: tabBarCollapseState,
                    onChangeViewMode: { mode in
                        viewMode = mode
                    },
                    onExpandTabBar: {
                        tabBarExpansionCoordinator?.expandTabBar(collapseState: tabBarCollapseState)
                    },
                    onRefresh: {
                        library.verifyFilesOnDisk()
                    },
                    onOpenFolder: { id in
                        selectedFolderID = id
                    },
                    onToggleSelectFolder: { id in
                        toggleFolderSelection(for: id)
                    },
                    onBeginSelectingFolder: { id in
                        AppHaptics.selection()
                        withAnimation(.snappy(duration: 0.2)) {
                            isSelecting = true
                            selectedFolderIDs = [id]
                            selectedDocumentIDs.removeAll()
                        }
                    },
                    onRenameFolder: { folder in
                        renameFolderDraft = folder.name
                        renamingFolder = folder
                    },
                    onDeleteFolder: { folder in
                        deletingFolder = folder
                    },
                    onOpenDocument: { id in
                        selectedDocumentID = id
                    },
                    onToggleSelectDocument: { id in
                        toggleSelection(for: id)
                    },
                    onBeginSelectingDocument: { id in
                        AppHaptics.selection()
                        withAnimation(.snappy(duration: 0.2)) {
                            isSelecting = true
                            selectedFolderIDs.removeAll()
                            selectedDocumentIDs = [id]
                        }
                    },
                    onMoveDocument: { doc in
                        moveRequest = MoveDocumentsRequest(
                            documentIDs: [doc.id],
                            currentFolderID: doc.folderID,
                            showsCurrentCheckmark: true
                        )
                    },
                    onRenameDocument: { doc in
                        renameDraft = doc.title
                        renamingDocument = doc
                    },
                    onDeleteDocument: { doc in
                        deletingDocument = doc
                    },
                    onDropDocumentsToFolder: { docIDs, targetFolderID in
                        handleMoveDocuments(docIDs, toFolder: targetFolderID)
                    },
                    onDropDocumentsToParent: { docIDs in
                        handleMoveDocuments(docIDs, toFolder: currentFolder?.parentID)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(BroColor.paper)
        .tint(BroColor.accent)
        .navigationTitle(navigationBarTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .navigationDestination(item: $selectedDocumentID) { docID in
            DocumentDetailView(documentID: docID)
        }
        .navigationDestination(item: $selectedFolderID) { targetFolderID in
            HomeView(
                folderID: targetFolderID,
                initialViewMode: viewMode,
                initialSortField: sortField,
                initialSortOrder: sortOrder
            )
        }
        .broFloatingActionOverlay(isVisible: !isSelecting) {
            captureFloatingMenu
        }
        .overlay(alignment: .bottom) {
            if isSelecting {
                selectionActionBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if isImporting {
                ZStack {
                    Color.black.opacity(0.22).ignoresSafeArea()
                    VStack(spacing: BroSpacing.md) {
                        ProgressView()
                            .tint(BroColor.accent)
                        Text("Saving document…")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(BroSpacing.xxl)
                    .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous))
                }
            }
        }
        .toolbar {
            if isSelecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        exitSelectionMode()
                    }
                    .accessibilityIdentifier("home.selectCancel")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button(allVisibleItemsSelected ? "Deselect All" : "Select All") {
                        AppHaptics.selection()
                        if allVisibleItemsSelected {
                            selectedFolderIDs.removeAll()
                            selectedDocumentIDs.removeAll()
                        } else {
                            selectedFolderIDs = Set(displayedFolders.map(\.id))
                            selectedDocumentIDs = Set(displayedDocuments.map(\.id))
                        }
                    }
                    .disabled(displayedFolders.isEmpty && displayedDocuments.isEmpty)
                    .accessibilityIdentifier("home.selectAll")
                }
            } else {
                if !isInsideFolder {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: BroSpacing.sm) {
                            Image(systemName: "doc.viewfinder.fill")
                                .foregroundStyle(BroColor.accent)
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
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !displayedDocuments.isEmpty || !displayedFolders.isEmpty {
                        selectModeButton
                    }
                    sortMenuButton
                    searchToggleButton
                }
            }
        }
    }

    private var navigationBarTitle: String {
        if isSelecting {
            return totalSelectedCount == 0 ? "Select Items" : "\(totalSelectedCount) Selected"
        }
        if let currentFolder {
            return currentFolder.name
        }
        return ""
    }

    private var batchDeleteDialogTitle: String {
        let folderCount = selectedFolderIDs.count
        let docCount = selectedDocumentIDs.count
        switch (folderCount, docCount) {
        case (0, let d):
            return d == 1 ? "Delete 1 document?" : "Delete \(d) documents?"
        case (let f, 0):
            return f == 1 ? "Delete 1 folder?" : "Delete \(f) folders?"
        case (let f, let d):
            let fLabel = f == 1 ? "1 folder" : "\(f) folders"
            let dLabel = d == 1 ? "1 document" : "\(d) documents"
            return "Delete \(fLabel) & \(dLabel)?"
        }
    }

    private var batchDeleteDialogMessage: String {
        if !selectedFolderIDs.isEmpty && selectedFoldersContainDocuments {
            let folderDocCount = selectedFolderIDs.reduce(0) { $0 + library.documentCount(inFolder: $1) }
            let folderDocsLabel = folderDocCount == 1 ? "1 document" : "\(folderDocCount) documents"
            if selectedDocumentIDs.isEmpty {
                return "Selected folders contain \(folderDocsLabel). Choose whether to ungroup them or delete everything from \(DocumentFileStore.filesDisplayPath)."
            }
            return "Selected folders also contain \(folderDocsLabel). Choose whether to ungroup folder documents or delete everything from \(DocumentFileStore.filesDisplayPath)."
        }
        if !selectedFolderIDs.isEmpty && selectedDocumentIDs.isEmpty {
            return selectedFolderIDs.count == 1
                ? "Delete the selected empty folder?"
                : "Delete the \(selectedFolderIDs.count) selected empty folders?"
        }
        return "This deletes the selected items and all their converted files from \(DocumentFileStore.filesDisplayPath)."
    }

    private var folderDeleteDialogTitle: String {
        guard let deletingFolder else { return "Delete Folder?" }
        return "Delete “\(deletingFolder.name)”?"
    }

    private var selectModeButton: some View {
        Button {
            AppHaptics.selection()
            withAnimation(.snappy(duration: 0.2)) {
                isSelecting = true
                selectedFolderIDs.removeAll()
                selectedDocumentIDs.removeAll()
            }
        } label: {
            Image(systemName: "checkmark.circle")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("Select items")
        .accessibilityIdentifier("home.selectToggle")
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

            TextField(
                isInsideFolder ? "Search folder or all documents" : "Search folders, documents, or formats",
                text: $searchText
            )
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
        .padding(.horizontal, BroSpacing.md)
        .padding(.vertical, 10)
        .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.tile, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BroRadius.tile, style: .continuous)
                .stroke(isSearchFocused ? BroColor.accent : BroColor.border, lineWidth: BroBorder.standard)
        )
    }

    private var searchScopePicker: some View {
        Picker("Search Scope", selection: $searchScope) {
            Text(currentFolder?.name ?? "This Folder").tag(DocumentSearchScope.currentFolder)
            Text("All Documents").tag(DocumentSearchScope.allDocuments)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("home.searchScope")
    }

    private var selectionActionBar: some View {
        let exportItems = resolvedBatchExportItems
        let canExport = !exportItems.isEmpty
        let canMove = !selectedDocumentIDs.isEmpty && selectedFolderIDs.isEmpty
        let canDelete = totalSelectedCount > 0

        return BroStickyFooterBar {
            HStack(spacing: BroSpacing.sm) {
                Button {
                    batchExportRequest = BatchExportRequest(items: exportItems)
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.regular)
                .disabled(!canExport)
                .accessibilityIdentifier("home.selectionExport")

                Button {
                    let selectedDocs = displayedDocuments.filter { selectedDocumentIDs.contains($0.id) }
                    let distinctFolderIDs = Set(selectedDocs.map(\.folderID))
                    let commonFolderID = distinctFolderIDs.count == 1 ? (distinctFolderIDs.first ?? nil) : nil
                    moveRequest = MoveDocumentsRequest(
                        documentIDs: selectedDocumentIDs,
                        currentFolderID: commonFolderID,
                        showsCurrentCheckmark: distinctFolderIDs.count == 1
                    )
                } label: {
                    Label("Move", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broSecondary)
                .controlSize(.regular)
                .disabled(!canMove)
                .accessibilityIdentifier("home.selectionMove")

                Button(role: .destructive) {
                    confirmingBatchDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broSecondary)
                .controlSize(.regular)
                .disabled(!canDelete)
                .accessibilityIdentifier("home.selectionDelete")
            }
        }
    }

    @ViewBuilder
    private var captureMenuItems: some View {
        if !isInsideFolder {
            Button("New Folder", systemImage: "folder.badge.plus") {
                newFolderDraft = ""
                showingCreateFolder = true
            }
            Divider()
        }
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

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                isInsideFolder ? "This folder is empty" : "No documents yet",
                systemImage: isInsideFolder ? "folder" : "doc.viewfinder"
            )
        } description: {
            Text(
                isInsideFolder
                    ? "Scan or import documents here, or drag documents from Documents into this folder."
                    : "Scan paper documents or import photos and files, edit pages, and export as JPEG or PDF saved directly in Files."
            )
        } actions: {
            Menu {
                captureMenuItems
            } label: {
                Label("Add Document", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BroColor.onAccent)
                    .padding(.horizontal, BroSpacing.xl)
                    .padding(.vertical, BroSpacing.md)
                    .frame(minHeight: BroLayoutMetrics.minimumHitSize)
                    .glassEffect(
                        .regular.tint(BroColor.glassTint(BroColor.accent)).interactive(),
                        in: .capsule
                    )
            }
            .accessibilityIdentifier("home.emptyAdd")
        }
        .padding(.top, BroSpacing.xxl)
    }

    private var captureFloatingMenu: some View {
        Menu {
            captureMenuItems
        } label: {
            BroFloatingActionButtonLabel()
        }
        .accessibilityLabel("Add document")
        .accessibilityIdentifier("home.add")
    }

    private func toggleFolderSelection(for folderID: UUID) {
        AppHaptics.selection()
        if selectedFolderIDs.contains(folderID) {
            selectedFolderIDs.remove(folderID)
        } else {
            selectedFolderIDs.insert(folderID)
        }
    }

    private func toggleSelection(for docID: UUID) {
        AppHaptics.selection()
        if selectedDocumentIDs.contains(docID) {
            selectedDocumentIDs.remove(docID)
        } else {
            selectedDocumentIDs.insert(docID)
        }
    }

    private func exitSelectionMode() {
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = false
            selectedFolderIDs.removeAll()
            selectedDocumentIDs.removeAll()
        }
    }

    private func pruneSelectionToVisibleItems() {
        guard isSelecting else { return }
        let visibleFolderIDs = Set(displayedFolders.map(\.id))
        selectedFolderIDs.formIntersection(visibleFolderIDs)
        let visibleDocIDs = Set(displayedDocuments.map(\.id))
        selectedDocumentIDs.formIntersection(visibleDocIDs)
    }

    private func performBatchDelete(deleteFolderDocuments: Bool) {
        let folderIDs = selectedFolderIDs
        let docIDs = selectedDocumentIDs
        do {
            try library.deleteSelection(
                folderIDs: folderIDs,
                documentIDs: docIDs,
                deleteFolderDocuments: deleteFolderDocuments
            )
            AppHaptics.success()
            exitSelectionMode()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleMoveDocuments(_ docIDs: Set<UUID>, toFolder targetFolderID: UUID?) {
        do {
            try library.moveDocuments(docIDs, toFolder: targetFolderID)
            AppHaptics.success()
            if isSelecting {
                if selectedFolderIDs.isEmpty
                    && !selectedDocumentIDs.isEmpty
                    && selectedDocumentIDs.isSubset(of: docIDs) {
                    exitSelectionMode()
                } else {
                    selectedDocumentIDs.subtract(docIDs)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteFolder(_ folder: DocumentFolder, deleteDocuments: Bool) {
        do {
            try library.deleteFolder(id: folder.id, deleteDocuments: deleteDocuments)
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveScannedImages(_ images: [UIImage], title: String? = nil) {
        guard !images.isEmpty else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let doc = try await library.addDocument(images: images, title: title, folderID: folderID)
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
                let doc = try await library.importPickedFiles(files, folderID: folderID)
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
            let images = await DocumentImportPipeline.loadImages(from: items)
            guard !images.isEmpty else {
                errorMessage = "Couldn’t load the selected photos."
                return
            }
            do {
                let doc = try await library.addDocument(images: images, folderID: folderID)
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
