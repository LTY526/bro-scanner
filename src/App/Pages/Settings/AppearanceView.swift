import SwiftUI

struct AppearanceView: View {
    @Environment(AppearanceStore.self) private var appearance

    var body: some View {
        ScrollView {
            BroAppearancePicker(
                mode: Bindable(appearance).mode,
                preset: Bindable(appearance).preset,
                activeAccent: appearance.accentColor,
                onSelectMode: { mode in
                    AppHaptics.selection()
                    appearance.mode = mode
                },
                onSelectPreset: { preset in
                    AppHaptics.selection()
                    appearance.preset = preset
                }
            ) {
                ScannerAppearancePreviewCard(
                    preset: appearance.preset,
                    mode: appearance.mode
                )
            }
            .padding(.horizontal, BroSpacing.xl)
            .padding(.top, BroSpacing.md)
            .padding(.bottom, BroSpacing.xxl)
        }
        .background(BroColor.paper)
        .tint(appearance.accentColor)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ScannerAppearancePreviewCard: View {
    let preset: ThemePreset
    let mode: AppearanceMode

    var body: some View {
        VStack(alignment: .leading, spacing: BroSpacing.md) {
            HStack(alignment: .center, spacing: BroSpacing.sm) {
                Text("Preview")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer(minLength: BroSpacing.xs)
                Text("\(preset.displayName) · \(mode.displayName)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 9)
                    .padding(.vertical, BroSpacing.xs)
                    .background(.white.opacity(0.14), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Documents")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.74))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("12")
                        .font(BroTypography.heroValue)
                        .fontWidth(.expanded)
                        .monospacedDigit()
                        .foregroundStyle(preset.heroHighlightColor)
                    Text("scans · 3 folders")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }

            Divider().overlay(.white.opacity(0.16))

            HStack(spacing: 10) {
                Label("Scan Document", systemImage: "doc.viewfinder")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(preset.onAccentColor)
                    .padding(.horizontal, BroSpacing.md)
                    .padding(.vertical, 7)
                    .background(preset.accentColor, in: Capsule())

                Spacer(minLength: BroSpacing.xs)

                Text("PDF · JPEG")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(preset.heroHighlightColor)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, BroSpacing.lg)
        .background {
            ZStack(alignment: .trailing) {
                preset.heroSurfaceColor
                Image(systemName: "doc.viewfinder.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 140)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 34)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Theme preview: \(preset.displayName), \(mode.displayName) mode")
        .accessibilityIdentifier("appearance.preview")
    }
}
