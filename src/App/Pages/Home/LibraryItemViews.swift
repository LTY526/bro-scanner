import SwiftUI

struct ScanSummaryCard: View {
    let summary: DocumentStorageSummary
    var folderCount: Int = 0
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(summary.documentCount)")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .foregroundStyle(Color.scanHeroHighlight)
                Text(summary.documentCount == 1 ? "document" : "documents")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))

                if folderCount > 0 {
                    Text("·")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(folderCount == 1 ? "1 folder" : "\(folderCount) folders")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.86))
                }

                Spacer(minLength: 8)

                Text(ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
            }

            if summary.missingConversionCount > 0 {
                Label(
                    "\(summary.missingConversionCount) missing in Files",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color(red: 1.0, green: 0.85, blue: 0.55))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .trailing) {
                Color.scanHeroSurface
                Image(systemName: "doc.viewfinder.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 84)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 20)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.heroCard")
    }
}

struct LibrarySectionHeaderView: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            Text("\(count)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.scanAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.scanAccent.opacity(0.12), in: Capsule())

            Spacer()
        }
        .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct FolderThumbnailView: View {
    let coverDocuments: [ScannedDocument]
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    var cornerRadius: CGFloat = 12
    var isCompact: Bool = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.scanAccent.opacity(0.11)
            .overlay {
                if coverDocuments.isEmpty {
                    Image(systemName: "folder.fill")
                        .font(.system(size: isCompact ? 24 : 38, weight: .semibold))
                        .foregroundStyle(Color.scanAccent)
                } else {
                    let inset: CGFloat = isCompact ? 5 : 8
                    let gap: CGFloat = isCompact ? 3 : 5
                    let tileRadius: CGFloat = isCompact ? 4 : 7

                    VStack(spacing: gap) {
                        HStack(spacing: gap) {
                            miniTile(at: 0, cornerRadius: tileRadius)
                            miniTile(at: 1, cornerRadius: tileRadius)
                        }
                        HStack(spacing: gap) {
                            miniTile(at: 2, cornerRadius: tileRadius)
                            miniTile(at: 3, cornerRadius: tileRadius)
                        }
                    }
                    .padding(inset)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.scanAccent.opacity(0.20), lineWidth: 1)
            }
    }

    @ViewBuilder
    private func miniTile(at index: Int, cornerRadius: CGFloat) -> some View {
        if index < coverDocuments.count {
            let doc = coverDocuments[index]
            DocumentThumbnailView(
                relativePath: doc.coverPage?.renderedRelativePath,
                fileStore: fileStore,
                refreshToken: filesystemRevision ^ doc.revision,
                cornerRadius: cornerRadius
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.scanAccent.opacity(0.08))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct FolderListRow: View {
    let folder: DocumentFolder
    let documentCount: Int
    let totalBytes: Int64
    let coverDocuments: [ScannedDocument]
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    var isDropTarget: Bool = false
    var isSelecting: Bool = false
    var isSelected: Bool = false

    private var countLabel: String {
        switch documentCount {
        case 0: "Empty folder"
        case 1: "1 document"
        default: "\(documentCount) documents"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.scanAccent : .secondary)
                    .transition(.scale.combined(with: .opacity))
            }

            FolderThumbnailView(
                coverDocuments: coverDocuments,
                fileStore: fileStore,
                filesystemRevision: filesystemRevision,
                cornerRadius: 12,
                isCompact: true
            )
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.scanAccent)
                    Text(folder.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(countLabel)
                    if documentCount > 0 {
                        Text("·")
                        Text(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                Text("Updated \(folder.updatedAt.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isDropTarget {
                Label("Drop", systemImage: "plus.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.scanOnAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.scanAccent, in: Capsule())
            } else if !isSelecting {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
        .overlay {
            if isDropTarget {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2.5)
                    .background(Color.scanAccent.opacity(0.08), in: shape)
            } else if isSelecting && isSelected {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2)
            }
        }
        .scaleEffect(isDropTarget ? 1.015 : 1.0)
        .animation(.snappy(duration: 0.18), value: isDropTarget)
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelecting && isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("folder.row.\(folder.id.uuidString)")
    }
}

struct FolderGridCard: View {
    let folder: DocumentFolder
    let documentCount: Int
    let totalBytes: Int64
    let coverDocuments: [ScannedDocument]
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    var isDropTarget: Bool = false
    var isSelecting: Bool = false
    var isSelected: Bool = false

    private var countPillText: String {
        documentCount == 1 ? "1 doc" : "\(documentCount) docs"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        FolderThumbnailView(
                            coverDocuments: coverDocuments,
                            fileStore: fileStore,
                            filesystemRevision: filesystemRevision,
                            cornerRadius: 14,
                            isCompact: false
                        )
                    }

                VStack {
                    HStack {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.scanAccent : .white)
                                .padding(4)
                                .background(
                                    isSelected ? Color.white : Color.black.opacity(0.42),
                                    in: Circle()
                                )
                        }

                        Spacer()

                        Text(isDropTarget ? "Drop Here" : countPillText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isDropTarget ? Color.scanOnAccent : .white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                isDropTarget ? Color.scanAccent : Color.black.opacity(0.66),
                                in: Capsule()
                            )
                    }
                    Spacer()
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "folder.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.scanAccent)
                    Text(folder.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Text(
                    documentCount > 0
                        ? ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
                        : "Empty folder"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                Text(folder.updatedAt.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .registrySurface()
        .overlay {
            if isDropTarget {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2.5)
                    .background(Color.scanAccent.opacity(0.08), in: shape)
            } else if isSelecting && isSelected {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2)
            }
        }
        .scaleEffect(isDropTarget ? 1.025 : 1.0)
        .animation(.snappy(duration: 0.18), value: isDropTarget)
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelecting && isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("folder.card.\(folder.id.uuidString)")
    }
}

struct DocumentListRow: View {
    let document: ScannedDocument
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    let missingCount: Int
    var folderBadgeName: String? = nil
    var isSelecting: Bool = false
    var isSelected: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.scanAccent : .secondary)
                    .transition(.scale.combined(with: .opacity))
            }

            DocumentThumbnailView(
                relativePath: document.coverPage?.renderedRelativePath,
                fileStore: fileStore,
                refreshToken: filesystemRevision ^ document.revision,
                cornerRadius: 12
            )
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(document.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if missingCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }

                if !document.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(document.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(document.pageCountLabel)
                    Text("·")
                    Text(document.createdAt.formatted(.dateTime.month(.abbreviated).day().year()))
                    Text("·")
                    Text(ByteCountFormatter.string(fromByteCount: document.totalBytes, countStyle: .file))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                HStack(spacing: 6) {
                    if let folderBadgeName {
                        FolderLocationPill(name: folderBadgeName)
                    }
                    if !document.conversions.isEmpty {
                        FormatBadgeStrip(document: document, fileStore: fileStore)
                    }
                }
                .padding(.top, (folderBadgeName != nil || !document.conversions.isEmpty) ? 2 : 0)
            }

            if !isSelecting {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
        .overlay {
            if isSelecting && isSelected {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
    }
}

struct DocumentGridCard: View {
    let document: ScannedDocument
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    let missingCount: Int
    var folderBadgeName: String? = nil
    var isSelecting: Bool = false
    var isSelected: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        DocumentThumbnailView(
                            relativePath: document.coverPage?.renderedRelativePath,
                            fileStore: fileStore,
                            refreshToken: filesystemRevision ^ document.revision,
                            cornerRadius: 14
                        )
                    }

                VStack {
                    HStack {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.scanAccent : .white)
                                .padding(4)
                                .background(
                                    isSelected ? Color.white : Color.black.opacity(0.42),
                                    in: Circle()
                                )
                        }

                        Spacer()

                        Text(document.pageCountLabel)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.66), in: Capsule())
                    }
                    Spacer()

                    if let folderBadgeName {
                        HStack {
                            FolderLocationPill(name: folderBadgeName, onDarkBackdrop: true)
                            Spacer()
                        }
                    }
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(document.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if missingCount > 0 {
                        Spacer(minLength: 2)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.orange)
                    }
                }

                Text(document.createdAt.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                FormatBadgeStrip(document: document, fileStore: fileStore)
                    .padding(.top, 2)
                    .frame(minHeight: 22, alignment: .leading)
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .registrySurface()
        .overlay {
            if isSelecting && isSelected {
                shape.strokeBorder(Color.scanAccent, lineWidth: 2)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
    }
}

struct FolderLocationPill: View {
    let name: String
    var onDarkBackdrop: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "folder.fill")
                .font(.system(size: 8, weight: .bold))
            Text(name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(onDarkBackdrop ? .white : .secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            onDarkBackdrop ? Color.black.opacity(0.66) : Color.primary.opacity(0.07),
            in: Capsule()
        )
    }
}

struct FormatBadgeStrip: View {
    let document: ScannedDocument
    let fileStore: DocumentFileStore

    var body: some View {
        HStack(spacing: 5) {
            ForEach(DocumentFormat.allCases) { format in
                let artifacts = document.conversions(for: format)
                if !artifacts.isEmpty {
                    let isMissing = artifacts.contains { !fileStore.fileStatus(for: $0).isAvailable }
                    HStack(spacing: 3) {
                        if isMissing {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 8, weight: .bold))
                        }
                        Text(format.displayName)
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(isMissing ? Color.orange : Color.scanAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (isMissing ? Color.orange : Color.scanAccent).opacity(0.13),
                        in: Capsule()
                    )
                }
            }
        }
    }
}
