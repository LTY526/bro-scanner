// GENERATED FILE — DO NOT EDIT DIRECTLY.
// Source: LTY526/bro-design (tokens.json + swift/)
// Regenerate via `npm run build` in bro-design and sync via `scripts/sync.mjs`.
import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Spacing, Radii, Borders, Opacity, Motion & Typography

enum BroSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
}

enum BroRadius {
    static let none: CGFloat = 0
    static let chartBar: CGFloat = 3
    static let chartSector: CGFloat = 4
    static let compact: CGFloat = 6
    static let sm: CGFloat = 8
    static let subTile: CGFloat = 10
    static let innerMin: CGFloat = 10
    static let inner: CGFloat = 12
    static let tile: CGFloat = 14
    static let control: CGFloat = 15
    static let summaryTile: CGFloat = 16
    static let presetTile: CGFloat = 18
    static let card: CGFloat = 24
}

enum BroBorder {
    static let standard: CGFloat = 1
    static let highlighted: CGFloat = 1.5
    static let emphasized: CGFloat = 2
}

enum BroOpacity {
    static let cardBorder: Double = 0.06
    static let surfaceSubtle: Double = 0.06
    static let border: Double = 0.08
    static let statusPillLight: Double = 0.10
    static let statusPillDark: Double = 0.14
    static let borderStrong: Double = 0.16
    static let disabled: Double = 0.50
    static let pressed: Double = 0.82
    static let glassTint: Double = 0.92
}

enum BroMotion {
    static let quick: Double = 0.18
    static let standard: Double = 0.28
    static let gentle: Double = 0.36
    static let springResponse: Double = 0.34
    static let springDamping: Double = 0.82
}

enum BroTypography {
    static let sectionHeader: Font = .caption.weight(.bold)
    static let chipLabel: Font = .caption.weight(.semibold)
    static let pillLabel: Font = .caption2.weight(.bold)
    static let cardTitle: Font = .headline.weight(.semibold)
    static let metricValue: Font = .headline.weight(.bold).monospacedDigit()
    static let heroValue: Font = .system(.title, design: .rounded, weight: .bold)
    static let keypadDigit: Font = .system(size: 20, weight: .semibold, design: .rounded).monospacedDigit()
    static let amountSheetDisplay: Font = .system(size: 32, weight: .bold, design: .rounded).monospacedDigit()
    static let amountHero: Font = .system(size: 38, weight: .bold, design: .rounded).monospacedDigit()
    static let amountHeroLarge: Font = .system(size: 42, weight: .bold, design: .rounded).monospacedDigit()
}

enum BroLayoutMetrics {
    static let minimumHitSize: CGFloat = 44
    static let screenHorizontalPadding: CGFloat = 16
    static let outerCardPadding: CGFloat = 12
    static let headerHorizontalInset: CGFloat = 6
    static let summaryTileRadius: CGFloat = BroRadius.summaryTile
    static let insetRowHorizontalPadding: CGFloat = 12
    static let insetRowSpacing: CGFloat = 8
    static let sectionSpacing: CGFloat = 16
    static let tabBarScrollClearance: CGFloat = 88
    static let fabSize: CGFloat = 48
    static let fabTrailingPadding: CGFloat = 28
    static let fabBottomPadding: CGFloat = 16
    static let fabMinimizedBottomFloor: CGFloat = 12
    static let fabMinimizedTargetOffset: CGFloat = 55
    static let trayHeaderHeight: CGFloat = 52
    static let trayControlSize: CGFloat = 44
    static let trayStepperWidth: CGFloat = 46
    static let calendarArrowSize: CGFloat = 42
    static let calendarDayCellSize: CGFloat = 40

    static func innerCornerRadius(for cardRadius: CGFloat) -> CGFloat {
        max(BroRadius.innerMin, cardRadius - outerCardPadding)
    }
}

// MARK: - Display List Density

enum BroListDensity: String, CaseIterable, Identifiable, Codable, Sendable {
    case roomy
    case compact

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .roomy: "Roomy"
        case .compact: "Compact"
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .roomy: 40
        case .compact: 36
        }
    }

    var iconToTextGap: CGFloat {
        switch self {
        case .roomy: 12
        case .compact: 11
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .roomy: 13
        case .compact: 11
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .roomy: 16
        case .compact: 14
        }
    }

    var dividerInset: CGFloat {
        horizontalPadding + iconSize + iconToTextGap
    }
}

// MARK: - Palette & Presets (WCAG 2.1 AA Verified)

