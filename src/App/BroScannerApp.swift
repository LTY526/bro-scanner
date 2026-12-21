import SwiftUI

@main
struct BroScannerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appearance = AppearanceStore.shared
    @State private var library = DocumentLibraryStore()

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environment(appearance)
                .environment(library)
                .preferredColorScheme(appearance.mode.colorScheme)
                .registryTheme(.scan)
                .tint(Color.scanAccent)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        library.verifyFilesOnDisk()
                    }
                }
        }
    }
}
