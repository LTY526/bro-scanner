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
                    .foregroundStyle(BroColor.heroHighlight)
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

                Spacer(minLength: BroSpacing.sm)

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
                .foregroundStyle(BroColor.heroNegative)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, BroSpacing.lg)
        .padding(.vertical, BroSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .trailing) {
                BroColor.heroSurface
                Image(systemName: "doc.viewfinder.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 84)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 20)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.heroCard")
    }
}

struct LibrarySectionHeaderView: View {
    let title: String
    let count: Int

    var body: some View {
        BroSectionHeader(title) {
            BroStatusPill("\(count)", tint: BroColor.accent)
        }
        .padding(.top, 2)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct FolderThumbnailView: View {
    let coverDocuments: [ScannedDocument]
    let fileStore: DocumentFileStore
    let filesystemRevision: Int
    var cornerRadius: CGFloat = BroRadius.inner
    var isCompact: Bool = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        BroColor.accent.opacity(0.11)
            .overlay {
                if coverDocuments.isEmpty {
                    Image(systemName: "folder.fill")
                        .font(isCompact ? .title2.weight(.semibold) : .largeTitle.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
                } else {
                    let inset: CGFloat = isCompact ? 5 : 8
                    let gap: CGFloat = isCompact ? 3 : 5
                    let tileRadius: CGFloat = isCompact ? BroRadius.chartSector : BroRadius.compact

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
                shape.stroke(BroColor.accent.opacity(0.20), lineWidth: BroBorder.standard)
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
                .fill(BroColor.accent.opacity(0.08))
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
        let shape = RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)

        HStack(spacing: BroSpacing.md) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? BroColor.accent : .secondary)
                    .transition(.scale.combined(with: .opacity))
            }

            FolderThumbnailView(
                coverDocuments: coverDocuments,
                fileStore: fileStore,
                filesystemRevision: filesystemRevision,
                cornerRadius: BroRadius.inner,
                isCompact: true
            )
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: BroSpacing.xs) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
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

            Spacer(minLength: BroSpacing.xs)

            if isDropTarget {
                BroStatusPill(
                    "Drop",
                    systemImage: "plus.circle.fill",
                    tint: BroColor.accent,
                    filled: true,
                    filledForeground: BroColor.onAccent
                )
            } else if !isSelecting {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(BroLayoutMetrics.outerCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .broSurface()
        .overlay {
            if isDropTarget {
                shape.strokeBorder(BroColor.accent, lineWidth: 2.5)
                    .background(BroColor.accent.opacity(0.08), in: shape)
            } else if isSelecting && isSelected {
                shape.strokeBorder(BroColor.accent, lineWidth: BroBorder.emphasized)
            }
        }
        .scaleEffect(isDropTarget ? 1.015 : 1.0)
        .animation(.snappy(duration: BroMotion.quick), value: isDropTarget)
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
        let shape = RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        FolderThumbnailView(
                            coverDocuments: coverDocuments,
                            fileStore: fileStore,
                            filesystemRevision: filesystemRevision,
                            cornerRadius: BroRadius.tile,
                            isCompact: false
                        )
                    }

                VStack {
                    HStack {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(isSelected ? BroColor.accent : .white)
                                .padding(BroSpacing.xs)
                                .background(
                                    isSelected ? Color.white : Color.black.opacity(0.42),
                                    in: Circle()
                                )
                        }

                        Spacer()

                        Text(isDropTarget ? "Drop Here" : countPillText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isDropTarget ? BroColor.onAccent : .white)
                            .padding(.horizontal, BroSpacing.sm)
                            .padding(.vertical, BroSpacing.xs)
                            .background(
                                isDropTarget ? BroColor.accent : Color.black.opacity(0.66),
                                in: Capsule()
                            )
                    }
                    Spacer()
                }
                .padding(BroSpacing.sm)
            }

            VStack(alignment: .leading, spacing: BroSpacing.xs) {
                HStack(spacing: BroSpacing.xs) {
                    Image(systemName: "folder.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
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
            .padding(.horizontal, BroSpacing.xs)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .broSurface()
        .overlay {
            if isDropTarget {
                shape.strokeBorder(BroColor.accent, lineWidth: 2.5)
                    .background(BroColor.accent.opacity(0.08), in: shape)
            } else if isSelecting && isSelected {
                shape.strokeBorder(BroColor.accent, lineWidth: BroBorder.emphasized)
            }
        }
        .scaleEffect(isDropTarget ? 1.025 : 1.0)
        .animation(.snappy(duration: BroMotion.quick), value: isDropTarget)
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
        let shape = RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)

        HStack(spacing: BroSpacing.md) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? BroColor.accent : .secondary)
                    .transition(.scale.combined(with: .opacity))
            }

            DocumentThumbnailView(
                relativePath: document.coverPage?.renderedRelativePath,
                fileStore: fileStore,
                refreshToken: filesystemRevision ^ document.revision,
                cornerRadius: BroRadius.inner
            )
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: BroSpacing.xs) {
                HStack(spacing: 6) {
                    Text(document.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: BroSpacing.xs)

                    if missingCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BroColor.statusWarning)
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
        .padding(BroLayoutMetrics.outerCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .broSurface()
        .overlay {
            if isSelecting && isSelected {
                shape.strokeBorder(BroColor.accent, lineWidth: BroBorder.emphasized)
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
        let shape = RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        DocumentThumbnailView(
                            relativePath: document.coverPage?.renderedRelativePath,
                            fileStore: fileStore,
                            refreshToken: filesystemRevision ^ document.revision,
                            cornerRadius: BroRadius.tile
                        )
                    }

                VStack {
                    HStack {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(isSelected ? BroColor.accent : .white)
                                .padding(BroSpacing.xs)
                                .background(
                                    isSelected ? Color.white : Color.black.opacity(0.42),
                                    in: Circle()
                                )
                        }

                        Spacer()

                        Text(document.pageCountLabel)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, BroSpacing.sm)
                            .padding(.vertical, BroSpacing.xs)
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
                .padding(BroSpacing.sm)
            }

            VStack(alignment: .leading, spacing: BroSpacing.xs) {
                HStack(spacing: BroSpacing.xs) {
                    Text(document.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if missingCount > 0 {
                        Spacer(minLength: 2)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(BroColor.statusWarning)
                    }
                }

                Text(document.createdAt.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                FormatBadgeStrip(document: document, fileStore: fileStore)
                    .padding(.top, 2)
                    .frame(minHeight: 22, alignment: .leading)
            }
            .padding(.horizontal, BroSpacing.xs)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .broSurface()
        .overlay {
            if isSelecting && isSelected {
                shape.strokeBorder(BroColor.accent, lineWidth: BroBorder.emphasized)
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
                .font(.caption2.weight(.bold))
            Text(name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(onDarkBackdrop ? .white : .secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            onDarkBackdrop ? Color.black.opacity(0.66) : BroColor.surfaceSubtle,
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
                    BroStatusPill(
                        format.displayName,
                        systemImage: isMissing ? "exclamationmark.triangle.fill" : nil,
                        tint: isMissing ? BroColor.statusWarning : BroColor.accent
                    )
                }
            }
        }
    }
}