struct BroPalette: Sendable {
    let accentUIColor: UIColor
    let onAccentUIColor: UIColor
    let heroSurfaceUIColor: UIColor
    let heroHighlightUIColor: UIColor
    let paperUIColor: UIColor
    let cardUIColor: UIColor

    var accent: Color { Color(uiColor: accentUIColor) }
    var onAccent: Color { Color(uiColor: onAccentUIColor) }
    var heroSurface: Color { Color(uiColor: heroSurfaceUIColor) }
    var heroHighlight: Color { Color(uiColor: heroHighlightUIColor) }
    var paper: Color { Color(uiColor: paperUIColor) }
    var card: Color { Color(uiColor: cardUIColor) }

    fileprivate static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        let lightColor = uiColor(hex: light)
        let darkColor = uiColor(hex: dark)
        return UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        }
    }

    fileprivate static func uiColor(hex: UInt32) -> UIColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

enum BroPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case evergreen
    case ocean
    case indigo
    case ember
    case rose
    case graphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .evergreen: "Evergreen"
        case .ocean: "Ocean"
        case .indigo: "Indigo"
        case .ember: "Ember"
        case .rose: "Rose"
        case .graphite: "Graphite"
        }
    }

    var subtitle: String {
        switch self {
        case .evergreen: "Classic forest"
        case .ocean: "Deep marine"
        case .indigo: "Royal violet"
        case .ember: "Warm copper"
        case .rose: "Rich berry"
        case .graphite: "Neutral slate"
        }
    }

    var palette: BroPalette {
        switch self {
        case .evergreen: Self.evergreenPalette
        case .ocean: Self.oceanPalette
        case .indigo: Self.indigoPalette
        case .ember: Self.emberPalette
        case .rose: Self.rosePalette
        case .graphite: Self.graphitePalette
        }
    }

    var accentColor: Color { palette.accent }
    var onAccentColor: Color { palette.onAccent }
    var heroSurfaceColor: Color { palette.heroSurface }
    var heroHighlightColor: Color { palette.heroHighlight }
    var paperColor: Color { palette.paper }
    var cardColor: Color { palette.card }

    private static let evergreenPalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0x126451, dark: 0x98DFB9),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x083026),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x104F42, dark: 0x153F36),
        heroHighlightUIColor: BroPalette.dynamic(light: 0xC2EF93, dark: 0xC2EF93),
        paperUIColor: BroPalette.dynamic(light: 0xF5F6F2, dark: 0x101816),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x1B2723)
    )

    private static let oceanPalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0x0E7490, dark: 0x22D3EE),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x0B1120),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x0E4F66, dark: 0x0B3647),
        heroHighlightUIColor: BroPalette.dynamic(light: 0x67E8F9, dark: 0x67E8F9),
        paperUIColor: BroPalette.dynamic(light: 0xF4F7FA, dark: 0x0B1120),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x111A2E)
    )

    private static let indigoPalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0x4338CA, dark: 0xA5B4FC),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x141238),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x2B256B, dark: 0x201B52),
        heroHighlightUIColor: BroPalette.dynamic(light: 0xC7D2FE, dark: 0xC7D2FE),
        paperUIColor: BroPalette.dynamic(light: 0xF4F5FA, dark: 0x0F101A),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x1A1C2C)
    )

    private static let emberPalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0xB34712, dark: 0xFFB07A),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x451A08),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x7A3114, dark: 0x592512),
        heroHighlightUIColor: BroPalette.dynamic(light: 0xFFD38A, dark: 0xFFD38A),
        paperUIColor: BroPalette.dynamic(light: 0xF8F5F2, dark: 0x191310),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x261D19)
    )

    private static let rosePalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0xA82452, dark: 0xFF9EBC),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x450D21),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x731B3D, dark: 0x541730),
        heroHighlightUIColor: BroPalette.dynamic(light: 0xFFC2D9, dark: 0xFFC2D9),
        paperUIColor: BroPalette.dynamic(light: 0xF9F3F5, dark: 0x1A1115),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x281B21)
    )

    private static let graphitePalette = BroPalette(
        accentUIColor: BroPalette.dynamic(light: 0x374151, dark: 0xCBD5E1),
        onAccentUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x141A21),
        heroSurfaceUIColor: BroPalette.dynamic(light: 0x272E38, dark: 0x1F252E),
        heroHighlightUIColor: BroPalette.dynamic(light: 0xB8ECD7, dark: 0xB8ECD7),
        paperUIColor: BroPalette.dynamic(light: 0xF4F5F6, dark: 0x111316),
        cardUIColor: BroPalette.dynamic(light: 0xFFFFFF, dark: 0x1C1F24)
    )
}

// MARK: - Reactive Runtime Palette

