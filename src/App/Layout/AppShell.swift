import SwiftUI

struct AppShell: View {
    var body: some View {
        TabView {
            Tab("Documents", systemImage: "doc.text.fill") {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Settings", systemImage: "gearshape.fill") {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .tint(BroColor.accent)
    }
}
