import SwiftUI

struct SettingsView: View {
    @Environment(AppearanceStore.self) private var appearance
    @Environment(DocumentLibraryStore.self) private var library

    var body: some View {
        let summary = library.storageSummary

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Appearance")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 10) {
                        ForEach(AppearanceMode.allCases) { mode in
                            AppearanceModeTile(
                                mode: mode,
                                isSelected: appearance.mode == mode
                            ) {
                                guard appearance.mode != mode else { return }
                                AppHaptics.selection()
                                appearance.mode = mode
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Switch between Light, Dark, or match your iPhone’s system appearance.")
            }
            .listRowBackground(Color.scanCard)

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill")
                            .font(.title3)
                            .foregroundStyle(Color.scanAccent)
                            .frame(width: 36, height: 36)
                            .background(Color.scanAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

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
                        HStack(spacing: 8) {
                            Label(
                                "\(summary.missingConversionCount) converted format\(summary.missingConversionCount == 1 ? "" : "s") missing in Files",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            Spacer()
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Storage")
            } footer: {
                Text("Documents and converted files stay in sync with Files automatically. If a file is removed in Files, you can restore it from the document screen.")
            }
            .listRowBackground(Color.scanCard)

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
        .background(Color.scanPaper)
        .tint(Color.scanAccent)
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

private struct AppearanceModeTile: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: mode.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.scanAccent : .secondary)
                    .frame(height: 24)
                Text(mode.displayName)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(
                isSelected ? Color.scanAccent.opacity(0.12) : Color.scanPaper,
                in: shape
            )
            .overlay {
                shape.stroke(
                    isSelected ? Color.scanAccent : Color.primary.opacity(0.08),
                    lineWidth: isSelected ? 2 : 1
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.\(mode.rawValue)")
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