@MainActor
@Observable
final class BroActivePalette {
    static let shared = BroActivePalette(preset: BroDesignDefaults.defaultPreset)

    var preset: BroPreset
    var accentOverride: Color?
    var onAccentOverride: Color?

    init(
        preset: BroPreset = BroDesignDefaults.defaultPreset,
        accentOverride: Color? = nil,
        onAccentOverride: Color? = nil
    ) {
        self.preset = preset
        self.accentOverride = accentOverride
        self.onAccentOverride = onAccentOverride
    }

    var palette: BroPalette { preset.palette }
    var accent: Color { accentOverride ?? palette.accent }
    var onAccent: Color { onAccentOverride ?? palette.onAccent }
    var heroSurface: Color { palette.heroSurface }
    var heroHighlight: Color { palette.heroHighlight }
    var paper: Color { palette.paper }
    var card: Color { palette.card }
}

// MARK: - Semantic Color Tokens

enum BroColor {
    @MainActor static var accent: Color { BroActivePalette.shared.accent }
    @MainActor static var onAccent: Color { BroActivePalette.shared.onAccent }
    @MainActor static var heroSurface: Color { BroActivePalette.shared.heroSurface }
    @MainActor static var heroHighlight: Color { BroActivePalette.shared.heroHighlight }
    @MainActor static var paper: Color { BroActivePalette.shared.paper }
    @MainActor static var card: Color { BroActivePalette.shared.card }

    static let statusPositiveUIColor: UIColor = BroPalette.dynamic(light: 0x166534, dark: 0x4ADE80)
    static let statusWarningUIColor: UIColor = BroPalette.dynamic(light: 0x92400E, dark: 0xFBBF24)
    static let statusNegativeUIColor: UIColor = BroPalette.dynamic(light: 0xB91C1C, dark: 0xFCA5A5)
    static let statusNeutralUIColor: UIColor = BroPalette.dynamic(light: 0x4B5563, dark: 0xCBD5E1)
    static let onNegativeUIColor: UIColor = BroPalette.dynamic(light: 0xFFFFFF, dark: 0x111316)
    /// Soft negative red designed specifically for dark `BroColor.heroSurface` cards
    /// (passes WCAG 2.1 AA >= 4.75:1 across all 6 presets in both Light and Dark modes).
    static let heroNegativeUIColor: UIColor = BroPalette.dynamic(light: 0xFCA5A5, dark: 0xFCA5A5)
    static let chartReservedUIColor: UIColor = BroPalette.dynamic(light: 0x4F46E5, dark: 0x818CF8)

    static var statusPositive: Color { Color(uiColor: statusPositiveUIColor) }
    static var statusWarning: Color { Color(uiColor: statusWarningUIColor) }
    static var statusNegative: Color { Color(uiColor: statusNegativeUIColor) }
    static var statusNeutral: Color { Color(uiColor: statusNeutralUIColor) }
    static var onNegative: Color { Color(uiColor: onNegativeUIColor) }
    static var heroNegative: Color { Color(uiColor: heroNegativeUIColor) }
    static var chartReserved: Color { Color(uiColor: chartReservedUIColor) }

    /// Categorical palette for multi-series charts.
    @MainActor static var chartSeries: [Color] {
        [
            BroColor.accent,
            Color(uiColor: BroPalette.dynamic(light: 0xE89E38, dark: 0xF5B552)),
            Color(uiColor: BroPalette.dynamic(light: 0x5856D6, dark: 0x7D7AFF)),
            Color(uiColor: BroPalette.dynamic(light: 0x3DADB8, dark: 0x5BC8D4)),
            Color(uiColor: BroPalette.dynamic(light: 0xE11D48, dark: 0xFB7185)),
            Color(uiColor: BroPalette.dynamic(light: 0x9333EA, dark: 0xC084FC)),
            Color(uiColor: BroPalette.dynamic(light: 0x0D9488, dark: 0x2DD4BF)),
            Color(uiColor: BroPalette.dynamic(light: 0x2563EB, dark: 0x60A5FA)),
            Color(uiColor: BroPalette.dynamic(light: 0xEA580C, dark: 0xFB923C)),
            Color(uiColor: BroPalette.dynamic(light: 0x92400E, dark: 0xD97706))
        ]
    }

    static var border: Color { Color.primary.opacity(BroOpacity.border) }
    static var borderStrong: Color { Color.primary.opacity(BroOpacity.borderStrong) }
    static var surfaceSubtle: Color { Color.primary.opacity(BroOpacity.surfaceSubtle) }

    static func statusPillFill(for tint: Color, colorScheme: ColorScheme) -> Color {
        tint.opacity(colorScheme == .dark ? BroOpacity.statusPillDark : BroOpacity.statusPillLight)
    }

