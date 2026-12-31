import SwiftUI
import UIKit

enum LibraryBrowserSection: Int, Hashable, Sendable {
    case header
    case folders
    case documents
}

enum LibraryBrowserItem: Hashable, Sendable {
    case header
    case folder(UUID)
    case document(UUID)
}

private struct HeaderRenderSignature: Equatable {
    let summary: DocumentStorageSummary
    let totalFolderCount: Int
    let isInsideFolder: Bool
    let isSearching: Bool
    let showsViewModePicker: Bool
    let viewMode: LibraryViewMode
    let preset: BroPreset
}

private struct FolderRenderSignature: Equatable {
    let folder: DocumentFolder
    let documentCount: Int
    let totalBytes: Int64
    let coverDocumentIDs: [UUID]
    let coverRevisions: [Int]
    let filesystemRevision: Int
    let viewMode: LibraryViewMode
    let isSelecting: Bool
    let isSelected: Bool
    let isDropTarget: Bool
    let preset: BroPreset
}

private struct DocumentRenderSignature: Equatable {
    let document: ScannedDocument
    let filesystemRevision: Int
    let folderBadgeName: String?
    let viewMode: LibraryViewMode
    let isSelecting: Bool
    let isSelected: Bool
    let preset: BroPreset
}

struct LibraryCollectionView: UIViewControllerRepresentable {
    let folderID: UUID?
    let folders: [DocumentFolder]
    let documents: [ScannedDocument]
    let library: DocumentLibraryStore
    let summary: DocumentStorageSummary
    let totalFolderCount: Int
    let isInsideFolder: Bool
    let parentDestinationName: String
    let isSearching: Bool
    let showsViewModePicker: Bool
    let viewMode: LibraryViewMode
    let isSelecting: Bool
    let selectedFolderIDs: Set<UUID>
    let selectedDocumentIDs: Set<UUID>
    let filesystemRevision: Int
    let preset: BroPreset
    let collapseState: BroTabBarCollapseState?

    let onChangeViewMode: (LibraryViewMode) -> Void
    let onExpandTabBar: () -> Void
    let onRefresh: () -> Void
    let onOpenFolder: (UUID) -> Void
    let onToggleSelectFolder: (UUID) -> Void
    let onBeginSelectingFolder: (UUID) -> Void
    let onRenameFolder: (DocumentFolder) -> Void
    let onDeleteFolder: (DocumentFolder) -> Void
    let onOpenDocument: (UUID) -> Void
    let onToggleSelectDocument: (UUID) -> Void
    let onBeginSelectingDocument: (UUID) -> Void
    let onMoveDocument: (ScannedDocument) -> Void
    let onRenameDocument: (ScannedDocument) -> Void
    let onDeleteDocument: (ScannedDocument) -> Void
    let onDropDocumentsToFolder: (Set<UUID>, UUID) -> Void
    let onDropDocumentsToParent: (Set<UUID>) -> Void

    func makeUIViewController(context: Context) -> LibraryCollectionViewController {
        LibraryCollectionViewController(props: self)
    }

    func updateUIViewController(_ uiViewController: LibraryCollectionViewController, context: Context) {
        uiViewController.apply(props: self)
    }
}

