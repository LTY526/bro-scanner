// GENERATED FILE — DO NOT EDIT DIRECTLY.
// Source: LTY526/bro-design (tokens.json + swift/)
// Regenerate via `npm run build` in bro-design and sync via `scripts/sync.mjs`.
import SwiftUI

/// Accessible iOS 26 Liquid Glass button style for Bro Apps controls.
///
/// Portions derived from SweetUI (MIT License; see `THIRD_PARTY_NOTICES.md`).
struct BroButtonStyle: ButtonStyle {
    enum Variant: Sendable, CaseIterable {
        case primary
        case destructive
        case outline
        case secondary
        case ghost
    }

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.broTheme) private var theme

    private let variant: Variant

    init(_ variant: Variant = .primary) {
        self.variant = variant
    }

    func makeBody(configuration: Configuration) -> some View {
        let resolved = (variant == .primary && configuration.role == .destructive) ? .destructive : variant
        let isDestructiveRole = configuration.role == .destructive

        styledSurface(
            label: configuration.label
                .font(font)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .frame(minHeight: visualMinimumHeight)
                .foregroundStyle(foregroundStyle(for: resolved, isDestructiveRole: isDestructiveRole)),
            variant: resolved,
            isPressed: configuration.isPressed
        )
        .opacity(isEnabled ? (configuration.isPressed ? BroOpacity.pressed : 1) : 1)
        .frame(minWidth: BroMetrics.minimumHitSize, minHeight: BroMetrics.minimumHitSize)
        .contentShape(Rectangle())
        .hoverEffect()
    }

    @ViewBuilder
    private func styledSurface<Label: View>(
        label: Label,
        variant: Variant,
        isPressed: Bool
    ) -> some View {
        if !isEnabled {
            label
                .background(disabledBackground(for: variant), in: Capsule())
                .overlay {
                    if variant == .outline {
                        Capsule().stroke(Color.primary.opacity(0.12), lineWidth: theme.metrics.borderWidth)
                    }
                }
        } else {
            switch variant {
            case .primary:
                label.glassEffect(
                    .regular.tint(BroColor.glassTint(theme.accent ?? BroColor.accent)).interactive(),
                    in: .capsule
                )
            case .destructive:
                label.glassEffect(
                    .regular.tint(BroColor.glassTint(theme.negative)).interactive(),
                    in: .capsule
                )
            case .secondary, .outline:
                label.glassEffect(.regular.interactive(), in: .capsule)
            case .ghost:
                label.background(
                    isPressed ? Color.primary.opacity(0.08) : Color.clear,
                    in: Capsule()
                )
            }
        }
    }

    private var font: Font {
        switch controlSize {
        case .mini: .caption2.weight(.medium)
        case .small: .caption.weight(.semibold)
        case .regular: .subheadline.weight(.semibold)
        case .large, .extraLarge: .body.weight(.semibold)
        @unknown default: .subheadline.weight(.semibold)
        }
    }

    private var horizontalPadding: CGFloat {
        switch controlSize {
        case .mini: 10
        case .small: 14
        case .regular: 16
        case .large: 20
        case .extraLarge: 24
        @unknown default: 16
        }
    }

    private var verticalPadding: CGFloat {
        switch controlSize {
        case .mini: 4
        case .small: 6
        case .regular: 8
        case .large: 10
        case .extraLarge: 12
        @unknown default: 8
        }
    }

    private var visualMinimumHeight: CGFloat {
        switch controlSize {
        case .mini: 26
        case .small: 34
        case .regular: 38
        case .large: 44
        case .extraLarge: 48
        @unknown default: 38
        }
    }

    private func foregroundStyle(for variant: Variant, isDestructiveRole: Bool) -> AnyShapeStyle {
        if !isEnabled {
            switch variant {
            case .primary, .destructive:
                return AnyShapeStyle(Color.secondary)
            case .outline, .secondary, .ghost:
                return AnyShapeStyle(Color.secondary.opacity(0.75))
            }
        }
        switch variant {
        case .primary:
            return AnyShapeStyle(theme.onAccent)
        case .destructive:
            return AnyShapeStyle(theme.onNegative)
        case .outline, .secondary, .ghost:
            return AnyShapeStyle(isDestructiveRole ? theme.negative : Color.primary)
        }
    }

    private func disabledBackground(for variant: Variant) -> Color {
        switch variant {
        case .primary, .destructive:
            Color.primary.opacity(0.10)
        case .secondary:
            Color.primary.opacity(0.06)
        case .outline, .ghost:
            Color.clear
        }
    }
}

extension ButtonStyle where Self == BroButtonStyle {
    static var bro: BroButtonStyle { BroButtonStyle() }
    static var broDestructive: BroButtonStyle { BroButtonStyle(.destructive) }
    static var broOutline: BroButtonStyle { BroButtonStyle(.outline) }
    static var broSecondary: BroButtonStyle { BroButtonStyle(.secondary) }
    static var broGhost: BroButtonStyle { BroButtonStyle(.ghost) }

    static func bro(_ variant: BroButtonStyle.Variant) -> BroButtonStyle {
        BroButtonStyle(variant)
    }
}

extension View {
    /// Applies the canonical iOS 26 Liquid Glass confirmation style (92% accent tint)
    /// to sheet `.confirmationAction` toolbar buttons.
    func broConfirmToolbarStyle(enabled: Bool = true) -> some View {
        self
            .buttonStyle(.glassProminent)
            .tint(BroColor.glassTint(BroColor.accent))
            .foregroundStyle(enabled ? BroColor.onAccent : Color.secondary)
    }
}
