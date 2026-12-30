// GENERATED FILE — DO NOT EDIT DIRECTLY.
// Source: LTY526/bro-design (tokens.json + swift/)
// Regenerate via `npm run build` in bro-design and sync via `scripts/sync.mjs`.
import SwiftUI

/// Core theme contract for Bro Apps SwiftUI primitives.
///
/// Portions derived from SweetUI (MIT License; see `THIRD_PARTY_NOTICES.md`).
struct BroTheme: Sendable {
    static let glassTintOpacity: Double = BroOpacity.glassTint

    var accent: Color?
    var onAccent: Color
    var surface: Color
    var border: Color
    /// Positive emphasis color. Defaults to `accent` when constructed via `from(palette:)`
    /// so income and positive emphasis stay matched to the active preset.
    var positive: Color
    var negative: Color
    var onNegative: Color
    var disabledOpacity: Double
    var metrics: BroMetrics
    var fontDesign: Font.Design?

    init(
        accent: Color? = nil,
        onAccent: Color = .white,
        surface: Color = BroColor.surfaceSubtle,
        border: Color = BroColor.border,
        positive: Color = BroColor.statusPositive,
        negative: Color = BroColor.statusNegative,
        onNegative: Color = BroColor.onNegative,
        disabledOpacity: Double = BroOpacity.disabled,
        metrics: BroMetrics = .init(),
        fontDesign: Font.Design? = .rounded
    ) {
        self.accent = accent
        self.onAccent = onAccent
        self.surface = surface
        self.border = border
        self.positive = positive
        self.negative = negative
        self.onNegative = onNegative
        self.disabledOpacity = disabledOpacity
        self.metrics = metrics
        self.fontDesign = fontDesign
    }

    static func from(
        palette: BroPalette,
        accentOverride: Color? = nil,
        onAccentOverride: Color? = nil,
        cardRadius: CGFloat = BroRadius.card
    ) -> BroTheme {
        let resolvedAccent = accentOverride ?? palette.accent
        return BroTheme(
            accent: resolvedAccent,
            onAccent: onAccentOverride ?? palette.onAccent,
            surface: palette.card,
            border: Color.primary.opacity(BroOpacity.cardBorder),
            positive: resolvedAccent,
            negative: BroColor.statusNegative,
            onNegative: BroColor.onNegative,
            metrics: BroMetrics(
                controlRadius: BroRadius.control,
                cardRadius: cardRadius
            ),
            fontDesign: .rounded
        )
    }
}

struct BroMetrics: Equatable, Sendable {
    static let minimumHitSize: CGFloat = BroLayoutMetrics.minimumHitSize

    var compactSpacing: CGFloat
    var standardSpacing: CGFloat
    var sectionSpacing: CGFloat
    var controlHorizontalPadding: CGFloat
    var borderWidth: CGFloat
    var emphasizedBorderWidth: CGFloat
    var compactRadius: CGFloat
    var controlRadius: CGFloat
    var cardRadius: CGFloat

    init(
        compactSpacing: CGFloat = BroSpacing.sm,
        standardSpacing: CGFloat = BroSpacing.lg,
        sectionSpacing: CGFloat = BroSpacing.xxl,
        controlHorizontalPadding: CGFloat = BroSpacing.md,
        borderWidth: CGFloat = BroBorder.standard,
        emphasizedBorderWidth: CGFloat = BroBorder.emphasized,
        compactRadius: CGFloat = BroRadius.compact,
        controlRadius: CGFloat = BroRadius.control,
        cardRadius: CGFloat = BroRadius.card
    ) {
        self.compactSpacing = compactSpacing
        self.standardSpacing = standardSpacing
        self.sectionSpacing = sectionSpacing
        self.controlHorizontalPadding = controlHorizontalPadding
        self.borderWidth = borderWidth
        self.emphasizedBorderWidth = emphasizedBorderWidth
        self.compactRadius = compactRadius
        self.controlRadius = controlRadius
        self.cardRadius = cardRadius
    }
}

// MARK: - Environment & View Modifiers

extension EnvironmentValues {
    @Entry var broTheme = BroTheme.from(palette: BroDesignDefaults.defaultPreset.palette)
    @Entry var broListDensity: BroListDensity = .roomy
}

extension View {
    func broTheme(_ theme: BroTheme) -> some View {
        modifier(BroThemeModifier(theme: theme))
    }

    func broSurface() -> some View {
        modifier(BroSurfaceModifier())
    }

    func broListDensity(_ density: BroListDensity) -> some View {
        environment(\.broListDensity, density)
    }
}

private struct BroThemeModifier: ViewModifier {
    let theme: BroTheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if let accent = theme.accent {
            content
                .tint(accent)
                .environment(\.broTheme, theme)
                .fontDesign(theme.fontDesign)
        } else {
            content
                .environment(\.broTheme, theme)
                .fontDesign(theme.fontDesign)
        }
    }
}

private struct BroSurfaceModifier: ViewModifier {
    @Environment(\.broTheme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: theme.metrics.cardRadius,
            style: .continuous
        )

        content
            .background(theme.surface, in: shape)
            .overlay {
                shape.stroke(theme.border, lineWidth: theme.metrics.borderWidth)
            }
    }
}
