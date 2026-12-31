import Observation
import SwiftUI

enum AppShellTab: Hashable {
    case documents
    case settings
}

@MainActor
@Observable
final class TabBarExpansionCoordinator {
    private var suppressionTokens: Set<UUID> = []
    private var isPulsingExpand = false
    private var pulseTask: Task<Void, Never>?

    var minimizeBehavior: TabBarMinimizeBehavior {
        (isPulsingExpand || !suppressionTokens.isEmpty) ? .never : .onScrollDown
    }

    func setMinimizationSuppressed(_ suppressed: Bool, token: UUID) {
        if suppressed {
            suppressionTokens.insert(token)
        } else {
            suppressionTokens.remove(token)
        }
    }

    func expandTabBar(
        collapseState: BroTabBarCollapseState?,
        duration: Duration = .milliseconds(350)
    ) {
        collapseState?.expand()
        pulseTask?.cancel()
        isPulsingExpand = true
        pulseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.isPulsingExpand = false
        }
    }
}

extension EnvironmentValues {
    @Entry var tabBarExpansionCoordinator: TabBarExpansionCoordinator? = nil
}

struct AppShell: View {
    @State private var selectedTab: AppShellTab = .documents
    @State private var tabBarCollapseState = BroTabBarCollapseState()
    @State private var tabBarExpansionCoordinator = TabBarExpansionCoordinator()

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Documents", systemImage: "doc.text.fill", value: AppShellTab.documents) {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppShellTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .broTabBarStyle(
            minimizeBehavior: tabBarExpansionCoordinator.minimizeBehavior,
            collapseState: tabBarCollapseState
        )
        .environment(\.tabBarExpansionCoordinator, tabBarExpansionCoordinator)
        .onChange(of: selectedTab) { _, _ in
            tabBarCollapseState.expand()
        }
    }
}