@MainActor
final class LibraryCollectionViewController: UIViewController,
    UICollectionViewDelegate,
    UICollectionViewDragDelegate,
    UICollectionViewDropDelegate,
    UIDropInteractionDelegate
{
    private var props: LibraryCollectionView
    private var currentViewMode: LibraryViewMode
    private var highlightedDropFolderID: UUID?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<LibraryBrowserSection, LibraryBrowserItem>!
    private var folderByID: [UUID: DocumentFolder] = [:]
    private var documentByID: [UUID: ScannedDocument] = [:]
    private var hasAppliedInitialSnapshot = false

    private var lastHeaderSignature: HeaderRenderSignature?
    private var lastFolderSignatures: [UUID: FolderRenderSignature] = [:]
    private var lastDocumentSignatures: [UUID: DocumentRenderSignature] = [:]

    private let parentDropZoneView = ParentDropZoneBannerView()
    private var isParentDropZoneVisible = false

    private let scrollOwnerID = UUID()
    private var scrollTracker = BroScrollDeltaTracker()

    init(props: LibraryCollectionView) {
        self.props = props
        self.currentViewMode = props.viewMode
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let cv = UICollectionView(frame: .zero, collectionViewLayout: makeLayout(for: currentViewMode))
        cv.translatesAutoresizingMaskIntoConstraints = false
        cv.backgroundColor = .clear
        cv.alwaysBounceVertical = true
        cv.keyboardDismissMode = .interactive
        cv.contentInset.bottom = BroLayoutMetrics.tabBarScrollClearance
        cv.verticalScrollIndicatorInsets.bottom = BroLayoutMetrics.tabBarScrollClearance
        cv.delegate = self
        cv.dragDelegate = self
        cv.dropDelegate = self
        cv.dragInteractionEnabled = !props.isSearching

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(self, action: #selector(handlePullToRefresh(_:)), for: .valueChanged)
        cv.refreshControl = refreshControl

        view.addSubview(cv)
        NSLayoutConstraint.activate([
            cv.topAnchor.constraint(equalTo: view.topAnchor),
            cv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cv.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        self.collectionView = cv

        configureParentDropZone()
        configureDataSource()
        apply(props: props)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scrollTracker.reset()
        props.collapseState?.activateScrollOwner(scrollOwnerID)
        if props.collapseState?.hasNativeTabBarObserver == true,
           props.collapseState?.isMinimized == true {
            props.collapseState?.syncWithNativeTabBar()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        props.collapseState?.deactivateScrollOwner(scrollOwnerID)
    }

    private func configureParentDropZone() {
        parentDropZoneView.translatesAutoresizingMaskIntoConstraints = false
        parentDropZoneView.alpha = 0
        parentDropZoneView.isUserInteractionEnabled = false
        parentDropZoneView.transform = CGAffineTransform(translationX: 0, y: -14).scaledBy(x: 0.96, y: 0.96)
        parentDropZoneView.addInteraction(UIDropInteraction(delegate: self))
        parentDropZoneView.configure(destinationName: props.parentDestinationName, highlightedCount: nil, isVisible: false)

        // Added as a sibling of collectionView on self.view so auto-scrolling cell reuse
        // never reorders cells above the drop banner in UIKit hit-testing.
        view.addSubview(parentDropZoneView)
        NSLayoutConstraint.activate([
            parentDropZoneView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            parentDropZoneView.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                constant: BroLayoutMetrics.screenHorizontalPadding
            ),
            parentDropZoneView.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                constant: -BroLayoutMetrics.screenHorizontalPadding
            )
        ])
    }

    private func setParentDropZoneVisible(_ visible: Bool) {
        let shouldShow = visible && props.isInsideFolder && !props.isSearching
        guard isParentDropZoneVisible != shouldShow else { return }
        isParentDropZoneVisible = shouldShow

        if shouldShow {
            parentDropZoneView.configure(
                destinationName: props.parentDestinationName,
                highlightedCount: nil,
                isVisible: false
            )
            parentDropZoneView.isUserInteractionEnabled = true
            view.bringSubviewToFront(parentDropZoneView)
        } else {
            parentDropZoneView.isUserInteractionEnabled = false
            parentDropZoneView.configure(
                destinationName: props.parentDestinationName,
                highlightedCount: nil,
                isVisible: false
            )
        }

        UIView.animate(
            withDuration: 0.24,
            delay: 0,
            usingSpringWithDamping: 0.86,
            initialSpringVelocity: 0.3,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.parentDropZoneView.alpha = shouldShow ? 1 : 0
            self.parentDropZoneView.transform = shouldShow
                ? .identity
                : CGAffineTransform(translationX: 0, y: -14).scaledBy(x: 0.96, y: 0.96)
        }
    }

    @objc private func handlePullToRefresh(_ sender: UIRefreshControl) {
        scrollTracker.reset(anchorOffsetY: 0)
        props.onExpandTabBar()
        props.collapseState?.expand()
        props.onRefresh()
        sender.endRefreshing()
    }

    private func showsSectionHeaders(for props: LibraryCollectionView) -> Bool {
        if props.isSearching {
            return true
        }
        return !props.folders.isEmpty && !props.documents.isEmpty
    }

    private func makeLayout(for mode: LibraryViewMode) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { [weak self] sectionIndex, _ in
            guard let self,
                  let section = self.dataSource?.sectionIdentifier(for: sectionIndex) else {
                return nil
            }

            switch section {
            case .header:
                let itemSize = NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1.0),
                    heightDimension: .estimated(120)
                )
                let item = NSCollectionLayoutItem(layoutSize: itemSize)
                let group = NSCollectionLayoutGroup.vertical(layoutSize: itemSize, subitems: [item])
                let layoutSection = NSCollectionLayoutSection(group: group)
                layoutSection.contentInsets = NSDirectionalEdgeInsets(
                    top: 8,
                    leading: BroLayoutMetrics.screenHorizontalPadding,
                    bottom: 10,
                    trailing: BroLayoutMetrics.screenHorizontalPadding
                )
                return layoutSection

            case .folders, .documents:
                let layoutSection: NSCollectionLayoutSection
                switch mode {
                case .list:
                    let itemSize = NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(1.0),
                        heightDimension: .estimated(92)
                    )
                    let item = NSCollectionLayoutItem(layoutSize: itemSize)
                    let group = NSCollectionLayoutGroup.vertical(layoutSize: itemSize, subitems: [item])
                    layoutSection = NSCollectionLayoutSection(group: group)
                    layoutSection.interGroupSpacing = 10
                    layoutSection.contentInsets = NSDirectionalEdgeInsets(
                        top: 4,
                        leading: BroLayoutMetrics.screenHorizontalPadding,
                        bottom: 12,
                        trailing: BroLayoutMetrics.screenHorizontalPadding
                    )

                case .grid:
                    let itemSize = NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(0.5),
                        heightDimension: .estimated(240)
                    )
                    let item = NSCollectionLayoutItem(layoutSize: itemSize)
                    let groupSize = NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(1.0),
                        heightDimension: .estimated(240)
                    )
                    let group = NSCollectionLayoutGroup.horizontal(
                        layoutSize: groupSize,
                        repeatingSubitem: item,
                        count: 2
                    )
                    group.interItemSpacing = .fixed(12)
                    layoutSection = NSCollectionLayoutSection(group: group)
                    layoutSection.interGroupSpacing = 12
                    layoutSection.contentInsets = NSDirectionalEdgeInsets(
                        top: 4,
                        leading: BroLayoutMetrics.screenHorizontalPadding,
                        bottom: 14,
                        trailing: BroLayoutMetrics.screenHorizontalPadding
                    )
                }

                if self.showsSectionHeaders(for: self.props) {
                    let headerSize = NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(1.0),
                        heightDimension: .estimated(32)
                    )
                    let header = NSCollectionLayoutBoundarySupplementaryItem(
                        layoutSize: headerSize,
                        elementKind: UICollectionView.elementKindSectionHeader,
                        alignment: .top
                    )
                    layoutSection.boundarySupplementaryItems = [header]
                }

                return layoutSection
            }
        }
    }

    private func configureDataSource() {
        let headerCellReg = UICollectionView.CellRegistration<UICollectionViewCell, Void> { [weak self] cell, _, _ in
            guard let self else { return }
            let currentProps = self.props
            cell.backgroundConfiguration = .clear()
            cell.contentConfiguration = UIHostingConfiguration {
                VStack(spacing: 14) {
                    if !currentProps.isSearching {
                        ScanSummaryCard(
                            summary: currentProps.summary,
                            folderCount: currentProps.isInsideFolder ? 0 : currentProps.totalFolderCount
                        )
                    }

                    if currentProps.showsViewModePicker {
                        Picker(
                            "View Mode",
                            selection: Binding(
                                get: { currentProps.viewMode },
                                set: { currentProps.onChangeViewMode($0) }
                            )
                        ) {
                            ForEach(LibraryViewMode.allCases) { mode in
                                Label(mode.title, systemImage: mode.systemImage).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("home.viewMode")
                    }
                }
                .broTheme(BroTheme.from(palette: currentProps.preset.palette))
            }
            .margins(.all, 0)
            .background(Color.clear)
        }

        let folderCellReg = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [weak self] cell, _, folderID in
            guard let self, let folder = self.folderByID[folderID] else { return }
            let currentProps = self.props
            let docCount = currentProps.library.documentCount(inFolder: folderID)
            let bytes = currentProps.library.totalBytes(inFolder: folderID)
            let covers = currentProps.library.coverDocuments(inFolder: folderID, limit: 4)
            let isDropTarget = self.highlightedDropFolderID == folderID
            let isSelected = currentProps.selectedFolderIDs.contains(folderID)

            cell.backgroundConfiguration = .clear()
            cell.contentConfiguration = UIHostingConfiguration {
                Group {
                    switch currentProps.viewMode {
                    case .list:
                        FolderListRow(
                            folder: folder,
                            documentCount: docCount,
                            totalBytes: bytes,
                            coverDocuments: covers,
                            fileStore: currentProps.library.fileStore,
                            filesystemRevision: currentProps.filesystemRevision,
                            isDropTarget: isDropTarget,
                            isSelecting: currentProps.isSelecting,
                            isSelected: isSelected
                        )
                    case .grid:
                        FolderGridCard(
                            folder: folder,
                            documentCount: docCount,
                            totalBytes: bytes,
                            coverDocuments: covers,
                            fileStore: currentProps.library.fileStore,
                            filesystemRevision: currentProps.filesystemRevision,
                            isDropTarget: isDropTarget,
                            isSelecting: currentProps.isSelecting,
                            isSelected: isSelected
                        )
                    }
                }
                .broTheme(BroTheme.from(palette: currentProps.preset.palette))
            }
            .margins(.all, 0)
            .background(Color.clear)
        }

        let documentCellReg = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [weak self] cell, _, docID in
            guard let self, let doc = self.documentByID[docID] else { return }
            let currentProps = self.props
            let missingCount = currentProps.library.missingConversionCount(for: doc)
            let folderBadgeName: String? = currentProps.isSearching
                ? currentProps.library.folderName(for: doc)
                : nil
            let isSelected = currentProps.selectedDocumentIDs.contains(docID)

            cell.backgroundConfiguration = .clear()
            cell.contentConfiguration = UIHostingConfiguration {
                Group {
                    switch currentProps.viewMode {
                    case .list:
                        DocumentListRow(
                            document: doc,
                            fileStore: currentProps.library.fileStore,
                            filesystemRevision: currentProps.filesystemRevision,
                            missingCount: missingCount,
                            folderBadgeName: folderBadgeName,
                            isSelecting: currentProps.isSelecting,
                            isSelected: isSelected
                        )
                    case .grid:
                        DocumentGridCard(
                            document: doc,
                            fileStore: currentProps.library.fileStore,
                            filesystemRevision: currentProps.filesystemRevision,
                            missingCount: missingCount,
                            folderBadgeName: folderBadgeName,
                            isSelecting: currentProps.isSelecting,
                            isSelected: isSelected
                        )
                    }
                }
                .broTheme(BroTheme.from(palette: currentProps.preset.palette))
            }
            .margins(.all, 0)
            .background(Color.clear)
        }

        let sectionHeaderReg = UICollectionView.SupplementaryRegistration<UICollectionViewCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] supplementaryView, _, indexPath in
            guard let self,
                  let section = self.dataSource?.sectionIdentifier(for: indexPath.section) else {
                return
            }
            let title: String
            let count: Int
            switch section {
            case .header:
                title = ""
                count = 0
            case .folders:
                title = "Folders"
                count = self.props.folders.count
            case .documents:
                title = self.props.isSearching || self.props.isInsideFolder ? "Documents" : "Ungrouped"
                count = self.props.documents.count
            }
            let activePalette = self.props.preset.palette
            supplementaryView.backgroundConfiguration = .clear()
            supplementaryView.contentConfiguration = UIHostingConfiguration {
                LibrarySectionHeaderView(title: title, count: count)
                    .broTheme(BroTheme.from(palette: activePalette))
            }
            .margins(.all, 0)
            .background(Color.clear)
        }

        dataSource = UICollectionViewDiffableDataSource<LibraryBrowserSection, LibraryBrowserItem>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            switch item {
            case .header:
                return collectionView.dequeueConfiguredReusableCell(
                    using: headerCellReg,
                    for: indexPath,
                    item: ()
                )
            case .folder(let folderID):
                return collectionView.dequeueConfiguredReusableCell(
                    using: folderCellReg,
                    for: indexPath,
                    item: folderID
                )
            case .document(let docID):
                return collectionView.dequeueConfiguredReusableCell(
                    using: documentCellReg,
                    for: indexPath,
                    item: docID
                )
            }
        }

        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            guard kind == UICollectionView.elementKindSectionHeader else { return nil }
            return collectionView.dequeueConfiguredReusableSupplementary(
                using: sectionHeaderReg,
                for: indexPath
            )
        }
    }

    func apply(props newProps: LibraryCollectionView) {
        let oldProps = self.props
        let modeChanged = currentViewMode != newProps.viewMode
        let headersToggled = showsSectionHeaders(for: oldProps) != showsSectionHeaders(for: newProps)
        let searchToggled = oldProps.isSearching != newProps.isSearching
        let presetChanged = oldProps.preset != newProps.preset
        let folderContextChanged = oldProps.folderID != newProps.folderID
            || oldProps.isInsideFolder != newProps.isInsideFolder
        let selectionToggled = oldProps.isSelecting != newProps.isSelecting

        if oldProps.collapseState !== newProps.collapseState, view.window != nil {
            oldProps.collapseState?.deactivateScrollOwner(scrollOwnerID)
            newProps.collapseState?.activateScrollOwner(scrollOwnerID)
        }

        self.props = newProps
        self.currentViewMode = newProps.viewMode
        self.folderByID = Dictionary(
            newProps.folders.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        self.documentByID = Dictionary(
            newProps.documents.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        guard isViewLoaded, dataSource != nil else { return }

        collectionView.dragInteractionEnabled = !newProps.isSearching
        if !newProps.isInsideFolder || newProps.isSearching {
            setParentDropZoneVisible(false)
        } else if isParentDropZoneVisible {
            parentDropZoneView.configure(
                destinationName: newProps.parentDestinationName,
                highlightedCount: nil,
                isVisible: true
            )
        }

        var snapshot = NSDiffableDataSourceSnapshot<LibraryBrowserSection, LibraryBrowserItem>()

        let showHeader = !newProps.isSearching || newProps.showsViewModePicker
        if showHeader {
            snapshot.appendSections([.header])
            snapshot.appendItems([.header], toSection: .header)
        }

        if !newProps.folders.isEmpty {
            snapshot.appendSections([.folders])
            snapshot.appendItems(newProps.folders.map { .folder($0.id) }, toSection: .folders)
        }

        if !newProps.documents.isEmpty {
            snapshot.appendSections([.documents])
            snapshot.appendItems(newProps.documents.map { .document($0.id) }, toSection: .documents)
        }

        let existingItems = Set(dataSource.snapshot().itemIdentifiers)
        var itemsToReconfigure: [LibraryBrowserItem] = []

        let newHeaderSignature = HeaderRenderSignature(
            summary: newProps.summary,
            totalFolderCount: newProps.totalFolderCount,
            isInsideFolder: newProps.isInsideFolder,
            isSearching: newProps.isSearching,
            showsViewModePicker: newProps.showsViewModePicker,
            viewMode: newProps.viewMode,
            preset: newProps.preset
        )
        if showHeader, existingItems.contains(.header), lastHeaderSignature != newHeaderSignature {
            itemsToReconfigure.append(.header)
        }
        lastHeaderSignature = showHeader ? newHeaderSignature : nil

        var newFolderSignatures: [UUID: FolderRenderSignature] = [:]
        newFolderSignatures.reserveCapacity(newProps.folders.count)
        for folder in newProps.folders {
            let covers = newProps.library.coverDocuments(inFolder: folder.id, limit: 4)
            let sig = FolderRenderSignature(
                folder: folder,
                documentCount: newProps.library.documentCount(inFolder: folder.id),
                totalBytes: newProps.library.totalBytes(inFolder: folder.id),
                coverDocumentIDs: covers.map(\.id),
                coverRevisions: covers.map(\.revision),
                filesystemRevision: newProps.filesystemRevision,
                viewMode: newProps.viewMode,
                isSelecting: newProps.isSelecting,
                isSelected: newProps.selectedFolderIDs.contains(folder.id),
                isDropTarget: highlightedDropFolderID == folder.id,
                preset: newProps.preset
            )
            newFolderSignatures[folder.id] = sig
            if existingItems.contains(.folder(folder.id)), lastFolderSignatures[folder.id] != sig {
                itemsToReconfigure.append(.folder(folder.id))
            }
        }
        lastFolderSignatures = newFolderSignatures

        var newDocumentSignatures: [UUID: DocumentRenderSignature] = [:]
        newDocumentSignatures.reserveCapacity(newProps.documents.count)
        for doc in newProps.documents {
            let sig = DocumentRenderSignature(
                document: doc,
                filesystemRevision: newProps.filesystemRevision,
                folderBadgeName: newProps.isSearching ? newProps.library.folderName(for: doc) : nil,
                viewMode: newProps.viewMode,
                isSelecting: newProps.isSelecting,
                isSelected: newProps.selectedDocumentIDs.contains(doc.id),
                preset: newProps.preset
            )
            newDocumentSignatures[doc.id] = sig
            if existingItems.contains(.document(doc.id)), lastDocumentSignatures[doc.id] != sig {
                itemsToReconfigure.append(.document(doc.id))
            }
        }
        lastDocumentSignatures = newDocumentSignatures

        let oldItems = dataSource.snapshot().itemIdentifiers
        let structureChanged = oldItems != snapshot.itemIdentifiers

        if !itemsToReconfigure.isEmpty {
            snapshot.reconfigureItems(itemsToReconfigure)
        }

        if structureChanged || !itemsToReconfigure.isEmpty || !hasAppliedInitialSnapshot {
            let animateSnapshot = hasAppliedInitialSnapshot && structureChanged && !modeChanged && !headersToggled
            dataSource.apply(snapshot, animatingDifferences: animateSnapshot)
        }

        // Apply layout changes AFTER dataSource has the new sections so the layout provider
        // never queries stale section indices, and avoid animated layout transitions during
        // structural section changes.
        if modeChanged || headersToggled {
            let animateLayout = hasAppliedInitialSnapshot && modeChanged && !structureChanged && !headersToggled
            collectionView.setCollectionViewLayout(makeLayout(for: newProps.viewMode), animated: animateLayout)
        }

        if presetChanged {
            parentDropZoneView.refreshColors()
        }

        if headersToggled || searchToggled || presetChanged || newProps.folders.count != oldProps.folders.count || newProps.documents.count != oldProps.documents.count {
            refreshVisibleSectionHeaders()
        }

        if hasAppliedInitialSnapshot {
            if modeChanged || searchToggled || headersToggled || folderContextChanged {
                scrollTracker.reset()
                newProps.onExpandTabBar()
                newProps.collapseState?.expand()
            } else if selectionToggled {
                scrollTracker.reset()
            }
        }

        hasAppliedInitialSnapshot = true
    }

    private func refreshVisibleSectionHeaders() {
        let headerIndices = collectionView.indexPathsForVisibleSupplementaryElements(
            ofKind: UICollectionView.elementKindSectionHeader
        )
        for indexPath in headerIndices {
            guard let section = dataSource.sectionIdentifier(for: indexPath.section),
                  let view = collectionView.supplementaryView(
                      forElementKind: UICollectionView.elementKindSectionHeader,
                      at: indexPath
                  ) as? UICollectionViewCell else {
                continue
            }
            let title: String
            let count: Int
            switch section {
            case .header:
                continue
            case .folders:
                title = "Folders"
                count = props.folders.count
            case .documents:
                title = props.isSearching || props.isInsideFolder ? "Documents" : "Ungrouped"
                count = props.documents.count
            }
            let activePalette = props.preset.palette
            view.contentConfiguration = UIHostingConfiguration {
                LibrarySectionHeaderView(title: title, count: count)
                    .broTheme(BroTheme.from(palette: activePalette))
            }
            .margins(.all, 0)
            .background(Color.clear)
        }
    }

    private func setHighlightedDropFolder(_ folderID: UUID?) {
        guard highlightedDropFolderID != folderID else { return }
        let oldID = highlightedDropFolderID
        highlightedDropFolderID = folderID

        var snapshot = dataSource.snapshot()
        var itemsToReconfigure: [LibraryBrowserItem] = []
        if let oldID, snapshot.indexOfItem(.folder(oldID)) != nil {
            itemsToReconfigure.append(.folder(oldID))
            lastFolderSignatures.removeValue(forKey: oldID)
        }
        if let folderID, snapshot.indexOfItem(.folder(folderID)) != nil {
            itemsToReconfigure.append(.folder(folderID))
            lastFolderSignatures.removeValue(forKey: folderID)
        }
        if !itemsToReconfigure.isEmpty {
            snapshot.reconfigureItems(itemsToReconfigure)
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    // MARK: - Scroll Coordination

    static func isUserScrollActive(
        isTracking: Bool,
        isDragging: Bool,
        isDecelerating: Bool,
        hasActiveDrag: Bool
    ) -> Bool {
        (isTracking || isDragging || isDecelerating) && !hasActiveDrag
    }

    func processScrollMetrics(
        contentOffsetY: CGFloat,
        adjustedContentInset: UIEdgeInsets,
        contentSizeHeight: CGFloat,
        boundsHeight: CGFloat,
        isUserScrolling: Bool
    ) {
        guard let collapseState = props.collapseState else { return }

        let normalizedOffsetY = contentOffsetY + adjustedContentInset.top
        let scrollableRange = max(
            0,
            contentSizeHeight
                + adjustedContentInset.top
                + adjustedContentInset.bottom
                - boundsHeight
        )

        if let next = scrollTracker.update(
            offsetY: normalizedOffsetY,
            scrollableRange: scrollableRange,
            isUserScrolling: isUserScrolling
        ) {
            collapseState.setMinimized(next, ownerID: scrollOwnerID)
        } else if collapseState.hasNativeTabBarObserver,
                  collapseState.isMinimized,
                  normalizedOffsetY <= BroScrollDeltaTracker.topZoneThreshold {
            collapseState.syncWithNativeTabBar()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        processScrollMetrics(
            contentOffsetY: scrollView.contentOffset.y,
            adjustedContentInset: scrollView.adjustedContentInset,
            contentSizeHeight: scrollView.contentSize.height,
            boundsHeight: scrollView.bounds.height,
            isUserScrolling: !props.isSelecting && Self.isUserScrollActive(
                isTracking: scrollView.isTracking,
                isDragging: scrollView.isDragging,
                isDecelerating: scrollView.isDecelerating,
                hasActiveDrag: collectionView.hasActiveDrag
            )
        )
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === collectionView,
              props.collapseState?.hasNativeTabBarObserver == true else { return }
        props.collapseState?.syncWithNativeTabBar()
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        guard scrollView === collectionView,
              props.collapseState?.hasNativeTabBarObserver == true else { return }
        props.collapseState?.syncWithNativeTabBar()
    }

    // MARK: - Selection

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }

        switch item {
        case .header:
            break
        case .folder(let folderID):
            if props.isSelecting {
                props.onToggleSelectFolder(folderID)
            } else {
                props.onOpenFolder(folderID)
            }
        case .document(let docID):
            if props.isSelecting {
                props.onToggleSelectDocument(docID)
            } else {
                props.onOpenDocument(docID)
            }
        }
    }

    // MARK: - Context Menus

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !props.isSelecting,
              let indexPath = indexPaths.first,
              let item = dataSource.itemIdentifier(for: indexPath) else {
            return nil
        }

        switch item {
        case .header:
            return nil

        case .folder(let folderID):
            guard folderByID[folderID] != nil else { return nil }
            return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: nil) { [weak self] _ in
                UIMenu(children: [
                    UIAction(title: "Open", image: UIImage(systemName: "folder")) { [weak self] _ in
                        self?.props.onOpenFolder(folderID)
                    },
                    UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
                        guard let self, let folder = self.folderByID[folderID] else { return }
                        self.props.onRenameFolder(folder)
                    },
                    UIAction(title: "Select", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in
                        self?.props.onBeginSelectingFolder(folderID)
                    },
                    UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                        guard let self, let folder = self.folderByID[folderID] else { return }
                        self.props.onDeleteFolder(folder)
                    }
                ])
            }

        case .document(let docID):
            guard documentByID[docID] != nil else { return nil }
            return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: nil) { [weak self] _ in
                UIMenu(children: [
                    UIAction(title: "Open Details", image: UIImage(systemName: "doc.text.magnifyingglass")) { [weak self] _ in
                        self?.props.onOpenDocument(docID)
                    },
                    UIAction(title: "Move to Folder", image: UIImage(systemName: "folder")) { [weak self] _ in
                        guard let self, let doc = self.documentByID[docID] else { return }
                        self.props.onMoveDocument(doc)
                    },
                    UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
                        guard let self, let doc = self.documentByID[docID] else { return }
                        self.props.onRenameDocument(doc)
                    },
                    UIAction(title: "Select", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in
                        self?.props.onBeginSelectingDocument(docID)
                    },
                    UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                        guard let self, let doc = self.documentByID[docID] else { return }
                        self.props.onDeleteDocument(doc)
                    }
                ])
            }
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration configuration: UIContextMenuConfiguration,
        highlightPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        let params = UIPreviewParameters()
        params.backgroundColor = .clear
        params.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: BroRadius.card)
        return UITargetedPreview(view: cell, parameters: params)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        let params = UIPreviewParameters()
        params.backgroundColor = .clear
        params.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: BroRadius.card)
        return UITargetedPreview(view: cell, parameters: params)
    }

    // MARK: - Multi-Item Drag Flocking (UICollectionViewDragDelegate)

    private func makeDragItem(for documentID: UUID) -> UIDragItem {
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = documentID
        return item
    }

    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: any UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard !props.isSearching,
              case .document(let docID) = dataSource.itemIdentifier(for: indexPath) else {
            return []
        }

        AppHaptics.selection()

        if props.isSelecting && props.selectedDocumentIDs.contains(docID) {
            var orderedIDs = [docID]
            for doc in props.documents where doc.id != docID && props.selectedDocumentIDs.contains(doc.id) {
                orderedIDs.append(doc.id)
            }
            return orderedIDs.map(makeDragItem(for:))
        }

        return [makeDragItem(for: docID)]
    }

    func collectionView(
        _ collectionView: UICollectionView,
        itemsForAddingTo session: any UIDragSession,
        at indexPath: IndexPath,
        point: CGPoint
    ) -> [UIDragItem] {
        guard !props.isSearching,
              case .document(let docID) = dataSource.itemIdentifier(for: indexPath) else {
            return []
        }

        let alreadyDragged = session.items.contains { ($0.localObject as? UUID) == docID }
        guard !alreadyDragged else { return [] }

        AppHaptics.selection()
        return [makeDragItem(for: docID)]
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dragPreviewParametersForItemAt indexPath: IndexPath
    ) -> UIDragPreviewParameters? {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        let params = UIDragPreviewParameters()
        params.backgroundColor = .clear
        params.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: BroRadius.card)
        return params
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dragSessionWillBegin session: any UIDragSession
    ) {
        if props.isInsideFolder && !props.isSearching {
            setParentDropZoneVisible(true)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dragSessionDidEnd session: any UIDragSession
    ) {
        setParentDropZoneVisible(false)
        setHighlightedDropFolder(nil)
    }

    // MARK: - Drop onto Parent Banner (UIDropInteractionDelegate)

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        props.isInsideFolder && !props.isSearching && session.localDragSession != nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
        AppHaptics.selection()
        parentDropZoneView.configure(
            destinationName: props.parentDestinationName,
            highlightedCount: max(1, session.items.count),
            isVisible: isParentDropZoneVisible
        )
    }

    func dropInteraction(
        _ interaction: UIDropInteraction,
        sessionDidUpdate session: any UIDropSession
    ) -> UIDropProposal {
        guard props.isInsideFolder && !props.isSearching && session.localDragSession != nil else {
            return UIDropProposal(operation: .cancel)
        }
        parentDropZoneView.configure(
            destinationName: props.parentDestinationName,
            highlightedCount: max(1, session.items.count),
            isVisible: isParentDropZoneVisible
        )
        return UIDropProposal(operation: .move)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        parentDropZoneView.configure(
            destinationName: props.parentDestinationName,
            highlightedCount: nil,
            isVisible: isParentDropZoneVisible
        )
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        setParentDropZoneVisible(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        let draggedIDs = Set(session.items.compactMap { $0.localObject as? UUID })
        setParentDropZoneVisible(false)
        guard !draggedIDs.isEmpty else { return }
        let handler = props.onDropDocumentsToParent
        Task { @MainActor in
            handler(draggedIDs)
        }
    }

    // MARK: - Drop onto Folders (UICollectionViewDropDelegate)

    func collectionView(
        _ collectionView: UICollectionView,
        canHandle session: any UIDropSession
    ) -> Bool {
        !props.isSearching && session.localDragSession != nil
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: any UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        guard !props.isSearching, session.localDragSession != nil else {
            setHighlightedDropFolder(nil)
            return UICollectionViewDropProposal(operation: .forbidden)
        }

        guard let destinationIndexPath,
              case .folder(let folderID) = dataSource.itemIdentifier(for: destinationIndexPath) else {
            setHighlightedDropFolder(nil)
            return UICollectionViewDropProposal(operation: .cancel)
        }

        setHighlightedDropFolder(folderID)
        return UICollectionViewDropProposal(operation: .move, intent: .insertIntoDestinationIndexPath)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidExit session: any UIDropSession
    ) {
        setHighlightedDropFolder(nil)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidEnd session: any UIDropSession
    ) {
        setHighlightedDropFolder(nil)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        performDropWith coordinator: any UICollectionViewDropCoordinator
    ) {
        setHighlightedDropFolder(nil)

        guard let destinationIndexPath = coordinator.destinationIndexPath,
              case .folder(let folderID) = dataSource.itemIdentifier(for: destinationIndexPath) else {
            return
        }

        let targetRect = collectionView.cellForItem(at: destinationIndexPath)?.bounds
            ?? CGRect(x: 0, y: 0, width: 60, height: 60)

        var draggedIDs: Set<UUID> = []
        for item in coordinator.items {
            if let docID = item.dragItem.localObject as? UUID {
                draggedIDs.insert(docID)
            }
            coordinator.drop(item.dragItem, intoItemAt: destinationIndexPath, rect: targetRect)
        }

        guard !draggedIDs.isEmpty else { return }
        let handler = props.onDropDocumentsToFolder
        Task { @MainActor in
            handler(draggedIDs, folderID)
        }
    }
}

