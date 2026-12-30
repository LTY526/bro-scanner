import SwiftUI

@main
struct BroScannerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appearance: AppearanceStore
    @State private var library: DocumentLibraryStore

    init() {
        let env = ProcessInfo.processInfo.environment
        let appearanceStore = AppearanceStore(environment: env, syncsActivePalette: true)
        #if DEBUG
        if env["BRO_SCANNER_TEST_STORE"] != nil {
            if let rawMode = env["BRO_SCANNER_APPEARANCE"],
               let overrideMode = BroAppearanceMode(rawValue: rawMode) {
                appearanceStore.mode = overrideMode
            }
            if let rawPreset = env["BRO_SCANNER_PRESET"],
               let overridePreset = BroPreset(rawValue: rawPreset) {
                appearanceStore.preset = overridePreset
            }
        }
        #endif
        let fileStore = DocumentFileStore(environment: env)
        #if DEBUG
        if env["BRO_SCANNER_TEST_STORE"] != nil, env["BRO_SCANNER_UI_TEST_SEED"] == "seeded" {
            Self.seedUITestFixtures(into: fileStore)
        }
        #endif
        _appearance = State(initialValue: appearanceStore)
        _library = State(initialValue: DocumentLibraryStore(fileStore: fileStore))
    }

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environment(appearance)
                .environment(library)
                .preferredColorScheme(appearance.mode.colorScheme)
                .broTheme(BroTheme.from(palette: appearance.preset.palette))
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        library.verifyFilesOnDisk()
                    }
                }
        }
    }

    #if DEBUG
    private static func seedUITestFixtures(into fileStore: DocumentFileStore) {
        if let existing = try? fileStore.loadSnapshot(), !existing.documents.isEmpty {
            return
        }
        let now = Date()
        do {
            var doc1 = try fileStore.createDocument(
                images: DocumentImageProcessor.generateSamplePages(title: "Studio Equipment Invoice"),
                title: "Studio Equipment Invoice",
                notes: "Annual studio gear receipt",
                initialFormat: .jpeg,
                date: now
            )
            let pdf1 = try fileStore.convert(document: doc1, to: .pdf, quality: .standard, date: now)
            doc1.conversions.append(pdf1)

            let doc2 = try fileStore.createDocument(
                images: [DocumentImageProcessor.generateLandscapeSamplePage(title: "Accreditation Certificate")],
                title: "Accreditation Certificate",
                notes: "Landscape MQA certificate",
                initialFormat: .jpeg,
                date: now.addingTimeInterval(-3600)
            )

            var doc3 = try fileStore.createDocument(
                images: [DocumentImageProcessor.generateSamplePages(title: "Lease Agreement")[0]],
                title: "Lease Agreement",
                notes: "Signed apartment lease",
                initialFormat: .jpeg,
                date: now.addingTimeInterval(-7200)
            )
            let pdf3 = try fileStore.convert(document: doc3, to: .pdf, quality: .standard, date: now.addingTimeInterval(-7200))
            doc3.conversions.append(pdf3)

            try fileStore.saveSnapshot(DocumentLibrarySnapshot(version: 1, documents: [doc1, doc2, doc3]))
        } catch {
            // Best-effort fixture seeding for isolated UI test runs.
        }
    }
    #endif
}
