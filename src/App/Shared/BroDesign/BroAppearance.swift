// GENERATED FILE — DO NOT EDIT DIRECTLY.
// Source: LTY526/bro-design (tokens.json + swift/)
// Regenerate via `npm run build` in bro-design and sync via `scripts/sync.mjs`.
import Foundation
import SwiftUI

enum BroAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Shared Light/Dark/System mode + 6-preset color theme picker reusable across all Bro apps.
struct BroAppearancePicker<Preview: View>: View {
    @Binding var mode: BroAppearanceMode
    @Binding var preset: BroPreset
    let activeAccent: Color?
    let onSelectMode: ((BroAppearanceMode) -> Void)?
    let onSelectPreset: ((BroPreset) -> Void)?
    private let preview: Preview

    private let presetColumns = [
        GridItem(.flexible(), spacing: BroSpacing.md),
        GridItem(.flexible(), spacing: BroSpacing.md)
    ]

    init(
        mode: Binding<BroAppearanceMode>,
        preset: Binding<BroPreset>,
        activeAccent: Color? = nil,
        onSelectMode: ((BroAppearanceMode) -> Void)? = nil,
        onSelectPreset: ((BroPreset) -> Void)? = nil,
        @ViewBuilder preview: () -> Preview
    ) {
        _mode = mode
        _preset = preset
        self.activeAccent = activeAccent
        self.onSelectMode = onSelectMode
        self.onSelectPreset = onSelectPreset
        self.preview = preview()
    }

    var body: some View {
        let resolvedAccent = activeAccent ?? preset.accentColor

        VStack(alignment: .leading, spacing: BroSpacing.xxl) {
            preview
            modeSection(resolvedAccent: resolvedAccent)
            presetSection
        }
    }

    private func modeSection(resolvedAccent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BroSectionHeader("Mode")

            HStack(spacing: 10) {
                ForEach(BroAppearanceMode.allCases) { option in
                    BroAppearanceModeTile(
                        mode: option,
                        isSelected: mode == option,
                        accentColor: resolvedAccent
                    ) {
                        guard mode != option else { return }
                        if let onSelectMode {
                            onSelectMode(option)
                        } else {
                            mode = option
                        }
                    }
                }
            }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            BroSectionHeader("Color Theme")

            LazyVGrid(columns: presetColumns, spacing: BroSpacing.md) {
                ForEach(BroPreset.allCases) { option in
                    BroPresetTile(
                        preset: option,
                        isSelected: preset == option
                    ) {
                        if let onSelectPreset {
                            onSelectPreset(option)
                        } else {
                            preset = option
                        }
                    }
                }
            }
        }
    }
}

extension BroAppearancePicker where Preview == EmptyView {
    init(
        mode: Binding<BroAppearanceMode>,
        preset: Binding<BroPreset>,
        activeAccent: Color? = nil,
        onSelectMode: ((BroAppearanceMode) -> Void)? = nil,
        onSelectPreset: ((BroPreset) -> Void)? = nil
    ) {
        self.init(
            mode: mode,
            preset: preset,
            activeAccent: activeAccent,
            onSelectMode: onSelectMode,
            onSelectPreset: onSelectPreset
        ) {
            EmptyView()
        }
    }
}

private struct BroAppearanceModeTile: View {
    let mode: BroAppearanceMode
    let isSelected: Bool
    let accentColor: Color
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BroRadius.summaryTile, style: .continuous)

        Button(action: action) {
            VStack(spacing: BroSpacing.sm) {
                Image(systemName: mode.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? accentColor : .secondary)
                    .frame(height: 24)
                Text(mode.displayName)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: BroLayoutMetrics.minimumHitSize)
            .padding(.vertical, 14)
            .padding(.horizontal, BroSpacing.sm)
            .background(
                isSelected ? accentColor.opacity(0.12) : BroColor.card,
                in: shape
            )
            .overlay {
                shape.stroke(
                    isSelected ? accentColor : Color.primary.opacity(BroOpacity.cardBorder),
                    lineWidth: isSelected ? BroBorder.emphasized : BroBorder.standard
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(mode.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appearance.mode.\(mode.rawValue)")
    }
}

private struct BroPresetTile: View {
    let preset: BroPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BroRadius.presetTile, style: .continuous)

        Button(action: action) {
            VStack(alignment: .leading, spacing: BroSpacing.md) {
                HStack(spacing: BroSpacing.sm) {
                    RoundedRectangle(cornerRadius: BroRadius.innerMin, style: .continuous)
                        .fill(preset.heroSurfaceColor)
                        .frame(height: 36)
                        .overlay(alignment: .leading) {
                            HStack(spacing: 6) {
                                Capsule()
                                    .fill(preset.heroHighlightColor)
                                    .frame(width: 22, height: 6)
                                Circle()
                                    .fill(preset.accentColor)
                                    .frame(width: 12, height: 12)
                                    .overlay {
                                        Circle().stroke(.white.opacity(0.35), lineWidth: BroBorder.standard)
                                    }
                            }
                            .padding(.horizontal, 10)
                        }
                }

                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(preset.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: BroSpacing.xs)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(preset.accentColor)
                            .accessibilityHidden(true)
                    } else {
                        Circle()
                            .stroke(BroColor.borderStrong, lineWidth: BroBorder.highlighted)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(BroSpacing.md)
            .frame(maxWidth: .infinity, minHeight: BroLayoutMetrics.minimumHitSize, alignment: .leading)
            .background(BroColor.card, in: shape)
            .overlay {
                shape.stroke(
                    isSelected ? preset.accentColor : Color.primary.opacity(BroOpacity.cardBorder),
                    lineWidth: isSelected ? BroBorder.emphasized : BroBorder.standard
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel("\(preset.displayName), \(preset.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appearance.preset.\(preset.rawValue)")
    }
}
