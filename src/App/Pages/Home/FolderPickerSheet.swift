import SwiftUI

struct FolderPickerSheet: View {
    @Environment(DocumentLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    let title: String
    let currentFolderID: UUID?
    let showsCurrentCheckmark: Bool
    let onSelectFolder: (UUID?) -> Void

    @State private var isCreatingFolder = false
    @State private var newFolderName = ""
    @State private var errorMessage: String?
    @FocusState private var isNewFolderFocused: Bool

    init(
        title: String,
        currentFolderID: UUID? = nil,
        showsCurrentCheckmark: Bool = true,
        onSelectFolder: @escaping (UUID?) -> Void
    ) {
        self.title = title
        self.currentFolderID = currentFolderID
        self.showsCurrentCheckmark = showsCurrentCheckmark
        self.onSelectFolder = onSelectFolder
    }

    private var sortedFolders: [DocumentFolder] {
        library.folders
            .filter { $0.parentID == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if isCreatingFolder {
                        newFolderComposer
                            .transition(.move(edge: .top).combined(with: .opacity))
                    } else {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                isCreatingFolder = true
                                isNewFolderFocused = true
                            }
                        } label: {
                            HStack(spacing: 10) {
                                BroIconBadge(
                                    systemName: "folder.badge.plus",
                                    active: true,
                                    size: 36,
                                    iconFont: .body.weight(.semibold)
                                )
                                Text("New Folder")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(BroColor.accent)
                                Spacer()
                            }
                            .padding(BroLayoutMetrics.outerCardPadding)
                            .broSurface()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("folderPicker.newFolder")
                    }

                    VStack(spacing: BroSpacing.sm) {
                        folderOptionRow(
                            title: "Ungrouped",
                            subtitle: "Keep at top level of Documents",
                            systemImage: "tray",
                            isSelected: showsCurrentCheckmark && currentFolderID == nil
                        ) {
                            AppHaptics.selection()
                            onSelectFolder(nil)
                            dismiss()
                        }
                        .accessibilityIdentifier("folderPicker.ungrouped")

                        ForEach(sortedFolders) { folder in
                            let count = library.documentCount(inFolder: folder.id)
                            folderOptionRow(
                                title: folder.name,
                                subtitle: count == 1 ? "1 document" : "\(count) documents",
                                systemImage: "folder.fill",
                                isSelected: showsCurrentCheckmark && currentFolderID == folder.id
                            ) {
                                AppHaptics.selection()
                                onSelectFolder(folder.id)
                                dismiss()
                            }
                            .accessibilityIdentifier("folderPicker.folder.\(folder.id.uuidString)")
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.top, BroSpacing.md)
                .padding(.bottom, BroSpacing.xxl)
            }
            .background(BroColor.paper)
            .tint(BroColor.accent)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .alert("Couldn’t create folder", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var newFolderComposer: some View {
        VStack(alignment: .leading, spacing: 10) {
            BroSectionHeader("New Folder", horizontalInset: 0)

            TextField("Folder name", text: $newFolderName)
                .font(.body.weight(.semibold))
                .focused($isNewFolderFocused)
                .submitLabel(.done)
                .onSubmit(createAndSelectFolder)
                .padding(BroSpacing.md)
                .broInsetSubCard(highlighted: isNewFolderFocused)
                .accessibilityIdentifier("folderPicker.newFolderField")

            HStack(spacing: 10) {
                Button("Cancel") {
                    withAnimation(.snappy(duration: 0.2)) {
                        newFolderName = ""
                        isCreatingFolder = false
                        isNewFolderFocused = false
                    }
                }
                .buttonStyle(.broSecondary)
                .controlSize(.regular)

                Button("Create & Move") {
                    createAndSelectFolder()
                }
                .buttonStyle(.bro)
                .controlSize(.regular)
                .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("folderPicker.createAndMove")
            }
        }
        .padding(BroLayoutMetrics.outerCardPadding)
        .broSurface()
    }

    private func folderOptionRow(
        title: String,
        subtitle: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BroSpacing.md) {
                BroIconBadge(
                    systemName: systemImage,
                    active: isSelected,
                    size: 36,
                    iconFont: .body.weight(.semibold),
                    idleBackground: BroColor.paper
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(BroColor.accent)
                }
            }
            .padding(BroLayoutMetrics.outerCardPadding)
            .broSurface()
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)
                        .strokeBorder(BroColor.accent.opacity(0.65), lineWidth: BroBorder.highlighted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func createAndSelectFolder() {
        let trimmed = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let folder = try library.createFolder(name: trimmed)
            AppHaptics.success()
            onSelectFolder(folder.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
