import SwiftUI

struct RegistryTheme: Sendable {
    var accent: Color?
    var onAccent: Color
    var surface: Color
    var border: Color
    var positive: Color
    var negative: Color
    var disabledOpacity: Double
    var metrics: RegistryMetrics
    var fontDesign: Font.Design?

    init(
        accent: Color? = nil,
        onAccent: Color = .white,
        surface: Color = .primary.opacity(0.055),
        border: Color = .primary.opacity(0.08),
        positive: Color = .green,
        negative: Color = .red,
        disabledOpacity: Double = 0.5,
        metrics: RegistryMetrics = .init(),
        fontDesign: Font.Design? = nil
    ) {
        self.accent = accent
        self.onAccent = onAccent
        self.surface = surface
        self.border = border
        self.positive = positive
        self.negative = negative
        self.disabledOpacity = disabledOpacity
        self.metrics = metrics
        self.fontDesign = fontDesign
    }
}

struct RegistryMetrics: Equatable, Sendable {
    static let minimumHitSize: CGFloat = 44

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
        compactSpacing: CGFloat = 8,
        standardSpacing: CGFloat = 16,
        sectionSpacing: CGFloat = 24,
        controlHorizontalPadding: CGFloat = 12,
        borderWidth: CGFloat = 1,
        emphasizedBorderWidth: CGFloat = 2,
        compactRadius: CGFloat = 6,
        controlRadius: CGFloat = 15,
        cardRadius: CGFloat = 24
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

extension EnvironmentValues {
    @Entry var registryTheme = RegistryTheme.scan
}

extension View {
    func registryTheme(_ theme: RegistryTheme) -> some View {
        modifier(RegistryThemeModifier(theme: theme))
    }

    func registrySurface() -> some View {
        modifier(RegistrySurfaceModifier())
    }
}

private struct RegistryThemeModifier: ViewModifier {
    let theme: RegistryTheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if let accent = theme.accent {
            content
                .tint(accent)
                .environment(\.registryTheme, theme)
                .fontDesign(theme.fontDesign)
        } else {
            content
                .environment(\.registryTheme, theme)
                .fontDesign(theme.fontDesign)
        }
    }
}

private struct RegistrySurfaceModifier: ViewModifier {
    @Environment(\.registryTheme) private var theme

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
