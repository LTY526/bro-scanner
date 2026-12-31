import Foundation
import SwiftUI
import Testing
import UIKit
@testable import BroScanner

@Suite("BroDesign Sync, Palette Parity & AppearanceStore")
struct BroDesignAdoptionTests {
    private struct RGBA: Equatable {
        let r: Int
        let g: Int
        let b: Int
        let a: Int
    }

    private func resolveRGBA(_ color: UIColor, style: UIUserInterfaceStyle) -> RGBA {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let resolved = color.resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        let ok = resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        #expect(ok)
        return RGBA(
            r: Int((r * 255.0).rounded()),
            g: Int((g * 255.0).rounded()),
            b: Int((b * 255.0).rounded()),
            a: Int((a * 255.0).rounded())
        )
    }

    @Test("Default preset is Indigo and matches AccentColor.colorset literal RGBA in Light and Dark")
    func defaultPresetAndAccentColorsetMatchLiteralRGBA() throws {
        #expect(BroDesignDefaults.defaultPreset == .indigo)

        let expectedLight = RGBA(r: 0x43, g: 0x38, b: 0xCA, a: 0xFF) // #4338CA
        let expectedDark = RGBA(r: 0xA5, g: 0xB4, b: 0xFC, a: 0xFF)  // #A5B4FC

        let indigoPalette = BroPreset.indigo.palette
        #expect(resolveRGBA(indigoPalette.accentUIColor, style: .light) == expectedLight)
        #expect(resolveRGBA(indigoPalette.accentUIColor, style: .dark) == expectedDark)

        let assetAccent = try #require(
            UIColor(named: "AccentColor", in: Bundle.main, compatibleWith: nil)
        )
        #expect(resolveRGBA(assetAccent, style: .light) == expectedLight)
        #expect(resolveRGBA(assetAccent, style: .dark) == expectedDark)
    }

    @Test("AA-hardened Ocean Light accent and Light negative status match literal RGBA")
    func aaHardenedTokensMatchLiteralRGBA() {
        let oceanLight = resolveRGBA(BroPreset.ocean.palette.accentUIColor, style: .light)
        #expect(oceanLight == RGBA(r: 0x0E, g: 0x74, b: 0x90, a: 0xFF)) // #0E7490

        let negativeLight = resolveRGBA(BroColor.statusNegativeUIColor, style: .light)
        #expect(negativeLight == RGBA(r: 0xB9, g: 0x1C, b: 0x1C, a: 0xFF)) // #B91C1C
    }

    @Test("AppearanceStore persists mode and preset keys, respects BRO_SCANNER_TEST_STORE, and drives BroActivePalette live")
    @MainActor
    func appearanceStorePersistenceIsolationAndLiveSwitching() throws {
        let suiteName = "bro-scanner-appearance-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let previousActivePreset = BroActivePalette.shared.preset
        defer { BroActivePalette.shared.preset = previousActivePreset }

        // Defaults: .system mode, .indigo preset
        let store = AppearanceStore(defaults: defaults, syncsActivePalette: true)
        #expect(store.mode == .system)
        #expect(store.preset == .indigo)
        #expect(BroActivePalette.shared.preset == .indigo)
        #expect(!store.isIsolated)

        // Mutate mode & preset and verify exact storage keys + live BroActivePalette updates
        store.mode = .dark
        store.preset = .ocean
        #expect(defaults.string(forKey: "broscanner.appearance.mode") == "dark")
        #expect(defaults.string(forKey: "broscanner.appearance.preset") == "ocean")
        #expect(BroActivePalette.shared.preset == .ocean)
        #expect(
            resolveRGBA(UIColor(BroColor.accent), style: .light)
                == resolveRGBA(BroPreset.ocean.palette.accentUIColor, style: .light)
        )

        // Reload from persisted defaults
        let reloaded = AppearanceStore(defaults: defaults, syncsActivePalette: false)
        #expect(reloaded.mode == .dark)
        #expect(reloaded.preset == .ocean)

        // Live switch through every preset updates BroActivePalette & BroColor.accent
        for preset in BroPreset.allCases {
            store.preset = preset
            #expect(BroActivePalette.shared.preset == preset)
            #expect(
                resolveRGBA(UIColor(BroColor.accent), style: .light)
                    == resolveRGBA(preset.palette.accentUIColor, style: .light)
            )
            #expect(
                resolveRGBA(UIColor(BroColor.accent), style: .dark)
                    == resolveRGBA(preset.palette.accentUIColor, style: .dark)
            )
        }

        // BRO_SCANNER_TEST_STORE isolation uses nil defaults
        let isolated = AppearanceStore(
            environment: ["BRO_SCANNER_TEST_STORE": "temporary"],
            syncsActivePalette: false
        )
        #expect(isolated.isIsolated)
        #expect(isolated.mode == .system)
        #expect(isolated.preset == .indigo)

        // Reset clears keys and restores defaults
        store.resetDefaults()
        #expect(store.mode == .system)
        #expect(store.preset == .indigo)
        #expect(defaults.string(forKey: "broscanner.appearance.mode") == nil)
        #expect(defaults.string(forKey: "broscanner.appearance.preset") == nil)
    }

    @Test("bro-design v0.1.5 FAB layout metrics, safe-area-clamped minimized offset, and vertical shift")
    func fabLayoutMetricsAndMinimizedClamping() {
        #expect(BroLayoutMetrics.fabSize == 48)
        #expect(BroLayoutMetrics.fabTrailingPadding == 28)
        #expect(BroLayoutMetrics.fabBottomPadding == 16)
        #expect(BroLayoutMetrics.fabMinimizedBottomFloor == 12)
        #expect(BroLayoutMetrics.fabMinimizedTargetOffset == 55)

        // Face ID iPhone (83pt bottom safe area): 83 - 55 = 28pt bottom edge (1:1 mirror of 48pt pill)
        #expect(BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 83) == -55)
        // Compact / non-Face-ID safe area (49pt): clamps to floor (12 - 49 = -37)
        #expect(BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 49) == -37)
        // Zero safe area: stays +12pt above bottom edge
        #expect(BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 0) == 12)

        // Vertical offset avoids SwiftUI negative-padding height clamping on 48pt FAB
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 83) == 71)
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 49) == 53)
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 0) == 4)
    }

    @Test("TabBarExpansionCoordinator suppresses minimization during selection and pulses expand on transitions")
    @MainActor
    func tabBarExpansionCoordinatorBehavior() async {
        let coordinator = TabBarExpansionCoordinator()
        let collapseState = BroTabBarCollapseState()
        let owner = UUID()
        let token = UUID()

        collapseState.activateScrollOwner(owner)
        collapseState.setMinimized(true, ownerID: owner)
        #expect(collapseState.isMinimized == true)
        #expect(coordinator.minimizeBehavior == .onScrollDown)

        coordinator.setMinimizationSuppressed(true, token: token)
        #expect(coordinator.minimizeBehavior == .never)

        coordinator.setMinimizationSuppressed(false, token: token)
        #expect(coordinator.minimizeBehavior == .onScrollDown)

        coordinator.expandTabBar(collapseState: collapseState, duration: .milliseconds(25))
        #expect(collapseState.isMinimized == false)
        #expect(coordinator.minimizeBehavior == .never)

        try? await Task.sleep(for: .milliseconds(60))
        #expect(coordinator.minimizeBehavior == .onScrollDown)
    }

    @Test("LibraryCollectionViewController enforces active-owner gating, bottom-inset scrollableRange, drag gating, and mode/folder resets")
    @MainActor
    func libraryCollectionViewScrollCoordination() {
        let store = DocumentFileStore(environment: ["BRO_SCANNER_TEST_STORE": "scroll-\(UUID().uuidString)"])
        let library = DocumentLibraryStore(fileStore: store)
        let collapseState = BroTabBarCollapseState()
        let folderA = UUID()
        let folderB = UUID()

        func makeProps(
            folderID: UUID? = nil,
            isInsideFolder: Bool = false,
            viewMode: LibraryViewMode = .list,
            isSearching: Bool = false
        ) -> LibraryCollectionView {
            LibraryCollectionView(
                folderID: folderID,
                folders: [],
                documents: [],
                library: library,
                summary: .empty,
                totalFolderCount: 0,
                isInsideFolder: isInsideFolder,
                parentDestinationName: "Documents",
                isSearching: isSearching,
                showsViewModePicker: true,
                viewMode: viewMode,
                isSelecting: false,
                selectedFolderIDs: [],
                selectedDocumentIDs: [],
                filesystemRevision: 0,
                preset: .indigo,
                collapseState: collapseState,
                onChangeViewMode: { _ in },
                onExpandTabBar: {},
                onRefresh: {},
                onOpenFolder: { _ in },
                onToggleSelectFolder: { _ in },
                onBeginSelectingFolder: { _ in },
                onRenameFolder: { _ in },
                onDeleteFolder: { _ in },
                onOpenDocument: { _ in },
                onToggleSelectDocument: { _ in },
                onBeginSelectingDocument: { _ in },
                onMoveDocument: { _ in },
                onRenameDocument: { _ in },
                onDeleteDocument: { _ in },
                onDropDocumentsToFolder: { _, _ in },
                onDropDocumentsToParent: { _ in }
            )
        }

        // Drag-flocking active drag suppresses user-scroll minimization
        #expect(
            LibraryCollectionViewController.isUserScrollActive(
                isTracking: true,
                isDragging: true,
                isDecelerating: false,
                hasActiveDrag: true
            ) == false
        )
        #expect(
            LibraryCollectionViewController.isUserScrollActive(
                isTracking: false,
                isDragging: true,
                isDecelerating: false,
                hasActiveDrag: false
            ) == true
        )
        #expect(
            LibraryCollectionViewController.isUserScrollActive(
                isTracking: false,
                isDragging: false,
                isDecelerating: false,
                hasActiveDrag: false
            ) == false
        )

        let vc = LibraryCollectionViewController(props: makeProps(folderID: folderA, isInsideFolder: true))
        vc.loadViewIfNeeded()

        // Before viewDidAppear, VC is not active owner -> cannot minimize
        let insets = UIEdgeInsets(top: 100, left: 0, bottom: 171, right: 0) // 83 safe area + 88 tabBarScrollClearance
        vc.processScrollMetrics(contentOffsetY: -90, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        vc.processScrollMetrics(contentOffsetY: -50, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        #expect(collapseState.isMinimized == false)

        // Activate via viewDidAppear -> content (650) + top (100) < bounds (800), so scrollability relies on adjustedContentInset.bottom (171) -> scrollableRange = 121
        vc.viewDidAppear(false)
        vc.processScrollMetrics(contentOffsetY: -90, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        vc.processScrollMetrics(contentOffsetY: -60, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        #expect(collapseState.isMinimized == true)

        // Non-user scroll (e.g. programmatic/drag auto-scroll) does not flip state
        vc.processScrollMetrics(contentOffsetY: -90, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: false)
        #expect(collapseState.isMinimized == true)

        // Switching viewMode resets tracker and expands tab bar
        vc.apply(props: makeProps(folderID: folderA, isInsideFolder: true, viewMode: .grid))
        #expect(collapseState.isMinimized == false)

        // Re-minimize, then change folder context -> resets and expands
        vc.processScrollMetrics(contentOffsetY: -90, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        vc.processScrollMetrics(contentOffsetY: -55, adjustedContentInset: insets, contentSizeHeight: 650, boundsHeight: 800, isUserScrolling: true)
        #expect(collapseState.isMinimized == true)

        vc.apply(props: makeProps(folderID: folderB, isInsideFolder: true, viewMode: .grid))
        #expect(collapseState.isMinimized == false)

        // Top pull-to-refresh negative bounce snapping back to 0 never falsely minimizes
        vc.processScrollMetrics(contentOffsetY: -160, adjustedContentInset: insets, contentSizeHeight: 1200, boundsHeight: 800, isUserScrolling: true)
        vc.processScrollMetrics(contentOffsetY: -100, adjustedContentInset: insets, contentSizeHeight: 1200, boundsHeight: 800, isUserScrolling: true)
        #expect(collapseState.isMinimized == false)

        // Deactivate via viewWillDisappear -> subsequent callbacks cannot mutate state
        vc.viewWillDisappear(false)
        vc.processScrollMetrics(contentOffsetY: -90, adjustedContentInset: insets, contentSizeHeight: 1200, boundsHeight: 800, isUserScrolling: true)
        vc.processScrollMetrics(contentOffsetY: -40, adjustedContentInset: insets, contentSizeHeight: 1200, boundsHeight: 800, isUserScrolling: true)
        #expect(collapseState.isMinimized == false)
    }
}