@MainActor
private final class ParentDropZoneBannerView: UIView {
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let stackView = UIStackView()
    private var isHighlightedState = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        layer.cornerRadius = BroRadius.presetTile
        layer.cornerCurve = .continuous
        layer.borderWidth = 2
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)

        isAccessibilityElement = true
        accessibilityIdentifier = "home.parentDropZone"

        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 1

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.numberOfLines = 1

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = 12
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(iconView)
        stackView.addArrangedSubview(textStack)

        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)
        ])

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyColors()
        }
        applyColors()
    }

    func configure(destinationName: String, highlightedCount: Int?, isVisible: Bool) {
        let highlighted = highlightedCount != nil
        if let count = highlightedCount {
            let itemWord = count == 1 ? "document" : "documents"
            titleLabel.text = "Release to move \(count) \(itemWord)"
            subtitleLabel.text = "Move up to \(destinationName)"
            iconView.image = UIImage(systemName: "tray.and.arrow.up.fill")
            accessibilityLabel = "Release to move \(count) \(itemWord) up to \(destinationName)"
        } else {
            titleLabel.text = "Drop here to ungroup"
            subtitleLabel.text = "Move up to \(destinationName)"
            iconView.image = UIImage(systemName: "arrow.up.to.line.compact")
            accessibilityLabel = "Drop here to ungroup and move up to \(destinationName)"
        }

        guard isHighlightedState != highlighted else { return }
        isHighlightedState = highlighted

        if isVisible {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.applyColors()
                self.transform = highlighted ? CGAffineTransform(scaleX: 1.02, y: 1.02) : .identity
            }
        } else {
            applyColors()
        }
    }

    func refreshColors() {
        applyColors()
    }

    private func applyColors() {
        let palette = BroActivePalette.shared.palette
        let accent = palette.accentUIColor
        let card = palette.cardUIColor
        let onAccent = palette.onAccentUIColor

        if isHighlightedState {
            backgroundColor = accent
            layer.borderColor = accent.resolvedColor(with: traitCollection).cgColor
            iconView.tintColor = onAccent
            titleLabel.textColor = onAccent
            subtitleLabel.textColor = onAccent.withAlphaComponent(0.82)
        } else {
            backgroundColor = card
            layer.borderColor = accent.withAlphaComponent(0.55).resolvedColor(with: traitCollection).cgColor
            iconView.tintColor = accent
            titleLabel.textColor = .label
            subtitleLabel.textColor = .secondaryLabel
        }
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
