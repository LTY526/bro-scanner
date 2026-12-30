import SwiftUI

struct SettingsView: View {
    @Environment(AppearanceStore.self) private var appearance
    @Environment(DocumentLibraryStore.self) private var library

    var body: some View {
        let summary = library.storageSummary

        List {
            Section {
                NavigationLink {
                    AppearanceView()
                } label: {
                    LabeledContent("Appearance") {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(appearance.preset.accentColor)
                                .frame(width: 10, height: 10)
                                .accessibilityHidden(true)
                            Text("\(appearance.preset.displayName) · \(appearance.mode.displayName)")
                        }
                    }
                }
                .accessibilityIdentifier("settings.appearance")
            } footer: {
                Text("Customize color theme and Light, Dark, or System appearance.")
            }
            .listRowBackground(BroColor.card)

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        BroIconBadge(
                            systemName: "folder.fill",
                            size: 36,
                            iconFont: .body.weight(.semibold),
                            idleBackground: BroColor.paper
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Files Storage")
                                .font(.subheadline.weight(.semibold))
                            Text(DocumentFileStore.filesDisplayPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Divider()

                    HStack {
                        storageMetric(title: "Documents", value: "\(summary.documentCount)")
                        Spacer()
                        storageMetric(title: "Formats", value: "\(summary.conversionCount)")
                        Spacer()
                        storageMetric(
                            title: "Used",
                            value: ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file),
                            alignment: .trailing
                        )
                    }

                    if summary.missingConversionCount > 0 {
                        Divider()
                        HStack(spacing: BroSpacing.sm) {
                            Label(
                                "\(summary.missingConversionCount) converted format\(summary.missingConversionCount == 1 ? "" : "s") missing in Files",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BroColor.statusWarning)
                            Spacer()
                        }
                    }
                }
                .padding(.vertical, BroSpacing.xs)
            } header: {
                BroSectionHeader("Storage", horizontalInset: 0)
            } footer: {
                Text("Documents and converted files stay in sync with Files automatically. If a file is removed in Files, you can restore it from the document screen.")
            }
            .listRowBackground(BroColor.card)

            Section {
                Text(AppVersionInfo.formattedFooter())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("settings.versionFooter")
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 20, trailing: 16))
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(BroColor.paper)
        .tint(BroColor.accent)
        .navigationTitle("Settings")
    }

    private func storageMetric(
        title: String,
        value: String,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.primary)
        }
    }
}

enum AppVersionInfo {
    static func formattedFooter(bundle: Bundle = .main) -> String {
        let version = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.1.0"
        let build = (bundle.infoDictionary?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "1"
        return "bro-scanner v\(version) (build \(build))"
    }
}