    /// Resolves a WCAG 2.1 AA-safe (`>= 4.6:1`) foreground color for `BroStatusPill`
    /// text drawn over `statusPillFill(for: tint)` composited against both `palette.paper`
    /// and `palette.card`. Preserves `tint` unchanged whenever it already meets the target.
    static func statusPillForeground(
        for tint: Color,
        colorScheme: ColorScheme,
        palette: BroPalette
    ) -> Color {
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        let traits = UITraitCollection(userInterfaceStyle: style)
        let alpha = colorScheme == .dark ? BroOpacity.statusPillDark : BroOpacity.statusPillLight

        let paperRGB = resolvedSRGB(palette.paperUIColor, traits: traits)
        let cardRGB = resolvedSRGB(palette.cardUIColor, traits: traits)
        let rawTint = resolvedSRGBWithAlpha(UIColor(tint), traits: traits)
        let tintOnPaper = composite(fg: rawTint.rgb, alpha: rawTint.alpha, over: paperRGB)
        let tintOnCard = composite(fg: rawTint.rgb, alpha: rawTint.alpha, over: cardRGB)

        let fillOnPaper = composite(fg: tintOnPaper, alpha: alpha, over: paperRGB)
        let fillOnCard = composite(fg: tintOnCard, alpha: alpha, over: cardRGB)

        let minInitialRatio = min(
            contrastRatio(tintOnPaper, fillOnPaper),
            contrastRatio(tintOnCard, fillOnCard)
        )
        let targetRatio = 4.6
        if minInitialRatio >= targetRatio {
            return tint
        }

        let anchor: (r: Double, g: Double, b: Double) = colorScheme == .dark ? (1, 1, 1) : (0, 0, 0)
        var low = 0.0
        var high = 1.0
        var best = anchor
        for _ in 0..<14 {
            let mid = (low + high) / 2.0
            let candidate = (
                r: tintOnPaper.r + (anchor.r - tintOnPaper.r) * mid,
                g: tintOnPaper.g + (anchor.g - tintOnPaper.g) * mid,
                b: tintOnPaper.b + (anchor.b - tintOnPaper.b) * mid
            )
            let ratio = min(
                contrastRatio(candidate, fillOnPaper),
                contrastRatio(candidate, fillOnCard)
            )
            if ratio >= targetRatio {
                best = candidate
                high = mid
            } else {
                low = mid
            }
        }
        return Color(red: best.r, green: best.g, blue: best.b)
    }

    static func glassTint(_ color: Color) -> Color {
        color.opacity(BroOpacity.glassTint)
    }

    // MARK: - WCAG 2.1 Contrast Helpers

    private static func resolvedSRGB(
        _ uiColor: UIColor,
        traits: UITraitCollection
    ) -> (r: Double, g: Double, b: Double) {
        let resolved = resolvedSRGBWithAlpha(uiColor, traits: traits)
        return resolved.rgb
    }

    private static func resolvedSRGBWithAlpha(
        _ uiColor: UIColor,
        traits: UITraitCollection
    ) -> (rgb: (r: Double, g: Double, b: Double), alpha: Double) {
        let resolved = uiColor.resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if resolved.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (
                (
                    min(max(Double(r), 0), 1),
                    min(max(Double(g), 0), 1),
                    min(max(Double(b), 0), 1)
                ),
                min(max(Double(a), 0), 1)
            )
        }
        var white: CGFloat = 0
        if resolved.getWhite(&white, alpha: &a) {
            let w = min(max(Double(white), 0), 1)
            return ((w, w, w), min(max(Double(a), 0), 1))
        }
        return ((0, 0, 0), 1)
    }

    private static func composite(
        fg: (r: Double, g: Double, b: Double),
        alpha: Double,
        over bg: (r: Double, g: Double, b: Double)
    ) -> (r: Double, g: Double, b: Double) {
        (
            r: fg.r * alpha + bg.r * (1.0 - alpha),
            g: fg.g * alpha + bg.g * (1.0 - alpha),
            b: fg.b * alpha + bg.b * (1.0 - alpha)
        )
    }

    private static func relativeLuminance(_ rgb: (r: Double, g: Double, b: Double)) -> Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(rgb.r) + 0.7152 * linearize(rgb.g) + 0.0722 * linearize(rgb.b)
    }

    private static func contrastRatio(
        _ a: (r: Double, g: Double, b: Double),
        _ b: (r: Double, g: Double, b: Double)
    ) -> Double {
        let l1 = relativeLuminance(a)
        let l2 = relativeLuminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
